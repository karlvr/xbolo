//
//  SimScenario.m
//  XBolo Sim
//

#import "SimScenario.h"
#include "bmap.h"
#include "bolo.h"
#include "terrain.h"

@implementation SimRunResult
- (instancetype)init
{
    if (self = [super init]) {
        _captureTicks = @[];
    }
    return self;
}
@end

@implementation SimScenario {
    // The expectations, or -1 when the scenario does not give one.
    int _expectedCaptures;
    int _maxCaptureTick;
    int _expectedPillCaptures;
    int _expectedPlacedPills;
    int _maxDeaths;
}

static NSError *SimScenarioError(NSString *path, NSString *message)
{
    return [NSError errorWithDomain: @"SimScenario" code: 1
                           userInfo: @{ NSLocalizedDescriptionKey: [NSString stringWithFormat: @"%@: %@", path, message] }];
}

static int SimInt(id value, int fallback)
{
    return [value respondsToSelector: @selector(intValue)] ? [value intValue] : fallback;
}

// The engine numbers of the domination types, by name.
static NSDictionary<NSString *, NSNumber *> *SimGameTypes(void)
{
    return @{ @"open": @(kOpenGame), @"tournament": @(kTournamentGame), @"strict": @(kStrictGame) };
}

int SimGameTypeFromName(NSString *name)
{
    NSNumber *type = SimGameTypes()[name];
    return type ? type.intValue : -1;
}

NSString *SimGameTypeName(int gameType)
{
    return [SimGameTypes() allKeysForObject: @(gameType)].firstObject ?: @"unknown";
}

// Converts a text map to the .bmap format. Returns nil with an error for an
// unknown character or a map that does not fit. saveMap() takes terrain
// values from terrain.h, not tiles.
static NSData *SimMapFromText(NSArray<NSString *> *rows, int originX, int originY, int startDir, NSArray *startDirs, NSArray *pillStocks, NSString *path, NSError **error)
{
    static GSTile terrain[WIDTH][WIDTH];
    for (int y = 0; y < WIDTH; y++)
        for (int x = 0; x < WIDTH; x++)
            terrain[y][x] = defaultTile(x, y) == kSeaTile ? kSeaTerrain : kMinedSeaTerrain;

    struct BMAP_PillInfo pills[MAX_PILLS];
    struct BMAP_BaseInfo bases[MAX_BASES];
    struct BMAP_StartInfo starts[MAX_STARTS];
    int npills = 0, nbases = 0, nstarts = 0;

    for (NSUInteger row = 0; row < rows.count; row++) {
        NSString *line = rows[row];
        for (NSUInteger column = 0; column < line.length; column++) {
            int x = originX + (int)column, y = originY + (int)row;
            if (x < X_MIN_MINE || x > X_MAX_MINE || y < Y_MIN_MINE || y > Y_MAX_MINE) {
                if (error) *error = SimScenarioError(path, @"the map does not fit inside the mine border");
                return nil;
            }
            unichar c = [line characterAtIndex: column];
            int t;
            switch (c) {
                case '#': t = kWallTerrain; break;
                case '=': t = kRoadTerrain; break;
                case '.': t = kGrassTerrain0; break;
                case 'T': t = kForestTerrain; break;
                case '~': t = kRiverTerrain; break;
                case '%': t = kSwampTerrain0; break;
                case 'o': t = kCraterTerrain; break;
                case ':': t = kRubbleTerrain0; break;
                case ' ': case '-': t = kSeaTerrain; break;
                case 'b': t = kBoatTerrain; break;
                case 'm': t = kMinedGrassTerrain; break;
                case 'B': case 'H': case 'W': case 'F':
                    if (nbases == MAX_BASES) { if (error) *error = SimScenarioError(path, @"too many bases"); return nil; }
                    // A hostile base (H) belongs to player 1: the first
                    // opponent, or a player who is not in the game. A weak
                    // hostile base (W) has 3 armour, so shells go through it.
                    // A base F belongs to player 0, the robot under test.
                    bases[nbases++] = (struct BMAP_BaseInfo){ x, y, c == 'H' || c == 'W' ? 1 : c == 'F' ? 0 : NEUTRAL,
                        c == 'W' ? 3 : MAX_BASE_ARMOUR, MAX_BASE_SHELLS, MAX_BASE_MINES };
                    t = kRoadTerrain;
                    break;
                case 'C':
                    // A pillbox C is in the tank of player 0 at the start.
                    if (npills == MAX_PILLS) { if (error) *error = SimScenarioError(path, @"too many pills"); return nil; }
                    pills[npills++] = (struct BMAP_PillInfo){ x, y, 0, ONBOARD, MAX_PILL_SPEED };
                    t = kGrassTerrain0;
                    break;
                case 'P': case 'Q': case 'R':
                    if (npills == MAX_PILLS) { if (error) *error = SimScenarioError(path, @"too many pills"); return nil; }
                    // A pillbox Q belongs to player 1, and a pillbox R to
                    // player 0.
                    pills[npills++] = (struct BMAP_PillInfo){ x, y, c == 'Q' ? 1 : c == 'R' ? 0 : NEUTRAL,
                        MAX_PILL_ARMOUR, MAX_PILL_SPEED };
                    t = kGrassTerrain0;
                    break;
                case 's':
                    if (nstarts == MAX_STARTS) { if (error) *error = SimScenarioError(path, @"too many starts"); return nil; }
                    // Each start can have its own direction, in the order of the starts.
                    starts[nstarts] = (struct BMAP_StartInfo){ x, y, startDir };
                    if (nstarts < (int)startDirs.count) starts[nstarts].dir = SimInt(startDirs[nstarts], startDir) & 15;
                    nstarts++;
                    t = kSeaTerrain;
                    break;
                case 'S':
                    if (error) *error = SimScenarioError(path, @"a start must be at sea: use s, not S (the game makes every start tile deep sea)");
                    return nil;
                default:
                    if (error) *error = SimScenarioError(path, [NSString stringWithFormat: @"unknown map character '%C' at row %lu", c, (unsigned long)row + 1]);
                    return nil;
            }
            terrain[y][x] = t;
        }
    }
    if (nstarts == 0) {
        if (error) *error = SimScenarioError(path, @"the map has no start (s)");
        return nil;
    }

    // Each entry of `pillStocks` gives the armour (0 to 15) and the fire
    // interval (in 20 ms units; less than 50 is an angry pillbox) of the
    // pillbox with its number, in reading order.
    for (NSUInteger i = 0; i < pillStocks.count && i < (NSUInteger)npills; i++) {
        NSArray *stock = [pillStocks[i] isKindOfClass: [NSArray class]] ? pillStocks[i] : nil;
        if (stock.count != 2) continue;
        pills[i].armour = (uint8_t)MAX(0, MIN(MAX_PILL_ARMOUR, SimInt(stock[0], MAX_PILL_ARMOUR)));
        pills[i].speed = (uint8_t)MAX(1, MIN(MAX_PILL_SPEED, SimInt(stock[1], MAX_PILL_SPEED)));
    }

    struct BMAP_Preamble preamble;
    memcpy(preamble.ident, MAP_FILE_IDENT, MAP_FILE_IDENT_LEN);
    preamble.version = CURRENT_MAP_VERSION;
    preamble.npills = npills;
    preamble.nbases = nbases;
    preamble.nstarts = nstarts;
    void *data = NULL;
    ssize_t size = saveMap(&data, &preamble, pills, bases, starts, terrain);
    if (size < 0 || !data) {
        if (error) *error = SimScenarioError(path, @"saveMap failed");
        return nil;
    }
    return [NSData dataWithBytesNoCopy: data length: (NSUInteger)size freeWhenDone: YES];
}

