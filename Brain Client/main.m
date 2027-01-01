//
//  main.m
//  XBolo Brain
//
//  Joins an XBolo game over the network as a robot player.
//
//  The engine keeps one client in global state, so each process plays one
//  tank. The tool runs the engine's own client thread in real time, as the
//  app does, and steps the robot on each tick of that thread. With --out, it
//  records the game: events.jsonl, trace.jsonl, summary.json and the robot's
//  log, robot.log.
//

#import <Foundation/Foundation.h>

#import "GSRobot.h"
#include "bolo.h"
#include "client.h"

#import <BoloKit/GSRobotExternal.h>

#include <signal.h>

// MARK: - Options

// The settings of one robot player, from the command line.
typedef struct {
    const char *host;
    int port;
    const char *robotPath;
    const char *playerName;
    const char *password;
    const char *outDir;
    // The trace has one line for each traceEvery ticks.
    int traceEvery;
} BrainOptions;

static void BrainUsage(void)
{
    fprintf(stderr,
            "usage: xbolo-brain --host HOST --port PORT --robot PATH [options]\n"
            "  --host HOST       the host of the game\n"
            "  --port PORT       the TCP port of the game\n"
            "  --robot PATH      the robot bundle (.xbolorobot)\n"
            "  --name NAME       the player name (default: the robot's name)\n"
            "  --password TEXT   the password of the game\n"
            "  --out DIR         record the game to DIR: events.jsonl, trace.jsonl,\n"
            "                    summary.json and robot.log\n"
            "  --trace-every N   write every Nth tick to the trace (default 10)\n");
}

static BrainOptions BrainParseOptions(int argc, const char *argv[])
{
    BrainOptions o = { .port = -1, .traceEvery = 10 };
    for (int i = 1; i < argc; i++) {
        const char *a = argv[i];
        const char *v = (i + 1 < argc) ? argv[i + 1] : NULL;
        if (strcmp(a, "--host") == 0 && v) { o.host = v; i++; }
        else if (strcmp(a, "--port") == 0 && v) { o.port = atoi(v); i++; }
        else if (strcmp(a, "--robot") == 0 && v) { o.robotPath = v; i++; }
        else if (strcmp(a, "--name") == 0 && v) { o.playerName = v; i++; }
        else if (strcmp(a, "--password") == 0 && v) { o.password = v; i++; }
        else if (strcmp(a, "--out") == 0 && v) { o.outDir = v; i++; }
        else if (strcmp(a, "--trace-every") == 0 && v) { o.traceEvery = MAX(1, atoi(v)); i++; }
        else { BrainUsage(); exit(2); }
    }
    if (!o.host || o.port <= 0 || o.port > 65535 || !o.robotPath) { BrainUsage(); exit(2); }
    return o;
}

// MARK: - Recording

// The files and the state of the recording of one game. The engine calls
// every callback on its client thread, so only that thread uses this state
// until the game ends.
static struct {
    FILE *events;
    FILE *trace;
    int traceEvery;
    // The number of ticks since the join.
    int tick;
    // True after the first tick, when the recording has the bases and
    // pillboxes at the start.
    BOOL started;
    // The tank's armour and life on the last tick, to find hits and deaths.
    int lastArmour;
    BOOL lastAlive;
    int deaths;
    // The relation of each base and pillbox at its last event.
    const char *baseRelation[MAX_BASES];
    const char *pillRelation[MAX_PILLS];
    int baseCaptures;
    int pillCaptures;
    // The join status code of the last join error, or -1.
    int joinError;
} gRecording = { .joinError = -1, .traceEvery = 10 };

static GSRobot *gRobot;

static void BrainWriteJSONString(FILE *f, const char *text)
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

// Returns how the local player relates to the owner of a pillbox or base.
static const char *BrainRelation(int owner)
{
    if (owner == NEUTRAL) return "neutral";
    if (owner == client.player || testalliance(owner, client.player)) return "friendly";
    return "hostile";
}

static void BrainRecordBase(int base, BOOL initial)
{
    if (base < 0 || base >= client.nbases) return;
    const char *relation = BrainRelation(client.bases[base].owner);
    const char *before = gRecording.baseRelation[base];
    if (!initial && before != relation && strcmp(relation, "friendly") == 0) gRecording.baseCaptures++;
    gRecording.baseRelation[base] = relation;
    if (!gRecording.events) return;
    fprintf(gRecording.events, "{\"tick\":%d,\"event\":\"base\",\"base\":%d,\"x\":%d,\"y\":%d,\"owner\":\"%s\",\"player\":%d,"
            "\"armour\":%d,\"shells\":%d,\"mines\":%d%s}\n",
            gRecording.tick, base, client.bases[base].x, client.bases[base].y, relation,
            client.bases[base].owner == NEUTRAL ? -1 : client.bases[base].owner,
            client.bases[base].armour, client.bases[base].shells, client.bases[base].mines,
            initial ? ",\"initial\":true" : "");
}

