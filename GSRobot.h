//
//  GSRobot.h
//  XBolo
//
//  Created by Michael Ash on 9/7/09.
//

#import <Cocoa/Cocoa.h>


@protocol GSRobot;
@class GSRobotGameState;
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
    BOOL _halt;
}

/// The robots whose bundles loaded. The first use of this property or of `loadFailures`
/// searches the robot folders, and the result does not change after that.
@property (class, copy, readonly) NSArray<GSRobot*> *availableRobots;
/// The bundles from the same search that could not be loaded.
@property (class, copy, readonly) NSArray<GSRobotLoadFailure*> *loadFailures;
@property (class, copy, readonly) NSArray<NSURL*> *searchURLs;

@property (readonly) NSString *name;
- (NSString *)name;

- (BOOL)loadWithError:(NSError*__nullable*__nullable)error;

/// Stops the robot, releases the game keys and applies the brake. The code of the
/// bundle stays loaded, because it is dangerous to unload code.
///
/// Use this only on a loaded robot, and make sure that no thread calls `step`
/// during or after the call. The method waits for the robot thread, and that
/// thread locks the client. So do not call it while you have the client lock, or
/// a lock that a thread can wait for while it has the client lock.
- (void)unload;

/// call with client locked
- (void)step;
- (void)receivedMessage: (NSString *)message;

@end

NS_ASSUME_NONNULL_END
