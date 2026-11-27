//
//  main.m
//  XBolo Sim
//
//  Runs one XBolo game without a window and faster than real time. One robot
//  plays alone on a map. The server, the client and the robot run on one
//  thread, one tick at a time, so a seed gives the same game every time.
//  The tool writes a trace of each tick, a list of events and a summary.
//

#import <Foundation/Foundation.h>

// The engine headers come before the robot header, as in GSRobot.m, because
// both define the tile names.
#import "GSRobot.h"
#import "SimImage.h"
#import "SimScenario.h"
#include "bolo.h"
#include "client.h"
#include "server.h"

#define INTERNAL_GSROBOT_INCLUDE 1
#import <BoloKit/GSRobotExternal.h>
#undef INTERNAL_GSROBOT_INCLUDE

#include <mach-o/dyld.h>
#include <poll.h>
#include <pthread.h>
#include <stdatomic.h>
#include <sys/socket.h>
#include <sys/stat.h>

// MARK: - Options

// The settings of one simulator run, from the command line.
typedef struct {
    const char *mapPath;
    const char *scenarioPath;
    const char *robotPath;
    const char *outDir;
    const char *playerName;
    uint32_t seed;
    int ticks;
    int traceEvery;
    int framesEvery;
    // The centre and radius of the tiles to print at the end, or a radius
    // of -1 for none.
    int dumpX, dumpY, dumpRadius;
} SimOptions;

static void SimUsage(void)
{
    fprintf(stderr,
            "usage: xbolo-sim (--map FILE | --scenario FILE) [options]\n"
            "  --map FILE        the map to play (.bmap)\n"
            "  --scenario FILE   a scenario (.json) with a map, a time limit and expectations\n"
            "  --robot PATH      the robot bundle (default: Standard Autopilot.xbolorobot next to this tool)\n"
            "  --seed N          the random seed (default 1)\n"
            "  --ticks N         the number of game ticks to run, 50 per second (default: the\n"
            "                    scenario's ticks, or 30000)\n"
            "  --out DIR         write trace.jsonl, events.jsonl, summary.json and robot.log to DIR\n"
            "  --trace-every N   write every Nth tick to the trace (default 1)\n"
            "  --frames N        write a picture around the tank every N ticks to DIR/frames\n"
            "  --name NAME       the player name (default Robot)\n"
            "  --dump-tiles X,Y,R  print the tiles that the player saw within R tiles of\n"
            "                    (X, Y) at the end, in the characters of text maps\n");
}

static SimOptions SimParseOptions(int argc, const char *argv[])
{
    SimOptions o = { NULL, NULL, NULL, NULL, "Robot", 1, 0, 1, 0, 0, 0, -1 };
    for (int i = 1; i < argc; i++) {
        const char *a = argv[i];
        const char *v = (i + 1 < argc) ? argv[i + 1] : NULL;
        if (strcmp(a, "--map") == 0 && v) { o.mapPath = v; i++; }
        else if (strcmp(a, "--scenario") == 0 && v) { o.scenarioPath = v; i++; }
        else if (strcmp(a, "--robot") == 0 && v) { o.robotPath = v; i++; }
        else if (strcmp(a, "--seed") == 0 && v) { o.seed = (uint32_t)strtoul(v, NULL, 10); i++; }
        else if (strcmp(a, "--ticks") == 0 && v) { o.ticks = atoi(v); i++; }
        else if (strcmp(a, "--out") == 0 && v) { o.outDir = v; i++; }
        else if (strcmp(a, "--trace-every") == 0 && v) { o.traceEvery = MAX(1, atoi(v)); i++; }
        else if (strcmp(a, "--name") == 0 && v) { o.playerName = v; i++; }
        else if (strcmp(a, "--frames") == 0 && v) { o.framesEvery = MAX(0, atoi(v)); i++; }
        else if (strcmp(a, "--dump-tiles") == 0 && v && sscanf(v, "%d,%d,%d", &o.dumpX, &o.dumpY, &o.dumpRadius) == 3) { i++; }
        else { SimUsage(); exit(2); }
    }
    if (!o.mapPath == !o.scenarioPath) { SimUsage(); exit(2); }
    return o;
}

// The original stderr, for the simulator's own errors, when the robot's log
// goes to a file.
static FILE *gErrors;

static void SimFail(const char *what)
{
    fprintf(gErrors ?: stderr, "xbolo-sim: %s failed: %s\n", what, strerror(errno));
    exit(1);
}

// MARK: - Output

static FILE *gTrace;
static FILE *gEvents;
static int gTick;
static BOOL gJoined;