static void BrainRecordPill(int pill, BOOL initial)
{
    if (pill < 0 || pill >= client.npills) return;
    // A tank that picks a pillbox up owns it.
    BOOL carried = client.pills[pill].armour == ONBOARD && client.pills[pill].owner == client.player;
    const char *relation = carried ? "carried" : BrainRelation(client.pills[pill].owner);
    const char *before = gRecording.pillRelation[pill];
    BOOL wasOurs = before && (strcmp(before, "friendly") == 0 || strcmp(before, "carried") == 0);
    BOOL isOurs = strcmp(relation, "friendly") == 0 || strcmp(relation, "carried") == 0;
    if (!initial && !wasOurs && isOurs) gRecording.pillCaptures++;
    gRecording.pillRelation[pill] = relation;
    if (!gRecording.events) return;
    fprintf(gRecording.events, "{\"tick\":%d,\"event\":\"pill\",\"pill\":%d,\"x\":%d,\"y\":%d,\"owner\":\"%s\",\"player\":%d,\"armour\":%d%s}\n",
            gRecording.tick, pill, client.pills[pill].x, client.pills[pill].y, relation,
            client.pills[pill].owner == NEUTRAL ? -1 : client.pills[pill].owner,
            client.pills[pill].armour == ONBOARD ? -1 : client.pills[pill].armour,
            initial ? ",\"initial\":true" : "");
}

// The players at the last players event, as JSON.
static NSString *gRecordedPlayers;

// Records the players of the game, by number and name, when they changed
// since the last record.
static void BrainRecordPlayers(void)
{
    if (!gRecording.events) return;
    NSMutableArray *players = [NSMutableArray array];
    for (int i = 0; i < MAX_PLAYERS; i++) {
        if (!client.players[i].connected) continue;
        [players addObject: @{ @"player": @(i), @"name": @(client.players[i].name) ?: @"",
                               @"allied": @(i != client.player && testalliance(i, client.player)) }];
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject: players options: NSJSONWritingSortedKeys error: NULL];
    NSString *json = data ? [[NSString alloc] initWithData: data encoding: NSUTF8StringEncoding] : @"[]";
    if ([json isEqualToString: gRecordedPlayers]) return;
    gRecordedPlayers = json;
    fprintf(gRecording.events, "{\"tick\":%d,\"event\":\"players\",\"me\":%d,\"players\":%s}\n",
            gRecording.tick, client.player, json.UTF8String);
}

// Records the hits on the tank, its deaths and spawns, and one trace line
// for each traceEvery ticks. The recording keeps the true positions of all
// tanks for analysis; the robot gets only what a player sees.
static void BrainRecordTick(NSDictionary<NSString *, id> *debug)
{
    int me = client.player;
    BOOL alive = !client.players[me].dead;
    Vec2f p = client.players[me].tank;
    int carried = 0;
    for (int i = 0; i < client.npills; i++) {
        if (client.pills[i].armour == ONBOARD && client.pills[i].owner == me) carried++;
    }
    if (gRecording.events && alive && gRecording.lastAlive && client.armour < gRecording.lastArmour) {
        float tankDistance = -1, pillDistance = -1;
        for (int i = 0; i < MAX_PLAYERS; i++) {
            if (i == me || !client.players[i].connected || client.players[i].dead || testalliance(i, me)) continue;
            float d = mag2f(sub2f(client.players[i].tank, p));
            if (tankDistance < 0 || d < tankDistance) tankDistance = d;
        }
        for (int i = 0; i < client.npills; i++) {
            if (client.pills[i].armour == ONBOARD || client.pills[i].armour == 0) continue;
            if (client.pills[i].owner != NEUTRAL && (client.pills[i].owner == me || testalliance(client.pills[i].owner, me))) continue;
            float d = mag2f(sub2f(make2f(client.pills[i].x + 0.5f, client.pills[i].y + 0.5f), p));
            if (pillDistance < 0 || d < pillDistance) pillDistance = d;
        }
        fprintf(gRecording.events, "{\"tick\":%d,\"event\":\"hit\",\"armour\":%d,\"lost\":%d,\"tank\":%.2f,\"pill\":%.2f}\n",
                gRecording.tick, client.armour, gRecording.lastArmour - client.armour, tankDistance, pillDistance);
    }
    if (alive != gRecording.lastAlive) {
        if (!alive) gRecording.deaths++;
        if (gRecording.events) {
            fprintf(gRecording.events, "{\"tick\":%d,\"event\":\"%s\",\"x\":%.2f,\"y\":%.2f,\"shells\":%d,\"mines\":%d,\"trees\":%d}\n",
                    gRecording.tick, alive ? "spawn" : "death", p.x, p.y, client.shells, client.mines, client.trees);
        }
    }
    gRecording.lastAlive = alive;
    gRecording.lastArmour = alive ? client.armour : 0;

    if (!gRecording.trace || gRecording.tick % gRecording.traceEvery != 0) return;
    FILE *f = gRecording.trace;
    NSString *state = [debug[@"state"] isKindOfClass: [NSString class]] ? debug[@"state"] : @"";
    NSArray *target = [debug[@"target"] isKindOfClass: [NSArray class]] ? debug[@"target"] : nil;
    fprintf(f, "{\"t\":%d,\"x\":%.3f,\"y\":%.3f,\"arm\":%d,\"sh\":%d,\"mi\":%d,\"tr\":%d,\"boat\":%d,\"alive\":%d,\"pills\":%d,\"s\":",
            gRecording.tick, p.x, p.y, client.armour, client.shells, client.mines, client.trees,
            client.players[me].boat ? 1 : 0, alive ? 1 : 0, carried);
    BrainWriteJSONString(f, state.UTF8String);
    if (target.count == 2) fprintf(f, ",\"tx\":%d,\"ty\":%d", [target[0] intValue], [target[1] intValue]);
    fputs(",\"tanks\":[", f);
    BOOL first = YES;
    for (int i = 0; i < MAX_PLAYERS; i++) {
        if (i == me || !client.players[i].connected) continue;
        fprintf(f, "%s{\"p\":%d,\"x\":%.3f,\"y\":%.3f,\"alive\":%d,\"boat\":%d}", first ? "" : ",", i,
                client.players[i].tank.x, client.players[i].tank.y, client.players[i].dead ? 0 : 1, client.players[i].boat ? 1 : 0);
        first = NO;
    }
    fputs("]}\n", f);
}

