//
//  GSRobotExternal.h
//  XBolo
//
//  Created by Michael Ash on 9/7/09.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(int, GSBuilderOperation) {
    BUILDERNILL = -1,
    BUILDERTREE,
    BUILDERROAD,
    BUILDERWALL,
    BUILDERPILL,
    BUILDERMINE,
} ;

typedef NS_ENUM(uint8_t, GSTileType) {
    kWallTile         = 0,
    kRiverTile        = 1,
    kSwampTile        = 2,
    kCraterTile       = 3,
    kRoadTile         = 4,
    kForestTile       = 5,
    kRubbleTile       = 6,
    kGrassTile        = 7,
    kDamagedWallTile  = 8,
    kBoatTile         = 9,
    
    kMinedSwampTile   = 10,
    kMinedCraterTile  = 11,
    kMinedRoadTile    = 12,
    kMinedForestTile  = 13,
    kMinedRubbleTile  = 14,
    kMinedGrassTile   = 15,
    
    kSeaTile,
    kMinedSeaTile,
    kFriendlyBaseTile,
    kHostileBaseTile,
    kNeutralBaseTile,
    kFriendlyPill00Tile,
    kFriendlyPill01Tile,
    kFriendlyPill02Tile,
    kFriendlyPill03Tile,
    kFriendlyPill04Tile,
    kFriendlyPill05Tile,
    kFriendlyPill06Tile,
    kFriendlyPill07Tile,
    kFriendlyPill08Tile,
    kFriendlyPill09Tile,
    kFriendlyPill10Tile,
    kFriendlyPill11Tile,
    kFriendlyPill12Tile,
    kFriendlyPill13Tile,
    kFriendlyPill14Tile,
    kFriendlyPill15Tile,
    kHostilePill00Tile,
    kHostilePill01Tile,
    kHostilePill02Tile,
    kHostilePill03Tile,
    kHostilePill04Tile,
    kHostilePill05Tile,
    kHostilePill06Tile,
    kHostilePill07Tile,
    kHostilePill08Tile,
    kHostilePill09Tile,
    kHostilePill10Tile,
    kHostilePill11Tile,
    kHostilePill12Tile,
    kHostilePill13Tile,
    kHostilePill14Tile,
    kHostilePill15Tile,
    kUnknownTile,
} ;

#if defined(USE_SIMD_H) && USE_SIMD_H
NS_ASSUME_NONNULL_END
#include <simd/simd.h>
NS_ASSUME_NONNULL_BEGIN
typedef simd_packed_float2 Vec2f;
#else
typedef struct Vec2f {
    float x;
    float y;
} Vec2f;
#endif

struct Tank
{
    BOOL friendly;
    Vec2f position;
    int direction;
};

#if INTERNAL_GSROBOT_INCLUDE
#define Shell ExternalShell
#endif
struct Shell
{
    float direction; //!< radians
    Vec2f position;
};

struct Builder
{
    BOOL isParachute;
    Vec2f position;
};

// The structs below are new in interface version 3. Their flags are C bool, so
// that Swift imports them as Bool and not as ObjCBool.

//! A pillbox as the player knows it. New in interface version 3.
struct GSRobotPill
{
    //! The tile of the pillbox, or -1 when the player's map does not show the
    //! pillbox there: the player has not seen it on its current tile, or a
    //! tank carries it.
    int x, y;
    //! The armour as the player last saw it, 0 (dead) to 15, or -1 when \c x
    //! and \c y are -1.
    int armour;
    //! The number of the owning player, or -1 when the pillbox is neutral.
    int owner;
    //! True when the pillbox belongs to this player or an ally.
    bool friendly;
    //! True when a tank carries the pillbox.
    bool carried;
};

//! A refuelling base as the player knows it. New in interface version 3.
struct GSRobotBase
{
    //! The tile of the base, or -1 when the player has not seen it.
    int x, y;
    //! The number of the owning player, or -1 when the base is neutral.
    int owner;
    //! True when the base belongs to this player or an ally.
    bool friendly;
};

//! A player slot in the game. New in interface version 3.
struct GSRobotPlayer
{
    //! True when a player is in this slot.
    bool connected;
    //! True when the player is this player or an ally of this player.
    bool allied;
};