// Writes `text` as a JSON string, with quotes.
static void SimWriteJSONString(FILE *f, const char *text)
{
    fputc('"', f);
    for (const unsigned char *c = (const unsigned char *)text; *c; c++) {
        switch (*c) {
            case '"': fputs("\\\"", f); break;
            case '\\': fputs("\\\\", f); break;
            case '\n': fputs("\\n", f); break;
            case '\r': fputs("\\r", f); break;
            case '\t': fputs("\\t", f); break;
            default:
                if (*c < 0x20) fprintf(f, "\\u%04x", *c);
                else fputc(*c, f);
        }
    }
    fputc('"', f);
}

// Returns how the local player relates to the owner of a pill or base.
static const char *SimRelation(int owner)
{
    if (owner == NEUTRAL) return "neutral";
    if (owner == client.player || testalliance(owner, client.player)) return "friendly";
    return "hostile";
}

// MARK: - Bases and captures

// The relation of each base at the last event, to find captures.
static const char *gBaseRelation[MAX_BASES];
static int gCaptureTicks[MAX_BASES * 8];
static int gCaptureBases[MAX_BASES * 8];
static int gCaptureCount;

static void SimRecordBase(int base, BOOL initial)
{
    const char *relation = SimRelation(client.bases[base].owner);
    if (!initial && gBaseRelation[base] != relation && strcmp(relation, "friendly") == 0 &&
        gCaptureCount < (int)(sizeof(gCaptureTicks) / sizeof(gCaptureTicks[0]))) {
        gCaptureTicks[gCaptureCount] = gTick;
        gCaptureBases[gCaptureCount] = base;
        gCaptureCount++;
    }
    gBaseRelation[base] = relation;
    if (gEvents) {
        fprintf(gEvents, "{\"tick\":%d,\"event\":\"base\",\"base\":%d,\"x\":%d,\"y\":%d,\"owner\":\"%s\",\"armour\":%d,\"shells\":%d,\"mines\":%d%s}\n",
                gTick, base, client.bases[base].x, client.bases[base].y, relation,
                client.bases[base].armour, client.bases[base].shells, client.bases[base].mines,
                initial ? ",\"initial\":true" : "");
    }
}

// The relation of each pillbox at the last event, to find captures. A
// capture is a change from neutral or hostile to friendly or carried.
static const char *gPillRelation[MAX_PILLS];
static int gPillCaptureTicks[MAX_PILLS * 8];
static int gPillCapturePills[MAX_PILLS * 8];
static int gPillCaptureCount;

// Returns how the local player relates to a pillbox: "carried" when a tank
// carries it, else as SimRelation.
static const char *SimPillRelation(int pill)
{
    return client.pills[pill].armour == ONBOARD ? "carried" : SimRelation(client.pills[pill].owner);
}

static void SimRecordPill(int pill, BOOL initial)
{
    const char *relation = SimPillRelation(pill);
    const char *before = gPillRelation[pill];
    BOOL wasOurs = before && (strcmp(before, "friendly") == 0 || strcmp(before, "carried") == 0);
    BOOL isOurs = strcmp(relation, "friendly") == 0 || strcmp(relation, "carried") == 0;
    if (!initial && !wasOurs && isOurs &&
        gPillCaptureCount < (int)(sizeof(gPillCaptureTicks) / sizeof(gPillCaptureTicks[0]))) {
        gPillCaptureTicks[gPillCaptureCount] = gTick;
        gPillCapturePills[gPillCaptureCount] = pill;
        gPillCaptureCount++;
    }
    gPillRelation[pill] = relation;
    if (!gEvents) return;
    fprintf(gEvents, "{\"tick\":%d,\"event\":\"pill\",\"pill\":%d,\"x\":%d,\"y\":%d,\"owner\":\"%s\",\"armour\":%d%s}\n",
            gTick, pill, client.pills[pill].x, client.pills[pill].y, relation,
            client.pills[pill].armour == ONBOARD ? -1 : client.pills[pill].armour,
            initial ? ",\"initial\":true" : "");
}

// MARK: - Engine callbacks

static GSRobot *gRobot;
static GSRobotCommandState *gPendingCommand;
static atomic_int gJoinDone;
static int gJoinResult;

static void SimSetPlayerStatus(int player) {}
static void SimSetTankStatus(void) {}
static void SimPlaySound(int sound) {}
static void SimJoinProgress(int statuscode, float scale) {}

static void SimSetPillStatus(int pill)
{
    if (gJoined) SimRecordPill(pill, NO);
}