static void BrainWriteSummary(const BrainOptions *o)
{
    if (!o->outDir) return;
    NSString *path = [@(o->outDir) stringByAppendingPathComponent: @"summary.json"];
    FILE *f = fopen(path.fileSystemRepresentation, "w");
    if (!f) return;
    int friendly = 0, hostile = 0, neutral = 0;
    for (int i = 0; i < MAX_BASES; i++) {
        const char *r = gRecording.baseRelation[i];
        if (!r) continue;
        if (strcmp(r, "friendly") == 0) friendly++;
        else if (strcmp(r, "hostile") == 0) hostile++;
        else neutral++;
    }
    fprintf(f, "{\n  \"robot\": ");
    BrainWriteJSONString(f, gRobot.name.UTF8String);
    fprintf(f, ",\n  \"ticks\": %d,\n  \"deaths\": %d,\n  \"baseCaptures\": %d,\n  \"pillCaptures\": %d,\n",
            gRecording.tick, gRecording.deaths, gRecording.baseCaptures, gRecording.pillCaptures);
    fprintf(f, "  \"bases\": {\"friendly\": %d, \"hostile\": %d, \"neutral\": %d}\n}\n", friendly, hostile, neutral);
    fclose(f);
}

// MARK: - Engine callbacks

static void BrainSetPlayerStatus(int player)
{
    if (gRecording.started) BrainRecordPlayers();
}

static void BrainSetPillStatus(int pill)
{
    if (gRecording.started) BrainRecordPill(pill, NO);
}

static void BrainSetBaseStatus(int base)
{
    if (gRecording.started) BrainRecordBase(base, NO);
}

static void BrainSetTankStatus(void) {}
static void BrainPlaySound(int sound) {}

static void BrainPrintMessage(int type, const char *text)
{
    printf("%s\n", text);
    fflush(stdout);
    // The robot gets each announcement of the game and each chat line of
    // another player.
    size_t nameLength = strnlen(client.name, MAXNAME);
    if (strncmp(text, client.name, nameLength) != 0 || text[nameLength] != ':') [gRobot receivedMessage: @(text)];
    if (!gRecording.events) return;
    fprintf(gRecording.events, "{\"tick\":%d,\"event\":\"message\",\"type\":%d,\"text\":", gRecording.tick, type);
    BrainWriteJSONString(gRecording.events, text);
    fputs("}\n", gRecording.events);
}

static void BrainJoinProgress(int statuscode, float scale)
{
    if (statuscode == kJoinSUCCESS) {
        printf("Joined the game.\n");
        fflush(stdout);
    }
    else if (statuscode >= kJoinEHOSTNOTFOUND) {
        gRecording.joinError = statuscode;
        fprintf(stdout, "xbolo-brain: cannot join the game (status %d).\n", statuscode);
        fflush(stdout);
    }
}

