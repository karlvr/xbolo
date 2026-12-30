//
//  main.m
//  XBolo Sim
//
//  Runs one XBolo game without a window and faster than real time. One robot
//  plays on a map, alone or against opponent robots. The server, the client
//  and the robot run on one thread, one tick at a time, so a seed gives the
//  same game every time. Each opponent runs in its own process, because the
//  engine keeps the client in a global structure, and steps when this
//  process tells it to. The tool writes a trace of each tick, a list of
//  events and a summary for the first robot.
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
#include <spawn.h>
#include <sys/wait.h>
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
    // The number of opponent robots, or -1 for the scenario's number, and
    // their bundle, or NULL for the robot of the first player.
    int opponents;
    const char *opponentRobotPath;
    // The domination type of the game, or -1 for the scenario's type.
    int gameType;
    // True when the game hides the mines of other players.
    BOOL hiddenMines;
    // True when the seed moves each start of the map by a few sea tiles.
    BOOL varyStarts;
    // The number of the start at which the player spawns, or -1 for a random
    // start. The first process takes it from the scenario, and gives each
    // opponent its own.
    int startIndex;
    // The tile at which the player spawns on foot, or -1 for the start.
    int spawnX, spawnY;
    // The armour and the shells of the tank at the start, or -1 for those of
    // the game, and its speed in tiles per second along its direction.
    int startArmour, startShells;
    float startSpeed;
    // In client mode, a pattern that the simulator drives the tank with
    // instead of a robot, as "pattern:speed" (see SimScriptKeys), or NULL.
    const char *script;
    // In client mode, the process runs one opponent on the file
    // descriptors of its control socket, datagram socket, tick pipe and done
    // pipe, and logs to logPath.
    BOOL clientMode;
    int clientFds[4];
    const char *logPath;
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
            "                    (X, Y) at the end, in the characters of text maps\n"
            "  --opponents N     play against N opponent robots (default: the scenario's\n"
            "                    number, or 0)\n"
            "  --opponent-robot PATH  the opponents' robot bundle (default: the robot)\n"
            "  --game-type TYPE  open, tournament or strict (default: the scenario's type,\n"
            "                    or open)\n");
}

static SimOptions SimParseOptions(int argc, const char *argv[])
{
    SimOptions o = {
        .playerName = "Robot", .seed = 1, .traceEvery = 1, .dumpRadius = -1,
        .opponents = -1, .gameType = -1, .startIndex = -1, .spawnX = -1, .spawnY = -1,
        .startArmour = -1, .startShells = -1, .startSpeed = 0, .clientFds = { -1, -1, -1, -1 },
    };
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
        else if (strcmp(a, "--opponents") == 0 && v) { o.opponents = MAX(0, MIN(MAX_PLAYERS - 1, atoi(v))); i++; }
        else if (strcmp(a, "--opponent-robot") == 0 && v) { o.opponentRobotPath = v; i++; }
        else if (strcmp(a, "--hidden-mines") == 0) { o.hiddenMines = YES; }
        else if (strcmp(a, "--vary-starts") == 0) { o.varyStarts = YES; }
        else if (strcmp(a, "--game-type") == 0 && v && SimGameTypeFromName(@(v)) >= 0) { o.gameType = SimGameTypeFromName(@(v)); i++; }
        else if (strcmp(a, "--client-mode") == 0 && v &&
                 sscanf(v, "%d,%d,%d,%d", &o.clientFds[0], &o.clientFds[1], &o.clientFds[2], &o.clientFds[3]) == 4) {
            o.clientMode = YES; i++;
        }
        else if (strcmp(a, "--log") == 0 && v) { o.logPath = v; i++; }
        else if (strcmp(a, "--start") == 0 && v) { o.startIndex = atoi(v); i++; }
        else if (strcmp(a, "--spawn") == 0 && v && sscanf(v, "%d,%d", &o.spawnX, &o.spawnY) == 2) { i++; }
        else if (strcmp(a, "--script") == 0 && v) { o.script = v; i++; }
        else if (strcmp(a, "--stocks") == 0 && v
                 && sscanf(v, "%d,%d,%f", &o.startArmour, &o.startShells, &o.startSpeed) == 3) { i++; }
        else { SimUsage(); exit(2); }
    }
    if (o.clientMode) return o;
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
// True when the run ends at the first death (`endOnDeath`). The trace then
// also gives the nearest other tank.
static BOOL gEndOnDeath;
// The players whose tank died while the run ended, as a bit for each player,
// and the players whose tank the client has seen alive.
static unsigned gDeadMask;
// True when the run ends at the first pillbox with 0 armour
// (`endOnPillDeath`), and the tick of that death, or -1.
static BOOL gEndOnPillDeath;
static int gPillDeathTick = -1;
static BOOL gSeenAlive[MAX_PLAYERS];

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