+ (nullable instancetype)scenarioWithContentsOfFile:(NSString *)path error:(NSError **)error
{
    NSData *json = [NSData dataWithContentsOfFile: path options: 0 error: error];
    if (!json) return nil;
    NSDictionary *d = [NSJSONSerialization JSONObjectWithData: json options: 0 error: error];
    if (![d isKindOfClass: [NSDictionary class]]) {
        if (error && !*error) *error = SimScenarioError(path, @"the file is not a JSON object");
        return nil;
    }

    SimScenario *s = [SimScenario new];
    s->_name = path.lastPathComponent.stringByDeletingPathExtension;
    s->_summary = [d[@"description"] isKindOfClass: [NSString class]] ? d[@"description"] : @"";
    s->_ticks = SimInt(d[@"ticks"], 0);
    NSArray *seeds = [d[@"seeds"] isKindOfClass: [NSArray class]] ? d[@"seeds"] : nil;
    s->_seeds = seeds.count ? seeds : @[ @1 ];
    s->_opponents = MAX(0, MIN(MAX_PLAYERS - 1, SimInt(d[@"opponents"], 0)));
    NSString *gameType = [d[@"gameType"] isKindOfClass: [NSString class]] ? d[@"gameType"] : @"open";
    s->_gameType = SimGameTypeFromName(gameType);
    if (s->_gameType < 0) {
        if (error) *error = SimScenarioError(path, [NSString stringWithFormat: @"the game type %@ is not open, tournament or strict", gameType]);
        return nil;
    }

    s->_spawns = @[];
    NSMutableArray *stocks = [NSMutableArray array];
    for (id stock in [d[@"stocks"] isKindOfClass: [NSArray class]] ? d[@"stocks"] : @[]) {
        if ([stock isKindOfClass: [NSArray class]] && [stock count] == 3) [stocks addObject: stock];
    }
    s->_stocks = stocks;
    s->_opponentScript = [d[@"opponentScript"] isKindOfClass: [NSString class]] ? d[@"opponentScript"] : nil;
    s->_fixedStarts = SimInt(d[@"fixedStarts"], 0) != 0;
    s->_endOnDeath = SimInt(d[@"endOnDeath"], 0) != 0;
    s->_endOnPillDeath = SimInt(d[@"endOnPillDeath"], 0) != 0;
    s->_robotErrands = SimInt(d[@"robotErrands"], 0);
    s->_jailRobotBuilder = SimInt(d[@"jailRobotBuilder"], 0);
    s->_jailOnLanding = SimInt(d[@"jailOnLanding"], 0) != 0;

    NSDictionary *expect = [d[@"expect"] isKindOfClass: [NSDictionary class]] ? d[@"expect"] : @{};
    s->_expectedCaptures = SimInt(expect[@"captures"], -1);
    s->_maxCaptureTick = SimInt(expect[@"maxCaptureTick"], -1);
    s->_expectedPillCaptures = SimInt(expect[@"pillCaptures"], -1);
    s->_expectedPlacedPills = SimInt(expect[@"placedPills"], -1);
    s->_maxDeaths = SimInt(expect[@"maxDeaths"], -1);

    if ([d[@"mapFile"] isKindOfClass: [NSString class]]) {
        NSString *mapPath = [path.stringByDeletingLastPathComponent stringByAppendingPathComponent: d[@"mapFile"]];
        s->_mapData = [NSData dataWithContentsOfFile: mapPath options: 0 error: error];
        if (!s->_mapData) return nil;
    }
    else if ([d[@"map"] isKindOfClass: [NSArray class]]) {
        NSArray *origin = [d[@"origin"] isKindOfClass: [NSArray class]] ? d[@"origin"] : @[ @100, @100 ];
        NSArray *startDirs = [d[@"startDirs"] isKindOfClass: [NSArray class]] ? d[@"startDirs"] : @[];
        NSMutableArray *spawns = [NSMutableArray array];
        for (id spawn in [d[@"spawns"] isKindOfClass: [NSArray class]] ? d[@"spawns"] : @[]) {
            if ([spawn isKindOfClass: [NSArray class]] && [spawn count] == 2) {
                [spawns addObject: @[ @(SimInt(origin[0], 100) + SimInt(spawn[0], 0)), @(SimInt(origin[1], 100) + SimInt(spawn[1], 0)) ]];
            }
        }
        s->_spawns = spawns;
        s->_mapData = SimMapFromText(d[@"map"], SimInt(origin[0], 100), SimInt(origin[1], 100),
                                     SimInt(d[@"startDir"], 0), startDirs,
                                     [d[@"pillStocks"] isKindOfClass: [NSArray class]] ? d[@"pillStocks"] : @[], path, error);
        if (!s->_mapData) return nil;
    }
    else {
        if (error) *error = SimScenarioError(path, @"the scenario needs map or mapFile");
        return nil;
    }
    return s;
}