// Steps the robot on each tick of the client thread, with the client
// locked.
static void BrainLoopUpdate(void)
{
    @autoreleasepool {
        if (client.player < 0) return;
        if (!gRecording.started) {
            gRecording.started = YES;
            gRecording.lastAlive = !client.players[client.player].dead;
            gRecording.lastArmour = client.armour;
            BrainRecordPlayers();
            for (int i = 0; i < client.nbases; i++) BrainRecordBase(i, YES);
            for (int i = 0; i < client.npills; i++) BrainRecordPill(i, YES);
        }
        gRecording.tick++;
        [gRobot step];
        BrainRecordTick(gRecording.trace ? [gRobot lastDebugInfo] : nil);
    }
}

// MARK: - Main

// Opens the file `name` in the output folder for writing, or returns NULL
// without an output folder.
static FILE *BrainOpen(const BrainOptions *o, const char *name)
{
    if (!o->outDir) return NULL;
    NSString *path = [@(o->outDir) stringByAppendingPathComponent: @(name)];
    FILE *f = fopen(path.fileSystemRepresentation, "w");
    if (!f) {
        perror(path.fileSystemRepresentation);
        exit(1);
    }
    return f;
}

// Ends the process after the client thread has stopped: writes the summary
// and closes the recording.
static void BrainFinish(const BrainOptions *o, int status)
{
    if (gRecording.events) fclose(gRecording.events);
    if (gRecording.trace) fclose(gRecording.trace);
    BrainWriteSummary(o);
    exit(status);
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        static BrainOptions o;
        o = BrainParseOptions(argc, argv);

        if (o.outDir) {
            [[NSFileManager defaultManager] createDirectoryAtPath: @(o.outDir) withIntermediateDirectories: YES attributes: nil error: NULL];
            NSString *log = [@(o.outDir) stringByAppendingPathComponent: @"robot.log"];
            if (!freopen(log.fileSystemRepresentation, "w", stderr)) perror("robot.log");
            gRecording.events = BrainOpen(&o, "events.jsonl");
            gRecording.trace = BrainOpen(&o, "trace.jsonl");
            gRecording.traceEvery = o.traceEvery;
        }

        gRobot = [GSRobot robotWithURL: [NSURL fileURLWithPath: @(o.robotPath)]];
        if (!gRobot) {
            fprintf(stdout, "xbolo-brain: cannot load the robot %s\n", o.robotPath);
            return 1;
        }
        gRobot.recordsDebugInfo = o.outDir != NULL;
        NSError *error = nil;
        if (![gRobot loadWithError: &error]) {
            fprintf(stdout, "xbolo-brain: cannot load the robot %s: %s\n", o.robotPath, error.localizedDescription.UTF8String ?: "");
            return 1;
        }

        if (initbolo(BrainSetPlayerStatus, BrainSetPillStatus, BrainSetBaseStatus, BrainSetTankStatus,
                     BrainPlaySound, BrainPrintMessage, BrainJoinProgress, BrainLoopUpdate)) {
            fprintf(stdout, "xbolo-brain: cannot start the engine\n");
            return 1;
        }
        const char *name = o.playerName ?: gRobot.name.UTF8String;
        if (startclient(o.host, (uint16_t)o.port, name, o.password)) {
            fprintf(stdout, "xbolo-brain: cannot start the client\n");
            return 1;
        }

        // The client thread closes its end of the thread pipe when the game
        // ends or the join fails. A signal or the exit of the parent process
        // ends the game for this player.
        dispatch_queue_t queue = dispatch_get_main_queue();
        int threadPipe = client.threadpipe[0];
        dispatch_source_t ended = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)threadPipe, 0, queue);
        dispatch_source_set_event_handler(ended, ^{
            char buf[16];
            ssize_t r = read(threadPipe, buf, sizeof(buf));
            if (r == 0 || (r < 0 && errno != EINTR && errno != EAGAIN)) {
                dispatch_source_cancel(ended);
                BrainFinish(&o, gRecording.joinError >= 0 ? 1 : 0);
            }
        });
        dispatch_resume(ended);

        void (^stop)(void) = ^{
            dispatch_source_cancel(ended);
            stopclient();
            BrainFinish(&o, 0);
        };
        NSMutableArray *sources = [NSMutableArray array];
        for (NSNumber *number in @[ @(SIGINT), @(SIGTERM), @(SIGHUP) ]) {
            int sig = number.intValue;
            signal(sig, SIG_IGN);
            dispatch_source_t s = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, (uintptr_t)sig, 0, queue);
            dispatch_source_set_event_handler(s, stop);
            dispatch_resume(s);
            [sources addObject: s];
        }
        pid_t parent = getppid();
        if (parent > 1) {
            dispatch_source_t s = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, (uintptr_t)parent, DISPATCH_PROC_EXIT, queue);
            dispatch_source_set_event_handler(s, stop);
            dispatch_resume(s);
            [sources addObject: s];
        }
        dispatch_main();
    }
}