// Returns how the local player relates to a pillbox: "carried" when the
// player's tank carries it, else as SimRelation. A tank that picks a pillbox
// up owns it, so a pillbox that another tank carries is that tank's.
static const char *SimPillRelation(int pill)
{
    BOOL carried = client.pills[pill].armour == ONBOARD && client.pills[pill].owner == client.player;
    return carried ? "carried" : SimRelation(client.pills[pill].owner);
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

// Moves each start of the server's map by up to 3 tiles in each direction, to
// a sea or river tile that `seed` selects. A start stays where it is when no
// such tile is found. It does not use random(), so the rest of the run keeps
// its random numbers. Call it after the server has the map and before a
// player joins.
static void SimVaryStarts(unsigned seed) {
    unsigned state = seed * 2654435761u + 1;
    for (int i = 0; i < server.nstarts; i++) {
        for (int tries = 0; tries < 20; tries++) {
            int x = server.starts[i].x + rand_r(&state) % 7 - 3;
            int y = server.starts[i].y + rand_r(&state) % 7 - 3;
            if (x < 0 || y < 0 || x >= WIDTH || y >= WIDTH) continue;
            GSTile tile = server.terrain[y][x];
            if (tile != kSeaTerrain && tile != kRiverTerrain) continue;
            server.starts[i].x = x;
            server.starts[i].y = y;
            break;
        }
    }
}

// Places the tank of this process at start `index` of the map, facing the
// direction of that start. A tank with a spawn tile (`spawnX` and `spawnY` of
// 0 or more) stands on that tile without a boat. Call it after the join and
// before the first tick: the join has already spawned the tank at a random
// start. An `armour` or `shells` of 0 or more replaces the stock of the game,
// and the tank starts with `speed` in tiles per second.
static void SimPlaceAtStart(int index, int spawnX, int spawnY, int armour, int shells, float speed)
{
    lockclient();
    if (index >= 0 && index < client.nstarts) {
        BOOL onFoot = spawnX >= 0 && spawnY >= 0;
        Vec2f position = onFoot ? make2f(spawnX + 0.5f, spawnY + 0.5f)
                                : make2f(client.starts[index].x + 0.5f, client.starts[index].y + 0.5f);
        if (relocatetank(position, client.starts[index].dir * (kPif / 8.0f))) SimFail("relocatetank");
        if (onFoot) client.players[client.player].boat = 0;
    }
    if (armour >= 0) client.armour = armour;
    if (shells >= 0) client.shells = shells;
    if (speed > 0) client.players[client.player].speed = speed;
    unlockclient();
}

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

// The server's ends of the control sockets of all players and of its
// datagram socket.
static int gServerFds[MAX_PLAYERS + 1];
static int gServerFdCount;
// The client's control and datagram sockets.
static int gClientFds[2];

// Returns true when one of `count` sockets has data to read.
static BOOL SimReadable(const int *fds, int count)
{
    struct pollfd p[MAX_PLAYERS + 1];
    for (int i = 0; i < count; i++) p[i] = (struct pollfd){ fds[i], POLLIN, 0 };
    if (poll(p, count, 0) <= 0) return NO;
    for (int i = 0; i < count; i++) if (p[i].revents & POLLIN) return YES;
    return NO;
}

// MARK: - Opponents and datagrams

// The local datagram socket of the server serves no relay, so this process
// relays the tank updates: it gives each client's datagrams to the server and
// to every other client.
static int gServerFeed = -1;                 // this process's end of the server's datagram socket
static int gRelayFds[MAX_PLAYERS];           // this process's end of each client's datagram socket
static int gRelayCount;

// An opponent robot in its own process.
typedef struct {
    pid_t pid;
    int tick;   // the pipe that tells the opponent to step
    int done;   // the pipe on which the opponent reports a finished step
} SimOpponent;
static SimOpponent gOpponents[MAX_PLAYERS];
static int gOpponentCount;
// The domination type of the game.
static int gGameType;
// The player number of the first robot.
static int gPlayerNumber;

// Relays the datagrams that client `from` sent since the last call.
static void SimRelay(int from)
{
    uint8_t packet[8192];
    for (;;) {
        ssize_t n = recv(gRelayFds[from], packet, sizeof(packet), MSG_DONTWAIT);
        if (n <= 0) break;
        send(gServerFeed, packet, (size_t)n, 0);
        for (int i = 0; i < gRelayCount; i++) {
            if (i != from) send(gRelayFds[i], packet, (size_t)n, MSG_DONTWAIT);
        }
    }
}

// Writes one byte to `fd` and fails when it cannot.
static void SimSignal(int fd, char c)
{
    if (write(fd, &c, 1) != 1) {
        fprintf(stderr, "xbolo-sim: an opponent stopped\n");
        exit(1);
    }
}

// Returns the next byte from `fd`, or 0 at the end of the pipe.
static char SimAwait(int fd)
{
    char c = 0;
    ssize_t n;
    do { n = read(fd, &c, 1); } while (n == -1 && errno == EINTR);
    return n == 1 ? c : 0;
}

// Handles all the I/O that waits for the server: reads until its sockets are
// empty and writes what it has to send.
static void SimPollServer(void)
{
    struct timeval zero = { 0, 0 };
    int passes = 0;
    do {
        if (serverpollio(&zero) == -1) SimFail("serverpollio");
    } while (SimReadable(gServerFds, gServerFdCount) && ++passes < 64);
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
    } while (SimReadable(gClientFds, 2) && ++passes < 64);
}

static void SimSetBuffers(int fd)
{
    int size = 256 * 1024;
    setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &size, sizeof(size));
    setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &size, sizeof(size));
}