static void SimSetBaseStatus(int base)
{
    if (gJoined) SimRecordBase(base, NO);
}

static void SimPrintMessage(int type, const char *text)
{
    static const char *const names[] = { "everyone", "allies", "nearby", "game" };
    if (gEvents && gJoined) {
        fprintf(gEvents, "{\"tick\":%d,\"event\":\"message\",\"type\":\"%s\",\"text\":",
                gTick, (type >= 0 && type < 4) ? names[type] : "other");
        SimWriteJSONString(gEvents, text);
        fputs("}\n", gEvents);
    }
    // As in the app, the robot does not get its own chat lines here.
    if (gRobot && (type == MSGEVERYONE || type == MSGALLIES || type == MSGNEARBY)) {
        size_t nameLength = strnlen(client.name, MAXNAME);
        BOOL own = strncmp(text, client.name, nameLength) == 0 && text[nameLength] == ':';
        if (!own) [gRobot receivedMessage: @(text)];
    }
}

// Runs the robot inside the client tick, with the client locked. The command
// takes effect after the tick, when the client is unlocked.
static void SimLoopUpdate(void)
{
    if (gRobot) {
        @autoreleasepool {
            gPendingCommand = [gRobot stepSynchronously];
        }
    }
}

static void *SimJoinThread(void *arg)
{
    gJoinResult = joinclientlocal();
    atomic_store(&gJoinDone, 1);
    return NULL;
}

// MARK: - Lockstep

static int gServerFds[2];
static int gClientFds[2];

// Returns true when one of two sockets has data to read.
static BOOL SimReadable(const int fds[2])
{
    struct pollfd p[2] = { { fds[0], POLLIN, 0 }, { fds[1], POLLIN, 0 } };
    return poll(p, 2, 0) > 0 && ((p[0].revents | p[1].revents) & POLLIN);
}

// Handles all the I/O that waits for the server: reads until its sockets are
// empty and writes what it has to send.
static void SimPollServer(void)
{
    struct timeval zero = { 0, 0 };
    int passes = 0;
    do {
        if (serverpollio(&zero) == -1) SimFail("serverpollio");
    } while (SimReadable(gServerFds) && ++passes < 64);
}

static void SimPollClient(void)
{
    struct timeval zero = { 0, 0 };
    int passes = 0;
    do {
        int status = clientpollio(&zero);
        if (status == -1) SimFail("clientpollio");
        if (status != kClientIORunning) {
            fprintf(gErrors ?: stderr, "xbolo-sim: the client stopped (%d)\n", status);
            exit(1);
        }
    } while (SimReadable(gClientFds) && ++passes < 64);
}

static void SimSetBuffers(int fd)
{
    int size = 256 * 1024;
    setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &size, sizeof(size));
    setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &size, sizeof(size));
}

// MARK: - Metrics

// Measures of one run, for the summary.
typedef struct {
    double distance;
    int aliveTicks;
    int obstructedTicks;
    int stalledTicks;
    int deathsAtStart;
    uint64_t traceHash;
    Vec2f lastPosition;
    BOOL lastAlive;
    Vec2f *trail;           // the position of the tank on each tick
    int trailCount;
    Vec2f deathPositions[256];
    int deathCount;
    int lastPathVersion;
} SimMetrics;

// The robot's last planned path, for pictures. The metrics struct cannot own it.
static NSArray<NSArray<NSNumber *> *> *gLastPath;

static void SimHash(SimMetrics *m, const char *text)
{
    for (const unsigned char *c = (const unsigned char *)text; *c; c++) {
        m->traceHash ^= *c;
        m->traceHash *= 1099511628211ull;
    }
}

static void SimKeys(GSRobotCommandState *cmd, char keys[9])
{
    int n = 0;
    if (cmd.accelerate) keys[n++] = 'A';
    if (cmd.decelerate) keys[n++] = 'B';
    if (cmd.left) keys[n++] = 'L';
    if (cmd.right) keys[n++] = 'R';
    if (cmd.gunup) keys[n++] = 'U';
    if (cmd.gundown) keys[n++] = 'D';
    if (cmd.fire) keys[n++] = 'F';
    if (cmd.mine) keys[n++] = 'M';
    keys[n] = '\0';
}