//! The players who receive a chat message.
typedef NS_ENUM(int, GSRobotMessageRecipients) {
    GSRobotMessageEveryone,
    GSRobotMessageAllies,
    GSRobotMessageNearby,
};

//! A chat message that a player sent. New in interface version 3.
@interface GSRobotMessage: NSObject
//! The number of the player who sent the message, 0 to 15.
@property int sender;
//! The players who receive the message.
@property GSRobotMessageRecipients recipients;
//! The text of the message, without the name of the sender.
@property (copy) NSString *text;
@end

//! The state of the game that a robot gets on each tick.
//!
//! A robot gets the information that a player sees on the screen and in the
//! status panels, as exact numbers. It does not get information that a player
//! cannot see, such as hidden mines or the current state of tiles out of view.
//! The pointers are valid only during the call that receives the state.
@interface GSRobotGameState: NSObject
@property int worldwidth, worldheight;
@property GSTileType *visibletiles; //!< worldwidth * worldheight elements, row major

@property Vec2f tankposition;
@property Vec2f gunsightposition;
@property int tankdirection; //!< 0-15
@property int tankarmor;
@property int tankshells;
@property int tankmines;
@property int tanktrees;
@property int tankhasboat;
@property int tankpillcount;

//! 0 = dead, 1 = in tank, 2 = out of tank
@property int builderstate;
//! radians, only valid if \c builderstate is out of tank
@property float builderdirection;

@property int tankscount;
@property struct Tank *tanks;

@property int shellscount;
@property struct Shell *shells;

@property int builderscount;
@property struct Builder *builders;

//! The lines that the player can read since the previous state, or nil when there
//! are none: the chat lines of other players, and the announcements of the game,
//! such as "<name> just lost their builder".
@property (copy, nullable) NSArray<NSString*> *messages;
@property (strong) NSMutableData *gamestateData;

// The properties below are new in interface version 3.

//! The number of the current game tick. It increases by one on each tick, 50
//! times a second, while the game runs. A robot can use it to find skipped
//! ticks and to calculate rates of change.
@property int tick;

//! The exact angle of the tank and its gun, in radians from 0 to 2π. The angle
//! increases counterclockwise from east (+x), and north is −y. Shells fire
//! along this angle.
@property float tankangle;
//! The direction that the tank moves in, 0 to 15. Each step is π/8
//! counterclockwise from east, so 4 is north. The tank moves along the step
//! that is nearest to \c tankangle. Use this in place of \c tankdirection,
//! which is one step lower for most angles.
@property int tankheading;
//! The speed of the tank along \c tankheading, in tiles per second.
@property float tankspeed;
//! The turn rate of the tank, in radians per second. A positive rate turns
//! the tank counterclockwise, to the left. The rate is zero when the robot
//! does not turn.
@property float tankturnspeed;
//! The distance from the tank to the point where its shells land, in tiles,
//! from 1 to 7.
@property float gunrange;
//! True when a wall, another solid tile or the shore stopped the tank on the
//! last tick. It is false when the tank stands still next to a wall without
//! driving into it.
@property BOOL tankobstructed;
//! True when forest hides the tank from pillboxes that are more than 2 tiles
//! away.
@property BOOL tankhidden;
//! True when the gun has reloaded and the tank has shells, so the tank fires
//! on the next tick that it holds \c fire.
@property BOOL gunready;
//! True when the tank is alive. False while the tank explodes and waits to
//! respawn.
@property BOOL tankalive;
//! The number of enemy tanks that this player's shells have destroyed in
//! this game. Allies do not count, and neither do tanks that drowned or that
//! a mine or a pillbox destroyed.
@property int kills;
//! The number of times that this player's tank was destroyed in this game.
//! A robot can compare it with the previous value to find a respawn.
@property int deaths;

//! The position of the builder, in tiles. Valid when \c builderstate is not
//! 1 (in the tank).
@property Vec2f builderposition;
//! The tile that the builder goes to. Valid when \c builderstate is 2 (out of
//! the tank).
@property int buildertargetx, buildertargety;

//! worldwidth * worldheight elements, row major. An element is 1 where the
//! player sees the tile now, and 0 where \c visibletiles shows the last state
//! that the player saw.
@property uint8_t *visiblenow;