// Starts opponent number `index` in its own process, adds it to the game
// and waits until it has joined. The game clock does not move meanwhile.
static void SimStartOpponent(int index, const SimOptions *o, const char *robotPath, int spawnX, int spawnY,
                             int armour, int shells, float speed, const char *script)
{
    int cntl[2], dgram[2], tickPipe[2], donePipe[2];
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, cntl)) SimFail("socketpair");
    if (socketpair(AF_UNIX, SOCK_DGRAM, 0, dgram)) SimFail("socketpair");
    if (pipe(tickPipe) || pipe(donePipe)) SimFail("pipe");
    for (int i = 0; i < 2; i++) { SimSetBuffers(cntl[i]); SimSetBuffers(dgram[i]); }
    // The opponent must not get this process's ends, or it keeps its own
    // tick pipe open.
    int ours[] = { cntl[0], dgram[0], tickPipe[1], donePipe[0] };
    for (int i = 0; i < 4; i++) fcntl(ours[i], F_SETFD, FD_CLOEXEC);
    if (serveraddlocalplayer(cntl[0])) SimFail("serveraddlocalplayer");
    gServerFds[gServerFdCount++] = cntl[0];
    gRelayFds[gRelayCount++] = dgram[0];

    char executable[PATH_MAX];
    uint32_t size = sizeof(executable);
    if (_NSGetExecutablePath(executable, &size)) SimFail("_NSGetExecutablePath");
    char fds[64], seed[32], name[MAXNAME], log[PATH_MAX], start[16], spawn[32], stocks[64];
    snprintf(fds, sizeof(fds), "%d,%d,%d,%d", cntl[1], dgram[1], tickPipe[0], donePipe[1]);
    snprintf(seed, sizeof(seed), "%u", o->seed * 7919u + (uint32_t)index);
    snprintf(name, sizeof(name), "Robot %d", index + 1);
    snprintf(start, sizeof(start), "%d", o->startIndex >= 0 ? index : -1);
    snprintf(spawn, sizeof(spawn), "%d,%d", spawnX, spawnY);
    snprintf(stocks, sizeof(stocks), "%d,%d,%.3f", armour, shells, speed);
    const char *argv[24];
    int argc = 0;
    const char *fixed[] = { executable, "--client-mode", fds, "--robot", robotPath, "--name", name, "--seed", seed,
                            "--start", start, "--spawn", spawn, "--stocks", stocks };
    for (size_t i = 0; i < sizeof(fixed) / sizeof(fixed[0]); i++) argv[argc++] = fixed[i];
    if (script) { argv[argc++] = "--script"; argv[argc++] = script; }
    if (o->outDir) { argv[argc++] = "--log"; argv[argc++] = log; }
    argv[argc] = NULL;
    // The opponent writes its log, and its summary next to it with the
    // extension .json.
    if (o->outDir) snprintf(log, sizeof(log), "%s/opponent-%d.log", o->outDir, index);
    extern char **environ;
    // The opponent gets the environment of this process. For each variable
    // of a tuning robot, a second variable replaces it for the opponent when
    // it is set: XBOPPONENTFIGHTPARAMS replaces XBFIGHTPARAMS,
    // XBOPPONENTFIGHTNET replaces XBFIGHTNET, and XBOPPONENTTAKEPARAMS
    // replaces XBTAKEPARAMS. XBOPPONENTSTYLE replaces the play style XBSTYLE
    // in the same way, and XBOPPONENTFORCEGOAL the forced goal XBFORCEGOAL.
    // An empty value removes it.
    static const char *const replacements[][2] = {
        { "XBFIGHTPARAMS", "XBOPPONENTFIGHTPARAMS" }, { "XBFIGHTNET", "XBOPPONENTFIGHTNET" },
        { "XBTAKEPARAMS", "XBOPPONENTTAKEPARAMS" }, { "XBSTYLE", "XBOPPONENTSTYLE" },
        { "XBFORCEGOAL", "XBOPPONENTFORCEGOAL" },
    };
    const int replacementCount = sizeof(replacements) / sizeof(replacements[0]);
    NSMutableArray<NSString *> *opponentEnvironment = [NSMutableArray array];
    for (char **e = environ; *e; e++) {
        BOOL replaced = NO;
        for (int r = 0; r < replacementCount && !replaced; r++) {
            if (!getenv(replacements[r][1])) continue;
            for (int k = 0; k < 2 && !replaced; k++) {
                size_t length = strlen(replacements[r][k]);
                replaced = strncmp(*e, replacements[r][k], length) == 0 && (*e)[length] == '=';
            }
        }
        if (!replaced) [opponentEnvironment addObject: @(*e)];
    }
    for (int r = 0; r < replacementCount; r++) {
        const char *value = getenv(replacements[r][1]);
        if (value && *value) [opponentEnvironment addObject: [NSString stringWithFormat: @"%s=%s", replacements[r][0], value]];
    }
    char **envp = calloc(opponentEnvironment.count + 1, sizeof(char *));
    for (NSUInteger i = 0; i < opponentEnvironment.count; i++) envp[i] = (char *)opponentEnvironment[i].UTF8String;
    pid_t pid;
    int spawnError = posix_spawn(&pid, executable, NULL, NULL, (char *const *)argv, envp);
    free(envp);
    if (spawnError) SimFail("posix_spawn");
    close(cntl[1]); close(dgram[1]); close(tickPipe[0]); close(donePipe[1]);

    // The join waits for the server, so pump the server until the opponent
    // reports that it has joined.
    for (;;) {
        struct pollfd p = { donePipe[0], POLLIN, 0 };
        if (poll(&p, 1, 0) > 0) break;
        struct timeval wait = { 0, 1000 };
        if (serverpollio(&wait) == -1) SimFail("serverpollio");
    }
    if (SimAwait(donePipe[0]) != 'J') SimFail("opponent join");
    gOpponents[gOpponentCount++] = (SimOpponent){ pid, tickPipe[1], donePipe[0] };
}

// Lets each opponent take its step of the tick, in order, and relays the
// datagrams of each.
static void SimStepOpponents(void)
{
    for (int i = 0; i < gOpponentCount; i++) {
        SimSignal(gOpponents[i].tick, 'T');
        if (SimAwait(gOpponents[i].done) != 'D') {
            fprintf(gErrors ?: stderr, "xbolo-sim: opponent %d stopped\n", i + 1);
            exit(1);
        }
        SimRelay(i + 1);
    }
}

// Ends the opponent processes.
static void SimStopOpponents(void)
{
    for (int i = 0; i < gOpponentCount; i++) {
        SimSignal(gOpponents[i].tick, 'Q');
        close(gOpponents[i].tick);
    }
    for (int i = 0; i < gOpponentCount; i++) waitpid(gOpponents[i].pid, NULL, 0);
}

// The classes of terrain by the top speed of a tank on them.
typedef enum {
    SimSpeedFast,     // road, base, dead pillbox, and water in a boat: 3.125 tiles a second
    SimSpeedGrass,    // 2.34 tiles a second
    SimSpeedForest,   // 1.17 tiles a second
    SimSpeedSlow,     // river, swamp, crater and rubble: 0.59 tiles a second
    SimSpeedClassCount
} SimSpeedClass;

static const char *const SimSpeedClassNames[SimSpeedClassCount] = { "fast", "grass", "forest", "slow" };

// Returns the speed class of the tile under the tank at p. This follows
// maxspeed() in client.c. Call it with the client locked.
static SimSpeedClass SimSpeedClassAt(Vec2f p)
{
    int x = (int)p.x, y = (int)p.y;
    if (x < 0 || y < 0 || x >= WIDTH || y >= WIDTH) return SimSpeedFast;
    for (int i = 0; i < client.nbases; i++) {
        if (client.bases[i].x == x && client.bases[i].y == y) return SimSpeedFast;
    }
    switch (client.terrain[y][x]) {
    case kRiverTerrain: case kSwampTerrain0: case kSwampTerrain1: case kSwampTerrain2: case kSwampTerrain3:
    case kCraterTerrain: case kRubbleTerrain0: case kRubbleTerrain1: case kRubbleTerrain2: case kRubbleTerrain3:
    case kMinedSwampTerrain: case kMinedCraterTerrain: case kMinedRubbleTerrain:
        return SimSpeedSlow;
    case kForestTerrain: case kMinedForestTerrain:
        return SimSpeedForest;
    case kGrassTerrain0: case kGrassTerrain1: case kGrassTerrain2: case kGrassTerrain3: case kMinedGrassTerrain:
        return SimSpeedGrass;
    default:
        return SimSpeedFast;
    }
}

