//
//  SimScenario.h
//  XBolo Sim
//
//  A test situation for a robot: a map, a time limit and the results to
//  expect.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// The results of a run that a scenario checks.
@interface SimRunResult : NSObject
/// The tick of each base capture, in order.
@property (copy) NSArray<NSNumber *> *captureTicks;
/// The number of pillbox captures.
@property int pillCaptures;
/// The number of friendly pillboxes on the map at the end, not carried.
@property int placedPills;
/// The number of deaths.
@property int deaths;
@end

/// A test situation for a robot, from a JSON file.
///
/// The file gives either a text map (`map`, `origin`, `startDir`) or the path
/// of a `.bmap` file (`mapFile`, relative to the scenario file). It also gives
/// the number of ticks to run (`ticks`), the seeds to run (`seeds`) and the
/// results to expect (`expect`: `captures`, `maxCaptureTick`, `pillCaptures`,
/// `placedPills`, `maxDeaths`). Use `failuresForResult:` after a run to find the
/// expectations that the run did not meet.
///
/// In a text map, each character is one tile:
///   `#` wall, `=` road, `.` grass, `T` forest, `~` river, `%` swamp,
///   `o` crater, `:` rubble, space or `-` sea, `b` boat, `m` mined grass,
///   `B` neutral base, `H` hostile base, `P` neutral pill, `s` start.
/// The game makes every start tile deep sea, so a start is always at sea.
@interface SimScenario : NSObject

/// Returns the scenario in the JSON file at `path`, or nil with an error.
+ (nullable instancetype)scenarioWithContentsOfFile:(NSString *)path error:(NSError **)error;

/// The name of the scenario: the file name without its extension.
@property (readonly) NSString *name;
/// What the scenario tests.
@property (readonly) NSString *summary;
/// The map in the .bmap format.
@property (readonly) NSData *mapData;
/// The number of ticks to run, or 0 when the scenario does not give one.
@property (readonly) int ticks;
/// The seeds to run. The default is 1.
@property (readonly) NSArray<NSNumber *> *seeds;
/// The number of opponent robots (`opponents`). The default is 0. The map
/// needs a start for each robot.
@property (readonly) int opponents;
/// The domination type of the game (`gameType`: `open`, `tournament` or
/// `strict`), as an engine number. The default is an open game.
@property (readonly) int gameType;

/// Returns the expectations that a run did not meet, as text. An empty array
/// means that the run passed.
- (NSArray<NSString *> *)failuresForResult:(SimRunResult *)result;

@end

/// Returns the engine number of the domination type `name` (`open`,
/// `tournament` or `strict`), or -1 when `name` is not one of them.
///
/// The domination type sets the stocks of a tank at each spawn: full stocks in
/// an open game, shells for the neutral bases in a tournament game, and only
/// armour in a strict game.
int SimGameTypeFromName(NSString *name);

/// Returns the name of the domination type with the engine number `gameType`.
NSString *SimGameTypeName(int gameType);

NS_ASSUME_NONNULL_END