//! The chat messages that players sent since the previous state that the
//! robot got, oldest first. The robot gets each message once, also when it
//! skips ticks.
@property (copy) NSArray<GSRobotMessage*> *chatmessages;

//! The number of this player, 0 to 15.
@property int playernumber;
//! The number of pillboxes on the map. The array has one element for each,
//! in the order of the pillbox numbers. The player sees the owner of each
//! pillbox in the status panel, and its tile and armour on the map.
@property int pillscount;
@property struct GSRobotPill *pills;
//! The number of bases on the map. The array has one element for each, in
//! the order of the base numbers.
@property int basescount;
@property struct GSRobotBase *bases;
//! The number of player slots (16). The array has one element for each, in
//! the order of the player numbers.
@property int playerscount;
@property struct GSRobotPlayer *players;
//! The names of the players, in the order of the player numbers. A name is
//! empty for a slot without a player.
@property (copy) NSArray<NSString*> *playernames;

//! The number of the nearest friendly base within 8 tiles, whose stocks the
//! status panel shows, or -1 when there is none.
@property int nearestbase;
//! The stocks of \c nearestbase, 0 to 90. Valid when \c nearestbase is not -1.
@property int nearestbaseshells, nearestbasemines, nearestbasearmour;

//! tankscount elements: the player number of each tank in \c tanks.
@property int *tankplayers;
//! tankscount elements: the speed of each tank in \c tanks, in tiles per
//! second.
@property float *tankspeeds;
//! builderscount elements: the player number of each builder in \c builders.
@property int *builderplayers;

//! True when the game hides mines that a player has not seen.
@property BOOL hiddenmines;

//! A bit for each player who has asked to ally with this player and is not
//! an ally yet: bit N for player N. To accept, put the player's name in
//! \c playersToAllyWith. New in interface version 4.
@property int alliancerequests;

@end

#if INTERNAL_GSROBOT_INCLUDE
#undef Shell
#endif

//! A chat message for a robot to send. New in interface version 3.
@interface GSRobotOutgoingMessage: NSObject
- (instancetype)initWithText: (NSString *)text recipients: (GSRobotMessageRecipients)recipients;
- (instancetype)init NS_UNAVAILABLE;
//! The players who receive the message.
@property (readonly) GSRobotMessageRecipients recipients;
//! The text of the message. The game cuts a text that is 256 bytes or more in
//! UTF-8.
@property (readonly, copy) NSString *text;
@end

@interface GSRobotCommandState: NSObject
- (instancetype)init;

@property BOOL accelerate;
@property BOOL decelerate;
@property BOOL left;
@property BOOL right;
@property BOOL gunup;
@property BOOL gundown;
@property BOOL mine;
@property BOOL fire;

//! The builder's task, BUILDERNILL by default. The game takes the command
//! when the builder is in the tank, and ignores it while the builder works.
@property GSBuilderOperation buildercommand;
//! The tile for the builder's task.
@property int builderx, buildery;

//! NSStrings containing player names
@property (copy) NSArray<NSString*> *playersToAllyWith;

// The properties below are new in interface version 3.

//! The names of the players to leave the alliance with, as in
//! \c playernames. A robot cannot leave the alliance with itself.
@property (copy) NSArray<NSString*> *playersToLeaveAllianceWith;
//! The chat messages to send, in order. Other players see each message as a
//! message from this player, so send messages only when a player would.
@property (copy) NSArray<GSRobotOutgoingMessage*> *messagestosend;

@end

#define GS_ROBOT_CURRENT_INTERFACE_VERSION 4

NS_SWIFT_NAME(GSRobotProtocol)
@protocol GSRobot <NSObject>

@property (class, readonly) int minimumRobotInterfaceVersionRequired;
- (instancetype)init; // designated initializer
- (GSRobotCommandState *)stepXBoloRobotWithGameState: (GSRobotGameState *)gameState;

@optional
//! Returns information about the robot's decisions after the last step, for
//! tools such as a simulator: for example its state, its target and its
//! planned path. The keys and values are up to the robot; use property-list
//! types. New in interface version 3.
- (nullable NSDictionary<NSString*, id> *)debugInfo;

@end

NS_ASSUME_NONNULL_END