// Records one tick in the trace and the metrics. Call this after the tick,
// with the client unlocked.
static void SimRecordTick(SimMetrics *m, GSRobotCommandState *cmd, NSDictionary<NSString *, id> *debug, const SimOptions *o)
{
    char line[640];
    char keys[9] = "";
    if (cmd) SimKeys(cmd, keys);

    // The robot's state and goal, from its debug information.
    NSString *state = [debug[@"state"] isKindOfClass: [NSString class]] ? debug[@"state"] : @"";
    NSArray<NSNumber *> *target = [debug[@"target"] isKindOfClass: [NSArray class]] ? debug[@"target"] : nil;
    int targetX = target.count == 2 ? target[0].intValue : -1;
    int targetY = target.count == 2 ? target[1].intValue : -1;
    int pathVersion = [debug[@"pathVersion"] respondsToSelector: @selector(intValue)] ? [debug[@"pathVersion"] intValue] : 0;
    if (pathVersion != m->lastPathVersion) {
        m->lastPathVersion = pathVersion;
        NSArray *path = [debug[@"path"] isKindOfClass: [NSArray class]] ? debug[@"path"] : nil;
        gLastPath = path;
        if (gEvents) {
            fprintf(gEvents, "{\"tick\":%d,\"event\":\"path\",\"state\":", gTick);
            SimWriteJSONString(gEvents, state.UTF8String);
            fprintf(gEvents, ",\"target\":[%d,%d],\"path\":[", targetX, targetY);
            for (NSUInteger i = 0; i < path.count; i++) {
                NSArray<NSNumber *> *point = path[i];
                fprintf(gEvents, "%s[%d,%d]", i ? "," : "", point[0].intValue, point[1].intValue);
            }
            fputs("]}\n", gEvents);
        }
    }

    lockclient();
    // The armour and fire interval of each pillbox, for tests of a robot's
    // estimates. A player does not see the interval, so only the simulator
    // records it.
    static int lastPillArmour[MAX_PILLS], lastPillSpeed[MAX_PILLS];
    for (int i = 0; i < client.npills && gEvents; i++) {
        int armour = client.pills[i].armour, speed = client.pills[i].speed;
        if (armour != lastPillArmour[i] || speed != lastPillSpeed[i] || gTick % 500 == 0) {
            fprintf(gEvents, "{\"tick\":%d,\"event\":\"pillstate\",\"pill\":%d,\"armour\":%d,\"interval\":%d,\"server\":%d,\"counter\":%d}\n",
                    gTick, i, armour == ONBOARD ? -1 : armour, speed, server.pills[i].speed, server.pills[i].counter);
            lastPillArmour[i] = armour;
            lastPillSpeed[i] = speed;
        }
    }
    int me = client.player;
    Vec2f p = client.players[me].tank;
    BOOL alive = !client.players[me].dead;
    float speed = client.players[me].speed;
    snprintf(line, sizeof(line),
             "{\"t\":%d,\"x\":%.4f,\"y\":%.4f,\"a\":%.4f,\"h\":%d,\"v\":%.4f,\"w\":%.4f,"
             "\"arm\":%d,\"sh\":%d,\"mi\":%d,\"tr\":%d,\"boat\":%d,\"obs\":%d,\"alive\":%d,\"keys\":\"%s\","
             "\"s\":\"%s\",\"tx\":%d,\"ty\":%d}",
             client.players[me].seq, p.x, p.y, client.players[me].dir, headingfordir(client.players[me].dir),
             speed, client.players[me].turnspeed,
             client.armour, client.shells, client.mines, client.trees,
             client.players[me].boat ? 1 : 0, client.obstructed ? 1 : 0, alive ? 1 : 0, keys,
             state.UTF8String, targetX, targetY);
    int deaths = client.deaths;
    BOOL obstructed = client.obstructed;
    unlockclient();

    SimHash(m, line);
    if (gTrace && gTick % o->traceEvery == 0) {
        fputs(line, gTrace);
        fputc('\n', gTrace);
    }

    if (alive) {
        m->aliveTicks++;
        if (obstructed) m->obstructedTicks++;
        if (m->lastAlive) {
            float dx = p.x - m->lastPosition.x, dy = p.y - m->lastPosition.y;
            float step = sqrtf(dx * dx + dy * dy);
            if (step < 1.0f) m->distance += step;
            if (cmd && cmd.accelerate && !cmd.decelerate && step < 0.005f) m->stalledTicks++;
        }
    }
    if (m->trail) m->trail[m->trailCount++] = p;
    if (!alive && m->lastAlive && m->deathCount < (int)(sizeof(m->deathPositions) / sizeof(m->deathPositions[0]))) {
        m->deathPositions[m->deathCount++] = p;
    }
    if (gEvents && alive != m->lastAlive && gTick > 0) {
        fprintf(gEvents, "{\"tick\":%d,\"event\":\"%s\",\"x\":%.2f,\"y\":%.2f,\"deaths\":%d}\n",
                gTick, alive ? "spawn" : "death", p.x, p.y, deaths);
    }
    m->lastPosition = p;
    m->lastAlive = alive;
}