// Sends the builder of this client's tank on a job when the builder is in
// the tank, and returns true when it does. The job tile is a random tile
// that the player sees, `minReach` to `maxReach` tiles from the tank: forest,
// for a tree, or with `treesOnly` false also swamp, a crater, rubble or
// grass, for road. Grass comes only when 48 tries find no other tile, so
// the builder works mostly where it walks slowly. The tank gets the trees
// that road needs.
static BOOL SimSendBuilderJob(float minReach, float maxReach, BOOL treesOnly)
{
    int command = BUILDERNILL;
    GSPoint target = { -1, -1 };
    lockclient();
    __typeof__(client.players[0]) *me = &client.players[client.player];
    if (!treesOnly) client.trees = 40;
    if (me->builderstatus == kBuilderReady && client.nextbuildercommand == BUILDERNILL && !me->dead) {
        Vec2f p = me->tank;
        for (int k = 0; k < 64 && command == BUILDERNILL; k++) {
            float a = (float)(random() % 3600) / 3600.0f * 2.0f * (float)M_PI;
            float r = minReach + (float)(random() % 1000) / 1000.0f * (maxReach - minReach);
            int x = (int)(p.x + cosf(a) * r), y = (int)(p.y - sinf(a) * r);
            if (x < 0 || y < 0 || x >= WIDTH || y >= WIDTH) continue;
            switch (client.seentiles[y][x]) {
            case kForestTile:
                command = BUILDERTREE;
                break;
            case kSwampTile: case kCraterTile: case kRubbleTile:
                if (!treesOnly) command = BUILDERROAD;
                break;
            case kGrassTile:
                if (!treesOnly && k >= 48) command = BUILDERROAD;
                break;
            default:
                break;
            }
            if (command != BUILDERNILL) target = GSMakePoint(x, y);
        }
    }
    unlockclient();
    if (command == BUILDERNILL) return NO;
    buildercommand(command, target);
    return YES;
}

// Sends the builder of a tank that the simulator drives itself out to build
// road, one tile on each trip, when the builder is in the tank. The tiles are
// grass tiles `reach` tiles from the tank, within 60 degrees of the direction
// to the nearest other tank, so the builder works in the open between the
// tanks. The tank gets the trees that the road needs.
static void SimScriptBuilder(float reach)
{
    static int trip = 0;
    GSPoint target = { -1, -1 };
    lockclient();
    client.trees = 40;
    __typeof__(client.players[0]) *me = &client.players[client.player];
    if (me->builderstatus == kBuilderReady && client.nextbuildercommand == BUILDERNILL && !me->dead) {
        Vec2f p = me->tank;
        float toOther = 0, nearest = -1;
        for (int i = 0; i < MAX_PLAYERS; i++) {
            if (i == client.player || !client.players[i].connected || client.players[i].dead) continue;
            Vec2f q = client.players[i].tank;
            float d = hypotf(q.x - p.x, q.y - p.y);
            if (nearest < 0 || d < nearest) { nearest = d; toOther = atan2f(-(q.y - p.y), q.x - p.x); }
        }
        for (int k = 0; k < 16 && target.x < 0; k++, trip++) {
            // Spread the trips over the 120 degrees that face the other tank.
            float a = toOther + ((trip * 7) % 16 / 15.0f - 0.5f) * 2.0f * (float)M_PI / 3.0f;
            int x = (int)(p.x + cosf(a) * reach), y = (int)(p.y - sinf(a) * reach);
            if (x >= 0 && y >= 0 && x < WIDTH && y < WIDTH && client.seentiles[y][x] == kGrassTile) {
                target = GSMakePoint(x, y);
            }
        }
    }
    unlockclient();
    if (target.x >= 0) {
        buildercommand(BUILDERROAD, target);
    }
}

// Returns the keys for one tick of a tank that the simulator drives itself,
// as a target on a shooting range. `script` is "pattern:speed", with the speed
// in tiles per second that the tank keeps. The patterns are still (the tank
// stops), straight (the tank drives on and turns left away from walls and
// water), circle (the tank turns left all the time) and zigzag (the tank turns
// left and right in turns of one second). The pattern builder keeps the tank
// still and sends its builder out to build road `speed` tiles away
// (SimScriptBuilder). The pattern worker keeps the tank still and sends its
// builder on random jobs 2 to `speed` tiles away: trees from forest, and road
// on swamp, craters, rubble and grass (SimSendBuilderJob). The pattern
// fleer is a worker that drives away, as straight at 3 tiles a second, while
// its new builder is in the air after a death. The tank never fires.
static int SimScriptKeys(const char *script, int tick)
{
    char pattern[32] = "";
    float speed = 0;
    sscanf(script, "%31[^:]:%f", pattern, &speed);
    if (strcmp(pattern, "builder") == 0) {
        SimScriptBuilder(speed);
        return BRAKEMASK;
    }
    if (strcmp(pattern, "worker") == 0 || strcmp(pattern, "fleer") == 0) {
        lockclient();
        BOOL inTheAir = client.players[client.player].builderstatus == kBuilderParachute;
        unlockclient();
        if (!inTheAir || strcmp(pattern, "worker") == 0) {
            SimSendBuilderJob(2, speed, NO);
            return BRAKEMASK;
        }
        // A fleer drives away while its new builder is in the air.
        strcpy(pattern, "straight");
        speed = 3;
    }
    BOOL still = strcmp(pattern, "still") == 0;
    lockclient();
    Vec2f p = client.players[client.player].tank;
    float dir = client.players[client.player].dir;
    float v = client.players[client.player].speed;
    BOOL blocked = NO;
    for (int k = 1; k <= 3 && !blocked; k++) {
        int x = (int)(p.x + cosf(dir) * k), y = (int)(p.y - sinf(dir) * k);
        if (x < 0 || y < 0 || x >= WIDTH || y >= WIDTH) { blocked = YES; break; }
        switch (client.terrain[y][x]) {
        case kWallTerrain: case kSeaTerrain: case kRiverTerrain: blocked = YES; break;
        default: break;
        }
    }
    unlockclient();
    int keys = 0;
    if (still || v > speed + 0.1f) keys |= BRAKEMASK;
    else if (v < speed - 0.1f) keys |= ACCELMASK;
    if (still) return keys;
    if (blocked || strcmp(pattern, "circle") == 0) keys |= TURNLMASK;
    else if (strcmp(pattern, "zigzag") == 0) keys |= (tick / TICKSPERSEC) % 2 ? TURNRMASK : TURNLMASK;
    return keys;
}

