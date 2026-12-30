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
/// `placedPills`, `maxDeaths`). A text map can give the direction of each start
/// in `startDirs`, in the order of the starts on the map. Use `failuresForResult:` after a run to find the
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
/// True when each player spawns at the start with its own number, in the order
/// of the starts on the map (top row first, then left to right), instead of
/// at a random start (`fixedStarts`). The first player is the robot, and
/// opponent N is player N. The default is false.
@property (readonly) BOOL fixedStarts;
/// The tiles where the players spawn, as (x, y) in map tiles, in the order of the
/// starts, or an empty array (`spawns`, in a text map, as columns and rows of
/// the text). A player with a spawn tile starts there on foot, not in a boat on
/// its start. Use this with `fixedStarts`. The map still needs a start for
/// each player, which a spawn tile replaces.
@property (readonly) NSArray<NSArray<NSNumber *> *> *spawns;
/// The armour, the shells and the speed in tiles per second of each tank at
/// the start, as [armour, shells, speed] in the order of the starts
/// (`stocks`), or an empty array for the stocks of the game. Use this with
/// `fixedStarts`.
@property (readonly) NSArray<NSArray<NSNumber *> *> *stocks;
/// A pattern that the simulator drives each opponent's tank with instead of a
/// robot, as "pattern:speed" (`opponentScript`: still, straight, circle or
/// zigzag, and the speed in tiles per second), or nil for robots. Such a
/// tank never fires, so it is a target for a shooting range.
@property (readonly, nullable) NSString *opponentScript;
/// The seconds between two errands of the robot's builder (`robotErrands`),
/// or 0 for none. On an errand, the simulator sends the builder for a tree
/// in forest 2 to 5 tiles from the tank, when the builder is in the tank.
/// Use this to test the robot while its own builder is out.
@property (readonly) int robotErrands;
/// The second at which the simulator kills the robot's builder while it is
/// out of the tank (`jailRobotBuilder`), or 0 for never. Once the robot's tank
/// is 3 tiles from the tile where the new builder lands, the simulator builds
/// walls on every tile next to that tile, as an enemy builder would. Use this
/// with `robotErrands`, so that the builder is out.
@property (readonly) int jailRobotBuilder;
/// True when the walls of `jailRobotBuilder` are one wall on the landing tile
/// itself (`jailOnLanding`), from which a builder cannot walk away, instead
/// of walls on the tiles next to it. The default is false.
@property (readonly) BOOL jailOnLanding;
/// True when the run ends at the tick on which a tank dies (`endOnDeath`), as
/// in a fight to the death. The default is false.
@property (readonly) BOOL endOnDeath;
/// True when the run ends at the tick on which a pillbox that is not in a
/// tank has 0 armour (`endOnPillDeath`), as at the end of a take. The default
/// is false.
@property (readonly) BOOL endOnPillDeath;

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