static void SimWriteSummary(FILE *f, const SimOptions *o, const SimMetrics *m, double wallSeconds,
                            SimScenario *scenario, NSArray<NSString *> *failures)
{
    int friendly = 0, hostile = 0, neutral = 0;
    lockclient();
    int total = client.nbases;
    for (int i = 0; i < total; i++) {
        const char *r = SimRelation(client.bases[i].owner);
        if (strcmp(r, "friendly") == 0) friendly++;
        else if (strcmp(r, "hostile") == 0) hostile++;
        else neutral++;
    }
    int pillsTotal = client.npills, pillsFriendly = 0, pillsCarried = 0, pillsNeutral = 0, pillsHostile = 0;
    for (int i = 0; i < pillsTotal; i++) {
        const char *r = SimPillRelation(i);
        if (strcmp(r, "carried") == 0) pillsCarried++;
        else if (strcmp(r, "friendly") == 0) pillsFriendly++;
        else if (strcmp(r, "hostile") == 0) pillsHostile++;
        else pillsNeutral++;
    }
    int deaths = client.deaths - m->deathsAtStart;
    int kills = client.kills;
    unlockclient();

    fprintf(f, "{\n");
    if (scenario) {
        fprintf(f, "  \"scenario\": ");
        SimWriteJSONString(f, scenario.name.UTF8String);
        fprintf(f, ",\n  \"passed\": %s,\n  \"failures\": [", failures.count ? "false" : "true");
        for (NSUInteger i = 0; i < failures.count; i++) {
            if (i) fputs(", ", f);
            SimWriteJSONString(f, failures[i].UTF8String);
        }
        fprintf(f, "],\n");
    }
    fprintf(f, "  \"map\": ");
    SimWriteJSONString(f, o->mapPath ?: o->scenarioPath);
    fprintf(f, ",\n  \"robot\": ");
    SimWriteJSONString(f, o->robotPath ? o->robotPath : "Standard Autopilot");
    fprintf(f, ",\n  \"seed\": %u,\n  \"ticks\": %d,\n  \"gameSeconds\": %.1f,\n", o->seed, gTick, gTick / (double)TICKSPERSEC);
    fprintf(f, "  \"wallSeconds\": %.3f,\n  \"ticksPerSecond\": %.0f,\n", wallSeconds, wallSeconds > 0 ? gTick / wallSeconds : 0);
    fprintf(f, "  \"bases\": {\"total\": %d, \"friendly\": %d, \"neutral\": %d, \"hostile\": %d},\n", total, friendly, neutral, hostile);
    fprintf(f, "  \"captures\": [");
    for (int i = 0; i < gCaptureCount; i++) {
        fprintf(f, "%s{\"tick\": %d, \"base\": %d}", i ? ", " : "", gCaptureTicks[i], gCaptureBases[i]);
    }
    fprintf(f, "],\n  \"firstCaptureTick\": %d,\n", gCaptureCount ? gCaptureTicks[0] : -1);
    fprintf(f, "  \"pills\": {\"total\": %d, \"friendly\": %d, \"carried\": %d, \"neutral\": %d, \"hostile\": %d},\n",
            pillsTotal, pillsFriendly, pillsCarried, pillsNeutral, pillsHostile);
    fprintf(f, "  \"pillCaptures\": [");
    for (int i = 0; i < gPillCaptureCount; i++) {
        fprintf(f, "%s{\"tick\": %d, \"pill\": %d}", i ? ", " : "", gPillCaptureTicks[i], gPillCapturePills[i]);
    }
    fprintf(f, "],\n");
    fprintf(f, "  \"deaths\": %d,\n  \"kills\": %d,\n", deaths, kills);
    fprintf(f, "  \"distance\": %.2f,\n  \"aliveTicks\": %d,\n  \"obstructedTicks\": %d,\n  \"stalledTicks\": %d,\n",
            m->distance, m->aliveTicks, m->obstructedTicks, m->stalledTicks);
    fprintf(f, "  \"traceHash\": \"%016llx\"\n}\n", (unsigned long long)m->traceHash);
}

static FILE *SimOpen(const SimOptions *o, const char *name)
{
    if (!o->outDir) return NULL;
    char path[PATH_MAX];
    snprintf(path, sizeof(path), "%s/%s", o->outDir, name);
    FILE *f = fopen(path, "w");
    if (!f) SimFail(path);
    return f;
}