// Runs one opponent in this process: its client and robot take one step each
// time the tick pipe gives a byte, and report on the done pipe.
static int SimRunOpponent(const SimOptions *o)
{
    if (!freopen(o->logPath ?: "/dev/null", "w", stderr)) return 1;
    if (initbolo(SimSetPlayerStatus, SimSetPillStatus, SimSetBaseStatus, SimSetTankStatus,
                 SimPlaySound, SimPrintMessage, SimJoinProgress, SimLoopUpdate)) SimFail("initbolo");
    srandom(o->seed);
    gClientFds[0] = o->clientFds[0];
    gClientFds[1] = o->clientFds[1];
    if (startclientlocal(o->clientFds[0], o->clientFds[1], o->playerName, NULL)) SimFail("startclientlocal");
    if (joinclientlocal()) SimFail("join");
    if (clientrecvpending()) SimFail("clientrecvpending");
    SimPlaceAtStart(o->startIndex, o->spawnX, o->spawnY, o->startArmour, o->startShells, o->startSpeed);
    if (!o->script) {
        gRobot = [GSRobot robotWithURL: [NSURL fileURLWithPath: @(o->robotPath)]];
        NSError *error = nil;
        if (!gRobot || ![gRobot loadSynchronousWithError: &error]) SimFail("opponent robot");
    }
    SimSignal(o->clientFds[3], 'J');
    int scriptTick = 0;
    int armourLost = 0, hits = 0, shellsFired = 0, lastArmour = client.armour, lastShells = client.shells;
    int deathsAtStart = client.deaths;
    // The builder deaths while the tank lives, and the ticks of movement on
    // each class of terrain, as for the first player.
    int builderDeaths = 0, movingTicks[SimSpeedClassCount] = { 0 };
    // The builder deaths by the class of terrain under the builder on the
    // tick before its death.
    int builderDeathTerrain[SimSpeedClassCount] = { 0 };
    int lastBuilderStatus = client.players[client.player].builderstatus;
    // The landings of new builders, and those of them that got back to the
    // tank.
    int builderLandings = 0, builderHomes = 0;
    BOOL builderLanded = NO;
    // The new builders that are still on their landing tile 30 seconds after
    // the landing, as a builder that walls keep there.
    int builderStuck = 0, landingTick = -1;
    Vec2f landingPoint = { 0, 0 };
    Vec2f lastBuilderPosition = client.players[client.player].builder;
    Vec2f lastPosition = client.players[client.player].tank;
    BOOL lastAlive = NO;
    while (SimAwait(o->clientFds[2]) == 'T') {
        @autoreleasepool {
            SimPollClient();
            gPendingCommand = nil;
            if (clienttick()) SimFail("clienttick");
            if (o->script) {
                int keys = SimScriptKeys(o->script, scriptTick++);
                keyevent(keys, 1);
                keyevent(~keys, 0);
            }
            else if (gPendingCommand) [gRobot applyCommand: gPendingCommand];
            SimPollClient();
        }
        BOOL alive = !client.players[client.player].dead;
        if (alive && client.armour < lastArmour) { armourLost += lastArmour - client.armour; hits++; }
        if (alive && client.shells < lastShells) shellsFired += lastShells - client.shells;
        lastArmour = client.armour;
        lastShells = client.shells;
        lockclient();
        int builderStatus = client.players[client.player].builderstatus;
        if (alive && builderStatus == kBuilderParachute && lastBuilderStatus != kBuilderParachute) {
            builderDeaths++;
            builderDeathTerrain[SimSpeedClassAt(lastBuilderPosition)]++;
        }
        if (lastBuilderStatus == kBuilderParachute && builderStatus != kBuilderParachute) {
            builderLandings++;
            builderLanded = YES;
            landingTick = scriptTick;
            landingPoint = client.players[client.player].builder;
        }
        if (landingTick >= 0 && scriptTick - landingTick >= 30 * TICKSPERSEC) {
            Vec2f b = client.players[client.player].builder;
            if (builderLanded && hypotf(b.x - landingPoint.x, b.y - landingPoint.y) < 0.5f) builderStuck++;
            landingTick = -1;
        }
        if (builderLanded && builderStatus == kBuilderReady) {
            builderHomes++;
            builderLanded = NO;
        }
        lastBuilderStatus = builderStatus;
        lastBuilderPosition = client.players[client.player].builder;
        Vec2f position = client.players[client.player].tank;
        if (alive && lastAlive) {
            float dx = position.x - lastPosition.x, dy = position.y - lastPosition.y;
            if (dx * dx + dy * dy >= 0.005f * 0.005f) movingTicks[SimSpeedClassAt(position)]++;
        }
        unlockclient();
        lastPosition = position;
        lastAlive = alive;
        SimSignal(o->clientFds[3], 'D');
    }
    if (o->logPath) {
        char path[PATH_MAX];
        snprintf(path, sizeof(path), "%.*s.json", (int)(strlen(o->logPath) - 4), o->logPath);
        FILE *f = fopen(path, "w");
        if (f) {
            fprintf(f, "{\"player\": %d, \"deaths\": %d, \"kills\": %d, \"armourLost\": %d, \"hits\": %d, \"shellsFired\": %d, "
                    "\"builderDeaths\": %d, \"builderLandings\": %d, \"builderHomes\": %d, \"builderStuck\": %d, "
                    "\"movingTicks\": {", client.player, client.deaths - deathsAtStart, client.kills,
                    armourLost, hits, shellsFired, builderDeaths, builderLandings, builderHomes, builderStuck);
            for (int i = 0; i < SimSpeedClassCount; i++) {
                fprintf(f, "%s\"%s\": %d", i ? ", " : "", SimSpeedClassNames[i], movingTicks[i]);
            }
            fprintf(f, "}, \"builderDeathTerrain\": {");
            for (int i = 0; i < SimSpeedClassCount; i++) {
                fprintf(f, "%s\"%s\": %d", i ? ", " : "", SimSpeedClassNames[i], builderDeathTerrain[i]);
            }
            fprintf(f, "}}\n");
            fclose(f);
        }
    }
    return 0;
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
    int lastArmour;         // the armour of the tank on the last tick
    int lastShells;         // the shells of the tank on the last tick, or -1 before the first
    int armourLost;         // the armour that the tank lost to hits while alive
    int hits;               // the falls of the armour while alive
    int shellsFired;        // the shells that left the tank while alive
    int movingTicks[4];     // the ticks of movement on each SimSpeedClass
    int builderDeaths;      // the deaths of the builder while the tank lives
    int lastBuilderStatus;  // the builder status on the last tick
    int builderLandings;    // the landings of new builders
    int builderHomes;       // the new builders that got back to the tank after a landing
    BOOL builderLanded;     // true from a landing until that builder is in the tank
    // The ticks of movement on each tile of forest or slow terrain, by y
    // and x, and the class of the tile at the last of them.
    int slowTileTicks[WIDTH][WIDTH];
    uint8_t slowTileClass[WIDTH][WIDTH];
} SimMetrics;

// The robot's last planned path, for pictures. The metrics struct cannot own it.
static NSArray<NSArray<NSNumber *> *> *gLastPath;