- (NSArray<NSString *> *)failuresForResult:(SimRunResult *)result
{
    NSArray<NSNumber *> *captureTicks = result.captureTicks;
    int deaths = result.deaths;
    NSMutableArray<NSString *> *failures = [NSMutableArray array];
    if (_expectedCaptures >= 0 && (int)captureTicks.count < _expectedCaptures) {
        [failures addObject: [NSString stringWithFormat: @"captured %lu of %d bases", (unsigned long)captureTicks.count, _expectedCaptures]];
    }
    if (_maxCaptureTick >= 0 && _expectedCaptures > 0 && (int)captureTicks.count >= _expectedCaptures) {
        int tick = captureTicks[_expectedCaptures - 1].intValue;
        if (tick > _maxCaptureTick) {
            [failures addObject: [NSString stringWithFormat: @"capture %d at tick %d, after %d", _expectedCaptures, tick, _maxCaptureTick]];
        }
    }
    if (_expectedPillCaptures >= 0 && result.pillCaptures < _expectedPillCaptures) {
        [failures addObject: [NSString stringWithFormat: @"captured %d of %d pillboxes", result.pillCaptures, _expectedPillCaptures]];
    }
    if (_expectedPlacedPills >= 0 && result.placedPills < _expectedPlacedPills) {
        [failures addObject: [NSString stringWithFormat: @"placed %d of %d pillboxes", result.placedPills, _expectedPlacedPills]];
    }
    if (_maxDeaths >= 0 && deaths > _maxDeaths) {
        [failures addObject: [NSString stringWithFormat: @"%d deaths, more than %d", deaths, _maxDeaths]];
    }
    return failures;
}

@end