// MARK: - Tiles

// Prints the tiles that the player saw around the point of --dump-tiles, one
// row on each line, in the characters of text maps: # wall, = road, . grass,
// T forest, ~ river, % swamp, o crater, : rubble, - sea, b boat, w damaged
// wall, B and b... bases as F (friendly), H (hostile) and N (neutral), pills
// as p (friendly) and P (hostile), and ? for unknown. Mined tiles are m.
static void SimDumpTiles(const SimOptions *o)
{
    lockclient();
    printf("TILES around (%d, %d), top row y=%d, left column x=%d\n", o->dumpX, o->dumpY,
           o->dumpY - o->dumpRadius, o->dumpX - o->dumpRadius);
    for (int y = o->dumpY - o->dumpRadius; y <= o->dumpY + o->dumpRadius; y++) {
        for (int x = o->dumpX - o->dumpRadius; x <= o->dumpX + o->dumpRadius; x++) {
            char c = '?';
            if (x >= 0 && x < WIDTH && y >= 0 && y < WIDTH) {
                GSTile t = client.seentiles[y][x];
                switch (t) {
                case kWallTile: c = '#'; break;
                case kRiverTile: c = '~'; break;
                case kSwampTile: c = '%'; break;
                case kCraterTile: c = 'o'; break;
                case kRoadTile: c = '='; break;
                case kForestTile: c = 'T'; break;
                case kRubbleTile: c = ':'; break;
                case kGrassTile: c = '.'; break;
                case kDamagedWallTile: c = 'w'; break;
                case kBoatTile: c = 'b'; break;
                case kSeaTile: c = '-'; break;
                case kFriendlyBaseTile: c = 'F'; break;
                case kHostileBaseTile: c = 'H'; break;
                case kNeutralBaseTile: c = 'N'; break;
                case kUnknownTile: c = '?'; break;
                default:
                    if (t >= kFriendlyPill00Tile && t <= kFriendlyPill15Tile) c = 'p';
                    else if (t >= kHostilePill00Tile && t <= kHostilePill15Tile) c = 'P';
                    else c = 'm';
                    break;
                }
            }
            putchar(c);
        }
        putchar('\n');
    }
    unlockclient();
}

// MARK: - Pictures

// Writes map.png: the area of the trail and the bases, with the trail, the
// deaths, the captures and the last planned path.
static void SimWriteMap(const SimOptions *o, const SimMetrics *m)
{
    if (!o->outDir || m->trailCount == 0) return;
    lockclient();
    int count = m->trailCount + client.nbases;
    Vec2f *points = malloc(sizeof(Vec2f) * count);
    memcpy(points, m->trail, sizeof(Vec2f) * m->trailCount);
    for (int i = 0; i < client.nbases; i++) {
        points[m->trailCount + i] = (Vec2f){ client.bases[i].x + 0.5f, client.bases[i].y + 0.5f };
    }
    SimArea area = SimAreaAround(points, count, 4);
    free(points);

    SimMarker markers[256 + MAX_BASES * 8 + 1];
    int n = 0;
    for (int i = 0; i < m->deathCount; i++) markers[n++] = (SimMarker){ SimMarkerDeath, m->deathPositions[i], 0 };
    for (int i = 0; i < gCaptureCount; i++) {
        int b = gCaptureBases[i];
        markers[n++] = (SimMarker){ SimMarkerCapture, { client.bases[b].x, client.bases[b].y }, 0 };
    }
    markers[n++] = (SimMarker){ SimMarkerTank, client.players[client.player].tank, client.players[client.player].dir };
    NSString *path = [NSString stringWithFormat: @"%s/map.png", o->outDir];
    if (!SimWriteMapImage(path, area, 6, m->trail, m->trailCount, gLastPath, markers, n)) {
        fprintf(stdout, "xbolo-sim: cannot write %s\n", path.UTF8String);
    }
    unlockclient();
}