// Kills the robot's builder at the second `second`, once it is out of the
// tank (the simulator sends it on a job when it is in the tank), and builds walls round the tile where the new builder lands when the
// robot's tank is 3 tiles from it (`jailRobotBuilder`), or one wall on that
// tile itself with `onLanding`. Call it after each tick. Does nothing when
// `second` is 0.
static void SimJailRobotBuilder(int second, BOOL onLanding)
{
    static int state = 0;   // 0 waits for the kill, 1 waits to build, 2 is done
    static GSPoint landing;
    if (second <= 0 || state == 2 || gTick < second * TICKSPERSEC) return;
    lockclient();
    __typeof__(client.players[0]) *me = &client.players[client.player];
    BOOL out = me->builderstatus != kBuilderReady && me->builderstatus != kBuilderParachute;
    Vec2f tank = me->tank;
    if (state == 0 && me->builderstatus == kBuilderReady && !me->dead) {
        // Send the builder out on any job, so that it can die.
        unlockclient();
        SimSendBuilderJob(1, 8, NO);
        return;
    }
    if (state == 0 && out && !me->dead) {
        landing = GSMakePoint((int)tank.x, (int)tank.y);
        if (simkillbuilder()) SimFail("simkillbuilder");
        state = 1;
        if (gEvents) fprintf(gEvents, "{\"tick\":%d,\"event\":\"jail\",\"x\":%d,\"y\":%d}\n", gTick, landing.x, landing.y);
    }
    unlockclient();
    if (state != 1 || hypotf(tank.x - (landing.x + 0.5f), tank.y - (landing.y + 0.5f)) < 3) return;
    lockserver();
    int walls = 0;
    for (int dy = -1; dy <= 1; dy++) {
        for (int dx = -1; dx <= 1; dx++) {
            if ((dx == 0 && dy == 0) != onLanding) continue;
            int built = simbuildwall(landing.x + dx, landing.y + dy);
            if (built < 0) SimFail("simbuildwall");
            walls += built;
        }
    }
    unlockserver();
    state = 2;
    if (gEvents) fprintf(gEvents, "{\"tick\":%d,\"event\":\"jailWalls\",\"walls\":%d}\n", gTick, walls);
}

// Returns true when a tank that the client saw alive is dead, and records the
// dead players in gDeadMask. Call it after each tick.
// Returns true when a pillbox that is not in a tank has 0 armour, and keeps
// the tick of the first such death in `gPillDeathTick`.
static BOOL SimFindPillDeath(void)
{
    lockclient();
    BOOL dead = NO;
    for (int i = 0; i < client.npills; i++) {
        if (client.pills[i].armour == 0) dead = YES;
    }
    unlockclient();
    if (dead && gPillDeathTick < 0) gPillDeathTick = gTick;
    return dead;
}

