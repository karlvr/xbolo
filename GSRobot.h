//
//  GSRobot.h
//  XBolo
//
//  Created by Michael Ash on 9/7/09.
//

#import <Cocoa/Cocoa.h>


@protocol GSRobot;
@class GSRobotGameState;
@class GSRobotCommandState;
@class GSRobotMessage;

NS_ASSUME_NONNULL_BEGIN

/// A robot bundle that was found in a robot folder but could not be loaded. Use it to
/// show a person which robot is not available, and why.
@interface GSRobotLoadFailure : NSObject

/// The name of the robot, from the file name of its bundle.
@property (readonly, copy) NSString *name;
/// The location of the bundle.
@property (readonly, copy) NSURL *bundleURL;
/// The error from the attempt to load the bundle.
@property (readonly) NSError *error;
/// A short localized phrase that gives the cause. It fits in a label such as a menu item.
@property (readonly, copy) NSString *reason;
/// A localized explanation of the cause, followed by the location of the bundle.
@property (readonly, copy) NSString *explanation;

- (instancetype)init NS_UNAVAILABLE;

@end

/// A computer player that comes from a `.xbolorobot` bundle. Get the robots from
/// `availableRobots`, load one, then step it while it controls the tank.
@interface GSRobot : NSObject
{
    NSBundle *_bundle;
    id <GSRobot> _robot;

    NSConditionLock *_condLock;
    GSRobotGameState *_gamestate;
    NSMutableArray<NSString*> *_messages;
    // The chat messages that the robot thread has not taken yet.
    NSMutableArray<GSRobotMessage*> *_chatMessages;
    // How far the robot has read the client's chat history.
    struct {
        BOOL started;   // True when the robot has read the history count once.
        uint32_t read;  // The number of history messages that the robot has read.
    } _chatCursor;
    // True when a watcher thread runs the robot; false for synchronous steps.
    BOOL _threaded;
    BOOL _halt;
    // The robot's debug information after its last step on the watcher
    // thread, when recordsDebugInfo is true.
    NSDictionary<NSString*, id> *_lastDebugInfo;
}

/// The robots whose bundles loaded. The first use of this property or of `loadFailures`
/// searches the robot folders, and the result does not change after that.
@property (class, copy, readonly) NSArray<GSRobot*> *availableRobots;
/// The bundles from the same search that could not be loaded.
@property (class, copy, readonly) NSArray<GSRobotLoadFailure*> *loadFailures;
@property (class, copy, readonly) NSArray<NSURL*> *searchURLs;

/// Returns the robot in the bundle at `url`, or nil when the bundle does not load.
+ (nullable instancetype)robotWithURL:(NSURL *)url;

@property (readonly) NSString *name;
- (NSString *)name;

/// The URL of the robot's bundle.
@property (readonly) NSURL *bundleURL;

/// True when the watcher thread keeps the robot's debug information after
/// each step, for `lastDebugInfo`. Set it before `loadWithError:`.
@property BOOL recordsDebugInfo;

/// Creates the robot and starts a watcher thread that runs it. Use `step`
/// on each tick.
- (BOOL)loadWithError:(NSError*__nullable*__nullable)error;

/// Creates the robot without a watcher thread. Use `stepSynchronously` and
/// `applyCommand:` on each tick, so the robot runs on the caller's thread.
- (BOOL)loadSynchronousWithError:(NSError*__nullable*__nullable)error;

/// Stops the robot, releases the game keys and applies the brake. The code of the
/// bundle stays loaded, because it is dangerous to unload code.
///
/// Use this only on a loaded robot, and make sure that no thread steps it during
/// or after the call. The method locks the client, so do not call it while you
/// have the client lock. For a robot from `loadWithError:`, it also waits for the
/// robot thread, and that thread locks the client. So do not call it while you
/// have a lock that a thread can wait for while it has the client lock.
- (void)unload;

/// call with client locked
- (void)step;

/// Builds the game state and runs the robot on the current thread. Call this
/// with the client locked, after `loadSynchronousWithError:`. Returns the
/// robot's command, which takes effect only when you give it to
/// `applyCommand:`.
- (GSRobotCommandState *)stepSynchronously;

/// Presses the keys of `command` and sends its builder and alliance
/// requests. Call this with the client unlocked.
- (void)applyCommand:(GSRobotCommandState *)command;

/// Returns the robot's debug information after its last step, or nil when
/// the robot does not give any.
- (nullable NSDictionary<NSString*, id> *)debugInfo;

/// Returns the robot's debug information after its last step on the watcher
/// thread, or nil when `recordsDebugInfo` is false. Use this from any thread
/// while the watcher thread runs the robot.
- (nullable NSDictionary<NSString*, id> *)lastDebugInfo;

/// Adds a line to the `messages` of the robot's next game state: a chat line of
/// another player, or an announcement of the game. Use this from any thread.
- (void)receivedMessage: (NSString *)message;

@end

NS_ASSUME_NONNULL_END