// Writes a picture of the 40 x 40 tiles around the tank, with the last 500
// ticks of the trail, the planned path and the goal.
static void SimWriteFrame(const SimOptions *o, const SimMetrics *m, NSDictionary<NSString *, id> *debug)
{
    lockclient();
    Vec2f p = client.players[client.player].tank;
    SimArea area = { MAX(0, MIN(WIDTH - 40, (int)p.x - 20)), MAX(0, MIN(WIDTH - 40, (int)p.y - 20)), 40, 40 };
    SimMarker markers[2];
    int n = 0;
    NSArray<NSNumber *> *target = [debug[@"target"] isKindOfClass: [NSArray class]] ? debug[@"target"] : nil;
    if (target.count == 2) markers[n++] = (SimMarker){ SimMarkerTarget, { target[0].floatValue, target[1].floatValue }, 0 };
    markers[n++] = (SimMarker){ SimMarkerTank, p, client.players[client.player].dir };
    int start = MAX(0, m->trailCount - 500);
    NSString *path = [NSString stringWithFormat: @"%s/frames/frame-%06d.png", o->outDir, gTick];
    SimWriteMapImage(path, area, 8, m->trail + start, m->trailCount - start, gLastPath, markers, n);
    unlockclient();
}

// MARK: - Main

int main(int argc, const char *argv[])
{
    // Swift hashes with a random seed in each process. Run again with a fixed
    // seed, so that the robot makes the same choices in each run.
    if (!getenv("SWIFT_DETERMINISTIC_HASHING")) {
        char executable[PATH_MAX];
        uint32_t size = sizeof(executable);
        if (_NSGetExecutablePath(executable, &size)) SimFail("_NSGetExecutablePath");
        setenv("SWIFT_DETERMINISTIC_HASHING", "1", 1);
        execv(executable, (char *const *)argv);
        SimFail("execv");
    }

    @autoreleasepool {
        SimOptions o = SimParseOptions(argc, argv);

        if (o.outDir) {
            mkdir(o.outDir, 0755);
            // The robot logs with NSLog, which writes to stderr.
            gErrors = fdopen(dup(STDERR_FILENO), "w");
            char path[PATH_MAX];
            snprintf(path, sizeof(path), "%s/robot.log", o.outDir);
            if (!freopen(path, "w", stderr)) SimFail("robot.log");
        }

        if (initbolo(SimSetPlayerStatus, SimSetPillStatus, SimSetBaseStatus, SimSetTankStatus,
                     SimPlaySound, SimPrintMessage, SimJoinProgress, SimLoopUpdate)) SimFail("initbolo");
        // initbolo seeds random() from the system; use the seed of the run.
        srandom(o.seed);

        int cntl[2], dgram[2];
        if (socketpair(AF_UNIX, SOCK_STREAM, 0, cntl)) SimFail("socketpair");
        if (socketpair(AF_UNIX, SOCK_DGRAM, 0, dgram)) SimFail("socketpair");
        for (int i = 0; i < 2; i++) { SimSetBuffers(cntl[i]); SimSetBuffers(dgram[i]); }
        gServerFds[0] = cntl[0]; gServerFds[1] = dgram[0];
        gClientFds[0] = cntl[1]; gClientFds[1] = dgram[1];

        SimScenario *scenario = nil;
        NSData *map = nil;
        if (o.scenarioPath) {
            NSError *scenarioError = nil;
            scenario = [SimScenario scenarioWithContentsOfFile: @(o.scenarioPath) error: &scenarioError];
            if (!scenario) {
                fprintf(stdout, "xbolo-sim: %s\n", scenarioError.localizedDescription.UTF8String);
                return 1;
            }
            map = scenario.mapData;
            if (o.ticks <= 0) o.ticks = scenario.ticks;
        }
        else {
            map = [NSData dataWithContentsOfFile: @(o.mapPath)];
            if (!map) SimFail(o.mapPath);
        }
        if (o.ticks <= 0) o.ticks = 30000;
        // A domination game ends when one side holds every base for the base
        // control time, and then the server stops cooling pillboxes and
        // refilling bases. A run must go on after the robot captures every
        // base, so the time is longer than any run: about 11 days.
        struct Domination domination = { kOpenGame, 1000000 };
        if (setupserverlocal(dgram[0], 0, map.bytes, map.length, NULL, 0, 0, 0, kDominationGameType, &domination)) SimFail("setupserverlocal");
        if (serveraddlocalplayer(cntl[0])) SimFail("serveraddlocalplayer");
        if (startclientlocal(cntl[1], dgram[1], o.playerName, NULL)) SimFail("startclientlocal");

        // The join blocks while it waits for the server, so it runs on its
        // own thread. The game clock does not move during the join.
        pthread_t joinThread;
        if (pthread_create(&joinThread, NULL, SimJoinThread, NULL)) SimFail("pthread_create");
        while (!atomic_load(&gJoinDone)) {
            struct timeval wait = { 0, 1000 };
            if (serverpollio(&wait) == -1) SimFail("serverpollio");
        }
        pthread_join(joinThread, NULL);
        if (gJoinResult != 0) SimFail("join");
        if (clientrecvpending()) SimFail("clientrecvpending");

        NSURL *robotURL = o.robotPath
            ? [NSURL fileURLWithPath: @(o.robotPath)]
            : [[NSBundle mainBundle].executableURL.URLByDeletingLastPathComponent URLByAppendingPathComponent: @"Standard Autopilot.xbolorobot"];
        gRobot = [GSRobot robotWithURL: robotURL];
        NSError *error = nil;
        if (!gRobot || ![gRobot loadSynchronousWithError: &error]) {
            fprintf(stdout, "xbolo-sim: cannot load the robot %s: %s\n", robotURL.path.UTF8String, error.localizedDescription.UTF8String ?: "");
            return 1;
        }

        gTrace = SimOpen(&o, "trace.jsonl");
        gEvents = SimOpen(&o, "events.jsonl");
        SimMetrics metrics = { 0 };
        metrics.traceHash = 14695981039346656037ull;
        metrics.trail = malloc(sizeof(Vec2f) * (size_t)MAX(1, o.ticks));
        metrics.lastPathVersion = -1;
        if (o.outDir && o.framesEvery > 0) {
            char frames[PATH_MAX];
            snprintf(frames, sizeof(frames), "%s/frames", o.outDir);
            mkdir(frames, 0755);
        }

        lockclient();
        gJoined = YES;
        metrics.deathsAtStart = client.deaths;
        if (gEvents) fprintf(gEvents, "{\"tick\":0,\"event\":\"join\",\"player\":%d}\n", client.player);
        for (int i = 0; i < client.nbases; i++) SimRecordBase(i, YES);
        for (int i = 0; i < client.npills; i++) SimRecordPill(i, YES);
        unlockclient();

        NSDate *start = [NSDate date];
        for (gTick = 0; gTick < o.ticks; gTick++) {
            @autoreleasepool {
                SimPollServer();
                if (servertick()) SimFail("servertick");
                SimPollServer();
                SimPollClient();
                gPendingCommand = nil;
                if (clienttick()) SimFail("clienttick");
                GSRobotCommandState *command = gPendingCommand;
                if (command) [gRobot applyCommand: command];
                SimPollClient();
                NSDictionary<NSString *, id> *debug = [gRobot debugInfo];
                SimRecordTick(&metrics, command, debug, &o);
                if (o.outDir && o.framesEvery > 0 && gTick % o.framesEvery == 0) SimWriteFrame(&o, &metrics, debug);
            }
        }
        double wallSeconds = -start.timeIntervalSinceNow;

        if (gTrace) fclose(gTrace);
        if (gEvents) fclose(gEvents);
        SimWriteMap(&o, &metrics);
        NSMutableArray<NSNumber *> *captureTicks = [NSMutableArray array];
        for (int i = 0; i < gCaptureCount; i++) [captureTicks addObject: @(gCaptureTicks[i])];
        lockclient();
        int deaths = client.deaths - metrics.deathsAtStart;
        unlockclient();
        SimRunResult *runResult = [SimRunResult new];
        runResult.captureTicks = captureTicks;
        runResult.pillCaptures = gPillCaptureCount;
        lockclient();
        for (int i = 0; i < client.npills; i++) {
            if (strcmp(SimPillRelation(i), "friendly") == 0) runResult.placedPills++;
        }
        unlockclient();
        runResult.deaths = deaths;
        NSArray<NSString *> *failures = scenario ? [scenario failuresForResult: runResult] : @[];

        FILE *summary = SimOpen(&o, "summary.json");
        if (summary) {
            SimWriteSummary(summary, &o, &metrics, wallSeconds, scenario, failures);
            fclose(summary);
        }
        if (o.dumpRadius >= 0) SimDumpTiles(&o);
        if (scenario) {
            printf("RESULT %s seed=%u %s captures=%d firstCapture=%d pillCaptures=%d deaths=%d stalled=%d obstructed=%d distance=%.1f%s%s\n",
                   scenario.name.UTF8String, o.seed, failures.count ? "FAIL" : "PASS", gCaptureCount,
                   gCaptureCount ? gCaptureTicks[0] : -1, gPillCaptureCount, deaths, metrics.stalledTicks, metrics.obstructedTicks,
                   metrics.distance, failures.count ? " - " : "", [failures componentsJoinedByString: @"; "].UTF8String);
        }
        else {
            SimWriteSummary(stdout, &o, &metrics, wallSeconds, nil, failures);
        }
    }
    return 0;
}