static BOOL SimFindDeaths(void)
{
    lockclient();
    for (int i = 0; i < MAX_PLAYERS; i++) {
        if (i != client.player && !client.players[i].connected) continue;
        if (!client.players[i].dead) gSeenAlive[i] = YES;
        else if (gSeenAlive[i]) gDeadMask |= 1u << i;
    }
    unlockclient();
    return gDeadMask != 0;
}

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
    // The phase of a pillbox attack, after a slash.
    if ([debug[@"phase"] isKindOfClass: [NSString class]]) {
        state = [NSString stringWithFormat: @"%@/%@", state, debug[@"phase"]];
    }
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

    // The goal choices of the robot, when it records them (XBDECISIONS),
    // as events with the tick in front.
    NSArray *decisions = [debug[@"decisions"] isKindOfClass: [NSArray class]] ? debug[@"decisions"] : nil;
    for (id record in decisions) {
        if (!gEvents || ![record isKindOfClass: [NSString class]]) continue;
        const char *text = [record UTF8String];
        if (text[0] != '{') continue;
        fprintf(gEvents, "{\"tick\":%d,\"event\":\"decision\",%s\n", gTick, text + 1);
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
    // Each change of a tile, such as a wall that shells damage or a wall
    // that the builder builds, for studies of how cover lasts.
    static GSTile lastTerrain[WIDTH][WIDTH];
    static BOOL haveTerrain = NO;
    if (gEvents) {
        if (haveTerrain) {
            for (int y = 0; y < WIDTH; y++) {
                if (memcmp(lastTerrain[y], client.terrain[y], WIDTH) == 0) continue;
                for (int x = 0; x < WIDTH; x++) {
                    if (lastTerrain[y][x] != client.terrain[y][x]) {
                        fprintf(gEvents, "{\"tick\":%d,\"event\":\"tile\",\"x\":%d,\"y\":%d,\"from\":%d,\"to\":%d}\n",
                                gTick, x, y, lastTerrain[y][x], client.terrain[y][x]);
                    }
                }
            }
        }
        memcpy(lastTerrain, client.terrain, sizeof(lastTerrain));
        haveTerrain = YES;
    }
    // Each pillbox shell, when it leaves the pillbox.
    static int lastPillShells = 0;
    if (gEvents) {
        int pillShells = 0;
        for (struct ListNode *node = nextlist(&client.players[client.player].shells); node; node = nextlist(node)) {
            struct Shell *shell = ptrlist(node);
            if (shell->pill) pillShells++;
        }
        if (pillShells > lastPillShells) {
            fprintf(gEvents, "{\"tick\":%d,\"event\":\"pillshells\",\"count\":%d,\"new\":%d}\n",
                    gTick, pillShells, pillShells - lastPillShells);
        }
        lastPillShells = pillShells;
    }
    int me = client.player;
    int builderStatus = client.players[me].builderstatus;
    Vec2f p = client.players[me].tank;
    BOOL alive = !client.players[me].dead;
    float speed = client.players[me].speed;
    SimSpeedClass speedClass = SimSpeedClassAt(p);
    snprintf(line, sizeof(line),
             "{\"t\":%d,\"x\":%.4f,\"y\":%.4f,\"a\":%.4f,\"h\":%d,\"v\":%.4f,\"w\":%.4f,"
             "\"arm\":%d,\"sh\":%d,\"mi\":%d,\"tr\":%d,\"boat\":%d,\"obs\":%d,\"alive\":%d,\"keys\":\"%s\","
             "\"tc\":%d,\"gr\":%.3f,\"s\":\"%s\",\"tx\":%d,\"ty\":%d}",
             client.players[me].seq, p.x, p.y, client.players[me].dir, headingfordir(client.players[me].dir),
             speed, client.players[me].turnspeed,
             client.armour, client.shells, client.mines, client.trees,
             client.players[me].boat ? 1 : 0, client.obstructed ? 1 : 0, alive ? 1 : 0, keys,
             (int)speedClass, client.range, state.UTF8String, targetX, targetY);
    // The builder while it is out of the tank: its status as in bolo.h
    // (1 goes to its tile, 2 works, 3 waits, 4 returns, 5 parachutes) and its
    // position.
    if (client.players[me].builderstatus != kBuilderReady) {
        size_t n = strlen(line);
        snprintf(line + n - 1, sizeof(line) - n + 1, ",\"bs\":%d,\"bx\":%.2f,\"by\":%.2f}",
                 client.players[me].builderstatus, client.players[me].builder.x, client.players[me].builder.y);
    }
    if (gEndOnDeath) {
        // The nearest other tank that lives: its position, angle and speed.
        int nearest = -1;
        float nearestDistance = 0;
        for (int i = 0; i < MAX_PLAYERS; i++) {
            if (i == me || !client.players[i].connected || client.players[i].dead) continue;
            float d = mag2f(sub2f(client.players[i].tank, p));
            if (nearest < 0 || d < nearestDistance) { nearest = i; nearestDistance = d; }
        }
        if (nearest >= 0) {
            size_t n = strlen(line);
            snprintf(line + n - 1, sizeof(line) - n + 1, ",\"ex\":%.4f,\"ey\":%.4f,\"ea\":%.4f,\"ev\":%.4f}",
                     client.players[nearest].tank.x, client.players[nearest].tank.y, client.players[nearest].dir,
                     client.players[nearest].speed);
        }
    }
    int deaths = client.deaths;
    BOOL obstructed = client.obstructed;
    // A fall of the armour is a hit. The distances to the nearest enemy tank
    // and to the nearest live pillbox that is not the player's tell what
    // likely fired. A player does not get them, so only the simulator records
    // them.
    if (gEvents && alive && client.armour < m->lastArmour) {
        float tankDistance = -1, pillDistance = -1;
        for (int i = 0; i < MAX_PLAYERS; i++) {
            if (i == me || !client.players[i].connected || client.players[i].dead) continue;
            float d = mag2f(sub2f(client.players[i].tank, p));
            if (tankDistance < 0 || d < tankDistance) tankDistance = d;
        }
        for (int i = 0; i < client.npills; i++) {
            if (client.pills[i].armour == ONBOARD || client.pills[i].armour == 0 || client.pills[i].owner == me) continue;
            float d = mag2f(sub2f(make2f(client.pills[i].x + 0.5f, client.pills[i].y + 0.5f), p));
            if (pillDistance < 0 || d < pillDistance) pillDistance = d;
        }
        fprintf(gEvents, "{\"tick\":%d,\"event\":\"hit\",\"armour\":%d,\"lost\":%d,\"tank\":%.2f,\"pill\":%.2f}\n",
                gTick, client.armour, m->lastArmour - client.armour, tankDistance, pillDistance);
    }
    if (alive && client.armour < m->lastArmour) { m->armourLost += m->lastArmour - client.armour; m->hits++; }
    if (alive && m->lastShells >= 0 && client.shells < m->lastShells) m->shellsFired += m->lastShells - client.shells;
    m->lastShells = client.shells;
    m->lastArmour = alive ? client.armour : 0;
    unlockclient();

    SimHash(m, line);
    if (gTrace && gTick % o->traceEvery == 0) {
        fputs(line, gTrace);
        fputc('\n', gTrace);
    }

    if (alive && builderStatus == kBuilderParachute && m->lastBuilderStatus != kBuilderParachute) m->builderDeaths++;
    if (m->lastBuilderStatus == kBuilderParachute && builderStatus != kBuilderParachute) {
        m->builderLandings++;
        m->builderLanded = YES;
    }
    if (m->builderLanded && builderStatus == kBuilderReady) {
        m->builderHomes++;
        m->builderLanded = NO;
    }
    m->lastBuilderStatus = builderStatus;
    if (alive) {
        m->aliveTicks++;
        if (obstructed) m->obstructedTicks++;
        if (m->lastAlive) {
            float dx = p.x - m->lastPosition.x, dy = p.y - m->lastPosition.y;
            float step = sqrtf(dx * dx + dy * dy);
            if (step < 1.0f) m->distance += step;
            if (cmd && cmd.accelerate && !cmd.decelerate && step < 0.005f) m->stalledTicks++;
            if (step >= 0.005f) {
                m->movingTicks[speedClass]++;
                int x = (int)p.x, y = (int)p.y;
                if ((speedClass == SimSpeedSlow || speedClass == SimSpeedForest) && x >= 0 && y >= 0 && x < WIDTH && y < WIDTH) {
                    m->slowTileTicks[y][x]++;
                    m->slowTileClass[y][x] = (uint8_t)speedClass;
                }
            }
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
    fprintf(f, "  \"deaths\": %d,\n  \"kills\": %d,\n  \"opponents\": %d,\n", deaths, kills, gOpponentCount);
    lockclient();
    int endArmour = client.players[client.player].dead ? 0 : client.armour, endShells = client.shells;
    unlockclient();
    fprintf(f, "  \"endArmour\": %d,\n  \"endShells\": %d,\n  \"pillDeathTick\": %d,\n  \"pillArmour\": [", endArmour, endShells, gPillDeathTick);
    lockclient();
    for (int i = 0; i < client.npills; i++) {
        fprintf(f, "%s%d", i ? ", " : "", client.pills[i].armour == ONBOARD ? -1 : client.pills[i].armour);
    }
    unlockclient();
    fprintf(f, "],\n");
    fprintf(f, "  \"player\": %d,\n  \"armourLost\": %d,\n  \"hits\": %d,\n  \"shellsFired\": %d,\n"
            "  \"builderDeaths\": %d,\n  \"builderLandings\": %d,\n  \"builderHomes\": %d,\n  \"deadPlayers\": [",
            gPlayerNumber, m->armourLost, m->hits, m->shellsFired, m->builderDeaths, m->builderLandings,
            m->builderHomes);

    for (int i = 0, n = 0; i < MAX_PLAYERS; i++) {
        if (gDeadMask & (1u << i)) fprintf(f, "%s%d", n++ ? ", " : "", i);
    }
    fprintf(f, "],\n");
    fprintf(f, "  \"gameType\": \"%s\",\n", SimGameTypeName(gGameType).UTF8String);
    fprintf(f, "  \"distance\": %.2f,\n  \"aliveTicks\": %d,\n  \"obstructedTicks\": %d,\n  \"stalledTicks\": %d,\n",
            m->distance, m->aliveTicks, m->obstructedTicks, m->stalledTicks);
    fprintf(f, "  \"movingTicks\": {");
    for (int i = 0; i < SimSpeedClassCount; i++) {
        fprintf(f, "%s\"%s\": %d", i ? ", " : "", SimSpeedClassNames[i], m->movingTicks[i]);
    }
    fprintf(f, "},\n");
    // The 20 tiles of forest or slow terrain with the most ticks of movement.
    fprintf(f, "  \"slowTiles\": [");
    int shown[20][2];
    int shownCount = 0;
    for (int n = 0; n < 20; n++) {
        int bestX = -1, bestY = -1, best = 0;
        for (int y = 0; y < WIDTH; y++) {
            for (int x = 0; x < WIDTH; x++) {
                int ticks = m->slowTileTicks[y][x];
                if (ticks <= best) continue;
                BOOL done = NO;
                for (int k = 0; k < shownCount; k++) done = done || (shown[k][0] == x && shown[k][1] == y);
                if (!done) { best = ticks; bestX = x; bestY = y; }
            }
        }
        if (bestX < 0) break;
        shown[shownCount][0] = bestX;
        shown[shownCount][1] = bestY;
        shownCount++;
        fprintf(f, "%s{\"x\": %d, \"y\": %d, \"class\": \"%s\", \"ticks\": %d}", n ? ", " : "", bestX, bestY,
                SimSpeedClassNames[m->slowTileClass[bestY][bestX]], best);
    }
    fprintf(f, "],\n");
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
        if (o.clientMode) return SimRunOpponent(&o);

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

        // The server's datagram socket is fed by the relay (feed), and the
        // client's datagram socket leads to the relay (dgram).
        int cntl[2], dgram[2], feed[2];
        if (socketpair(AF_UNIX, SOCK_STREAM, 0, cntl)) SimFail("socketpair");
        if (socketpair(AF_UNIX, SOCK_DGRAM, 0, dgram)) SimFail("socketpair");
        if (socketpair(AF_UNIX, SOCK_DGRAM, 0, feed)) SimFail("socketpair");
        for (int i = 0; i < 2; i++) { SimSetBuffers(cntl[i]); SimSetBuffers(dgram[i]); SimSetBuffers(feed[i]); }
        gServerFds[0] = cntl[0]; gServerFds[1] = feed[0]; gServerFdCount = 2;
        gClientFds[0] = cntl[1]; gClientFds[1] = dgram[1];
        gServerFeed = feed[1];
        gRelayFds[0] = dgram[0]; gRelayCount = 1;
        // Opponent processes must not get the sockets of this process.
        int ours[] = { cntl[0], cntl[1], dgram[0], dgram[1], feed[0], feed[1] };
        for (int i = 0; i < 6; i++) fcntl(ours[i], F_SETFD, FD_CLOEXEC);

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
        if (o.gameType < 0) o.gameType = scenario ? scenario.gameType : kOpenGame;
        gGameType = o.gameType;
        struct Domination domination = { o.gameType, 1000000 };
        if (setupserverlocal(feed[0], 0, map.bytes, map.length, NULL, 0, o.hiddenMines ? 1 : 0, 0, kDominationGameType, &domination)) SimFail("setupserverlocal");
        if (o.varyStarts) SimVaryStarts(o.seed);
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

        int opponents = o.opponents >= 0 ? o.opponents : (scenario ? scenario.opponents : 0);
        gEndOnDeath = scenario.endOnDeath;
        gEndOnPillDeath = scenario.endOnPillDeath;
        gPlayerNumber = client.player;
        // The spawn tile of player i, or -1.
        int (^spawnTile)(int, int) = ^int(int i, int axis) {
            return i < (int)scenario.spawns.count ? scenario.spawns[i][axis].intValue : -1;
        };
        // The armour, the shells and the speed of player i at the start, or
        // -1, -1 and 0 for those of the game.
        float (^stock)(int, int) = ^float(int i, int k) {
            return i < (int)scenario.stocks.count ? [scenario.stocks[i][k] floatValue] : (k == 2 ? 0 : -1);
        };
        if (scenario.fixedStarts) {
            o.startIndex = 0;
            SimPlaceAtStart(0, spawnTile(0, 0), spawnTile(0, 1), (int)stock(0, 0), (int)stock(0, 1), stock(0, 2));
        }
        for (int i = 1; i <= opponents; i++) {
            SimStartOpponent(i, &o, o.opponentRobotPath ?: robotURL.path.fileSystemRepresentation, spawnTile(i, 0), spawnTile(i, 1),
                             (int)stock(i, 0), (int)stock(i, 1), stock(i, 2), scenario.opponentScript.UTF8String);
        }

        gTrace = SimOpen(&o, "trace.jsonl");
        gEvents = SimOpen(&o, "events.jsonl");
        SimMetrics metrics = { 0 };
        metrics.lastShells = -1;
        metrics.traceHash = 14695981039346656037ull;
        metrics.trail = malloc(sizeof(Vec2f) * (size_t)MAX(1, o.ticks));
        metrics.lastPathVersion = -1;
        if (o.outDir && o.framesEvery > 0) {
            char frames[PATH_MAX];
            snprintf(frames, sizeof(frames), "%s/frames", o.outDir);
            mkdir(frames, 0755);
        }

        // The stocks of `--stocks` for a run without spawn tiles.
        if (o.startIndex < 0 && o.startArmour >= 0) SimPlaceAtStart(-1, -1, -1, o.startArmour, o.startShells, 0);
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
                // An errand of the robot's builder (`robotErrands`).
                if (scenario.robotErrands > 0 && gTick > 0 && gTick % (scenario.robotErrands * TICKSPERSEC) == 0) {
                    SimSendBuilderJob(2, 5, YES);
                }
                SimJailRobotBuilder(scenario.jailRobotBuilder, scenario.jailOnLanding);
                SimPollClient();
                SimRelay(0);
                SimStepOpponents();
                NSDictionary<NSString *, id> *debug = [gRobot debugInfo];
                SimRecordTick(&metrics, command, debug, &o);
                if (o.outDir && o.framesEvery > 0 && gTick % o.framesEvery == 0) SimWriteFrame(&o, &metrics, debug);
                if (gEndOnDeath && SimFindDeaths()) break;
                if (gEndOnPillDeath && SimFindPillDeath()) break;
            }
        }
        double wallSeconds = -start.timeIntervalSinceNow;
        SimStopOpponents();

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
