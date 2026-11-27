//
//  SimScenario.h
//  XBolo Sim
//
//  A test situation for a robot: a map, a time limit and the results to
//  expect.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// A test situation for a robot, from a JSON file.
///
/// The file gives either a text map (`map`, `origin`, `startDir`) or the path
/// of a `.bmap` file (`mapFile`, relative to the scenario file). It also gives
/// the number of ticks to run (`ticks`), the seeds to run (`seeds`) and the
/// results to expect (`expect`: `captures`, `maxCaptureTick`, `maxDeaths`).
/// Use `failuresForCaptureTicks:deaths:` after a run to find the expectations
/// that the run did not meet.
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

/// Returns the expectations that a run did not meet, as text. An empty array
/// means that the run passed.
/// - Parameters:
///   - captureTicks: the tick of each capture, in order.
///   - deaths: the number of deaths in the run.
- (NSArray<NSString *> *)failuresForCaptureTicks:(NSArray<NSNumber *> *)captureTicks deaths:(int)deaths;

@end

NS_ASSUME_NONNULL_END
