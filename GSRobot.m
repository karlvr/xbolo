//
//  GSRobot.m
//  XBolo
//
//  Created by Michael Ash on 9/7/09.
//

#import "GSRobot.h"

#import "bolo.h"
#import "client.h"

#define INTERNAL_GSROBOT_INCLUDE 1 // what a horrible hack
#import <BoloKit/GSRobotExternal.h>
#undef INTERNAL_GSROBOT_INCLUDE

#import <simd/simd.h>

#define ENABLE_LOGGING 0

#if ENABLE_LOGGING
#define LOG(...) NSLog(__VA_ARGS__)
#else
#define LOG(...) (void)0
#endif

/// The name of the robot in the bundle at a path.
static NSString *RobotNameForBundlePath(NSString *path)
{
    return path.lastPathComponent.stringByDeletingPathExtension;
}

@interface GSRobotLoadFailure ()

- (instancetype)initWithBundleURL:(NSURL *)bundleURL error:(NSError *)error NS_DESIGNATED_INITIALIZER;

@end

@implementation GSRobotLoadFailure

- (instancetype)initWithBundleURL:(NSURL *)bundleURL error:(NSError *)error
{
    if((self = [super init])) {
        _bundleURL = [bundleURL copy];
        _error = error;
    }
    return self;
}

- (NSString *)name
{
    return RobotNameForBundlePath(_bundleURL.path);
}

/// Returns true when macOS blocked the code because of its code signature.
- (BOOL)isCodeSignatureFailure
{
    // This failure does not have its own error code: it has the code of a link
    // error. Only the text from dyld identifies it. If that text changes, the
    // failure gets the reason of its error code instead.
    NSString *detail = _error.userInfo[NSDebugDescriptionErrorKey];
    return [detail containsString:@"code signature"];
}

- (NSString *)reason
{
    if(self.isCodeSignatureFailure) {
        return NSLocalizedString(@"code signature not accepted", @"Why a robot did not load");
    }
    if([_error.domain isEqualToString:NSCocoaErrorDomain]) {
        switch(_error.code) {
            case NSExecutableArchitectureMismatchError:
                return NSLocalizedString(@"not made for this Mac’s processor", @"Why a robot did not load");
            case NSExecutableLinkError:
                return NSLocalizedString(@"a part that it needs is missing", @"Why a robot did not load");
            case NSExecutableNotLoadableError:
            case NSExecutableLoadError:
                return NSLocalizedString(@"damaged or incomplete", @"Why a robot did not load");
            case NSFileNoSuchFileError:
                return NSLocalizedString(@"program file is missing", @"Why a robot did not load");
            case NSFileReadCorruptFileError:
                return NSLocalizedString(@"not a robot bundle", @"Why a robot did not load");
        }
    }
    return NSLocalizedString(@"could not be loaded", @"Why a robot did not load");
}

- (NSString *)explanation
{
    NSString *cause = self.isCodeSignatureFailure
        ? NSLocalizedString(@"macOS blocked the code of this robot because of its code signature.", @"Why a robot did not load")
        : _error.localizedDescription;
    return [NSString stringWithFormat:@"%@\n\n%@", cause, _bundleURL.path.stringByAbbreviatingWithTildeInPath];
}

@end

/// The outcome of one search of the robot folders: the robots that loaded, and the
/// bundles that did not.
@interface GSRobotSearch : NSObject

@property (readonly) NSMutableArray<GSRobot*> *robots;
@property (readonly) NSMutableArray<GSRobotLoadFailure*> *failures;

@end

@implementation GSRobotSearch

- (instancetype)init
{
    if((self = [super init])) {
        _robots = [NSMutableArray array];
        _failures = [NSMutableArray array];
    }
    return self;
}

@end

@interface GSRobot ()

- (instancetype)initWithBundle: (NSBundle *)bundle;

@end

// Returns a player number for a robot: the owner, or -1 for neutral.
static int GSRobotOwner(int owner)
{
    return owner == NEUTRAL ? -1 : owner;
}

// Returns YES when `owner` is the local player or an ally of the local player.
// Call this with the client locked.
static BOOL GSRobotIsAllied(int owner)
{
    if(owner == NEUTRAL) return NO;
    return (owner == client.player || testalliance(owner, client.player)) ? YES : NO;
}

@implementation GSRobot

#define NO_NEW_DATA 0
#define NEW_DATA 1
#define THREAD_EXITED 2

+ (NSArray<NSURL*>*) searchURLs
{
    static NSArray<NSURL*> *savedURLs = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        @autoreleasepool {
            NSFileManager *fm = [NSFileManager defaultManager];
            NSMutableArray<NSURL*> *tmpURLs = [[NSMutableArray alloc] initWithCapacity:5];
            NSURL *tmpURL = [NSBundle mainBundle].builtInPlugInsURL;
            if (tmpURL && [tmpURL checkResourceIsReachableAndReturnError:NULL]) {
                [tmpURLs addObject:tmpURL];
            }
            tmpURL = [[NSBundle mainBundle].bundleURL URLByDeletingLastPathComponent];
            tmpURL = [tmpURL URLByAppendingPathComponent:@"Robots" isDirectory:YES];
            if (tmpURL && [tmpURL checkResourceIsReachableAndReturnError:NULL]) {
                [tmpURLs addObject:tmpURL];
            }
            NSArray *libURLs = [fm URLsForDirectory:NSApplicationSupportDirectory inDomains:NSAllDomainsMask & ~NSSystemDomainMask];
            for (NSURL *url in libURLs) {
                tmpURL = [url URLByAppendingPathComponent:@"XBolo"];
                tmpURL = [tmpURL URLByAppendingPathComponent:@"Robots" isDirectory:YES];
                if (tmpURL && [tmpURL checkResourceIsReachableAndReturnError:NULL]) {
                    [tmpURLs addObject:tmpURL];
                }
            }
            
            savedURLs = [tmpURLs copy];
        }
    });
    return savedURLs;
}

+ (NSArray *)availableRobots
{
    return [[self search].robots copy];
}

+ (NSArray *)loadFailures
{
    return [[self search].failures copy];
}

/// The outcome of the search of the robot folders. The first call does the search.
+ (GSRobotSearch *)search
{
    static GSRobotSearch *search = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        search = [[GSRobotSearch alloc] init];

        NSString *overrideRobotsDir = [[NSUserDefaults standardUserDefaults] stringForKey: @"GSRobotsDir"];
        if (overrideRobotsDir) {
            [self _loadRobotsFromPath:overrideRobotsDir into:search];
        } else {
            NSArray<NSURL *> *searchURLs = [GSRobot searchURLs];
            for (NSURL *url in searchURLs) {
                [self _loadRobotsFromPath:[url path] into:search];
            }
        }
    });
    return search;
}

+ (void)_loadRobotsFromPath:(NSString *)botsPath into:(GSRobotSearch *)search {
    NSEnumerator<NSURL*> *enumerator = [[[NSFileManager defaultManager] contentsOfDirectoryAtURL:[NSURL fileURLWithPath:botsPath] includingPropertiesForKeys:nil options:(NSDirectoryEnumerationSkipsSubdirectoryDescendants | NSDirectoryEnumerationSkipsHiddenFiles) error:NULL] objectEnumerator];
    LOG(@"availableRobots: myPath:%@ enclosingPath:%@ botsPath:%@ enumerator:%@", myPath, enclosingPath, botsPath, enumerator);

    for (NSURL *fullURL in enumerator)
    {
        LOG(@"availableRobots: checking file %@", fullURL);
        if([fullURL.pathExtension compare: @"xbolorobot"] == NSOrderedSame)
        {
            NSBundle *bundle = [NSBundle bundleWithURL:fullURL];
            LOG(@"availableRobots: bundle:%@", bundle);
            NSError *error = nil;
            if(!bundle)
            {
                error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError userInfo:@{NSURLErrorKey: fullURL}];
            }
            else if([bundle loadAndReturnError:&error])
            {
                [search.robots addObject: [[self alloc] initWithBundle: bundle]];
                LOG(@"availableRobots: load succeeded");
                continue;
            }
            NSLog(@"Could not load the robot at %@: %@", fullURL.path, error);
            [search.failures addObject: [[GSRobotLoadFailure alloc] initWithBundleURL:fullURL error:error]];
        }
    }
}

+ (nullable instancetype)robotWithURL:(NSURL *)url
{
    NSBundle *bundle = [NSBundle bundleWithURL: url];
    if(!bundle || ![bundle load])
        return nil;
    return [[self alloc] initWithBundle: bundle];
}

- (instancetype)initWithBundle: (NSBundle *)bundle
{
    if((self = [self init])) {
        _bundle = bundle;
        _condLock = [[NSConditionLock alloc] initWithCondition: NO_NEW_DATA];
        _messages = [[NSMutableArray alloc] init];
        _chatMessages = [[NSMutableArray alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [self unload];
}

- (NSString *)name
{
    return RobotNameForBundlePath(_bundle.bundlePath);
}

- (NSURL *)bundleURL
{
    return _bundle.bundleURL;
}

// Creates the robot instance after a version check. Returns NO with an error
// when the robot needs a newer interface.
- (BOOL)_createRobotWithError:(NSError**)error
{
    Class class = _bundle.principalClass;
    if([class minimumRobotInterfaceVersionRequired] > GS_ROBOT_CURRENT_INTERFACE_VERSION)
    {
        NSDictionary *userInfo = @{NSLocalizedDescriptionKey: @"The robot could not be loaded because it requires a newer version of XBolo.",
                                  NSLocalizedRecoverySuggestionErrorKey: @"Check to see if a newer version of XBolo is available, and try again."};
        if (error) {
            *error = [NSError errorWithDomain: NSPOSIXErrorDomain code: EINVAL userInfo: userInfo];
        }
        return NO;
    }
    
    _robot = [[class alloc] init];
    _halt = NO;
    // The robot gets only the messages that arrive after it loads.
    _chatCursor.started = NO;
    [_chatMessages removeAllObjects];
    return YES;
}

- (BOOL)loadWithError:(NSError**)error
{
    if(![self _createRobotWithError: error])
        return NO;
    // Reset condition lock state so step() doesn't bail on THREAD_EXITED from a previous unload
    [_condLock lock];
    [_condLock unlockWithCondition: NO_NEW_DATA];
    _threaded = YES;
    [NSThread detachNewThreadSelector: @selector(_watcherThread) toTarget: self withObject: nil];
    return YES;
}

- (BOOL)loadSynchronousWithError:(NSError**)error
{
    if(![self _createRobotWithError: error])
        return NO;
    _threaded = NO;
    return YES;
}

- (void)unload
{
    if(_threaded)
    {
        [_condLock lock];
        _halt = YES;
        [_condLock unlockWithCondition: NEW_DATA];
        [_condLock lockWhenCondition: THREAD_EXITED];
        [_condLock unlock];
        _threaded = NO;
    }

    // Release all keys except brake, and press brake so the tank decelerates
    // instead of coasting on its remaining momentum.
    keyevent(ACCELMASK | TURNLMASK | TURNRMASK | LMINEMASK | SHOOTMASK | INCREMASK | DECREMASK, 0);
    keyevent(BRAKEMASK, 1);

    _robot = nil;
}

// Returns the game state of the local player. Call this with the client locked.
- (GSRobotGameState *)_makeGameState
{
    GSRobotGameState *gameState = [GSRobotGameState new];
    gameState.worldwidth = WIDTH;
    gameState.worldheight = WIDTH;
    
    gameState.tankposition = client.players[client.player].tank;
    float gunAngle = client.players[client.player].dir;
    float gunDeltaX = cos(gunAngle) * client.range;
    float gunDeltaY = -sin(gunAngle) * client.range;
    gameState.gunsightposition = __make2f(gameState.tankposition.x + gunDeltaX, gameState.tankposition.y + gunDeltaY);
    
    gameState.tankdirection = gunAngle * 8 / M_PI - 0.5;
    if(gameState.tankdirection < 0) gameState.tankdirection += 16;
    gameState.tick = client.players[client.player].seq;
    gameState.tankangle = gunAngle;
    gameState.tankheading = headingfordir(gunAngle);
    gameState.tankspeed = client.players[client.player].speed;
    gameState.tankturnspeed = client.players[client.player].turnspeed;
    gameState.gunrange = client.range;
    gameState.tankobstructed = client.obstructed ? YES : NO;
    gameState.tankhidden = foresthidden(gameState.tankposition) ? YES : NO;
    gameState.gunready = (gunreloaded() && client.shells > 0) ? YES : NO;
    gameState.tankalive = client.players[client.player].dead ? NO : YES;
    gameState.kills = client.kills;
    gameState.deaths = client.deaths;
    gameState.tankarmor = client.armour;
    gameState.tankshells = client.shells;
    gameState.tankmines = client.mines;
    gameState.tanktrees = client.trees;
    gameState.tankhasboat = client.players[client.player].boat ? 1 : 0;
    
    gameState.tankpillcount = 0;
    int i;
    for(i = 0; i < client.npills; i++)
        if(client.pills[i].owner == client.player && client.pills[i].armour == ONBOARD)
            gameState.tankpillcount++;
    
    switch(client.players[client.player].builderstatus)
    {
        case kBuilderReady:
            gameState.builderstate = 1;
            break;
        case kBuilderParachute:
            gameState.builderstate = 0;
            break;
        default:
        {
            gameState.builderstate = 2;
            Vec2f builderDelta = sub2f(gameState.tankposition, client.players[client.player].builder);
            gameState.builderdirection = _atan2f(builderDelta);
            break;
        }
    }
    gameState.builderposition = client.players[client.player].builder;
    gameState.buildertargetx = client.players[client.player].buildertarget.x;
    gameState.buildertargety = client.players[client.player].buildertarget.y;
    
    struct Tank tanks[MAX_PLAYERS];
    int tankPlayers[MAX_PLAYERS];
    float tankSpeeds[MAX_PLAYERS];
    int readi, writei;
    for(readi = 0, writei = 0; readi < MAX_PLAYERS; readi++)
    {
        if(readi != client.player) // don't include self
        {
            if(client.players[readi].connected && !client.players[readi].dead)
            {
                if(calcvis(client.players[readi].tank) > 0.1)
                {
                    tanks[writei].friendly = (client.players[readi].alliance & (1 << client.player)
                                              ? YES : NO);
                    tanks[writei].position = client.players[readi].tank;
                    tanks[writei].direction = client.players[readi].dir * 8 / M_PI - 0.5;
                    tankPlayers[writei] = readi;
                    tankSpeeds[writei] = client.players[readi].speed;
                    writei++;
                }
            }
        }
    }
    gameState.tankscount = writei;
    
    // FIXME: should make this be variable
    const int maxShellPositions = 256;
    struct ExternalShell shells[maxShellPositions];
    for(readi = 0, writei = 0; readi < MAX_PLAYERS; readi++)
    {
        if(client.players[readi].connected)
        {
            struct ListNode *node;
            for(node = nextlist(&client.players[readi].shells); node != NULL; node = nextlist(node))
            {
                struct Shell *shell = ptrlist(node);
                if(fogvis(shell->point) > 0.1)
                    if(writei < maxShellPositions)
                    {
                        shells[writei].direction = shell->dir;
                        shells[writei].position = shell->point;
                        writei++;
                    }
            }
        }
    }
    gameState.shellscount = writei;
    
    struct Builder builders[MAX_PLAYERS];
    int builderPlayers[MAX_PLAYERS];
    for(readi = 0, writei = 0; readi < MAX_PLAYERS; readi++)
    {
        if(client.players[readi].connected)
        {
            int status = client.players[readi].builderstatus;
            if(status != kBuilderReady)
                if(fogvis(client.players[readi].builder) > 0.1)
                {
                    builders[writei].isParachute = status == kBuilderParachute;
                    builders[writei].position = client.players[readi].builder;
                    builderPlayers[writei] = readi;
                    writei++;
                }
        }
    }
    
    gameState.builderscount = writei;
    
    // Pillboxes and bases: the owner as in the status panel, and the tile and
    // armour as the player saw them on the map.
    struct GSRobotPill pills[MAX_PILLS];
    for(int i = 0; i < client.npills; i++)
    {
        int x = client.pills[i].x, y = client.pills[i].y;
        BOOL carried = client.pills[i].armour == ONBOARD;
        GSTile tile = carried ? kUnknownTile : client.seentiles[y][x];
        int armour = -1;
        if(tile >= kFriendlyPill00Tile && tile <= kFriendlyPill15Tile) armour = tile - kFriendlyPill00Tile;
        else if(tile >= kHostilePill00Tile && tile <= kHostilePill15Tile) armour = tile - kHostilePill00Tile;
        // The map shows a pillbox only where the player saw one.
        BOOL seen = armour != -1;
        pills[i] = (struct GSRobotPill){ seen ? x : -1, seen ? y : -1, armour, GSRobotOwner(client.pills[i].owner),
                                         GSRobotIsAllied(client.pills[i].owner), carried };
    }
    gameState.pillscount = client.npills;
    
    struct GSRobotBase bases[MAX_BASES];
    int nearestBase = -1;
    float nearestBaseDistance = 8.0;
    for(int i = 0; i < client.nbases; i++)
    {
        int x = client.bases[i].x, y = client.bases[i].y;
        BOOL seen = client.seentiles[y][x] != kUnknownTile;
        BOOL allied = GSRobotIsAllied(client.bases[i].owner);
        bases[i] = (struct GSRobotBase){ seen ? x : -1, seen ? y : -1, GSRobotOwner(client.bases[i].owner), allied };
        float distance = mag2f(sub2f(gameState.tankposition, make2f(x + 0.5, y + 0.5)));
        if(allied && distance < nearestBaseDistance)
        {
            nearestBase = i;
            nearestBaseDistance = distance;
        }
    }
    gameState.basescount = client.nbases;
    gameState.nearestbase = nearestBase;
    if(nearestBase != -1)
    {
        gameState.nearestbaseshells = client.bases[nearestBase].shells;
        gameState.nearestbasemines = client.bases[nearestBase].mines;
        gameState.nearestbasearmour = client.bases[nearestBase].armour;
    }
    
    struct GSRobotPlayer players[MAX_PLAYERS];
    NSMutableArray<NSString*> *names = [NSMutableArray arrayWithCapacity: MAX_PLAYERS];
    for(int i = 0; i < MAX_PLAYERS; i++)
    {
        BOOL connected = client.players[i].connected ? YES : NO;
        players[i] = (struct GSRobotPlayer){ connected, connected && GSRobotIsAllied(i) };
        NSString *name = connected ? [[NSString alloc] initWithBytes: client.players[i].name
                                                               length: strnlen(client.players[i].name, MAXNAME)
                                                             encoding: NSUTF8StringEncoding] : nil;
        [names addObject: name ?: @""];
    }
    gameState.playerscount = MAX_PLAYERS;
    gameState.playernames = names;
    gameState.playernumber = client.player;
    gameState.hiddenmines = client.hiddenmines ? YES : NO;
    int requests = 0;
    for(int i = 0; i < MAX_PLAYERS; i++)
    {
        if(i != client.player && client.players[i].connected
           && requestedalliance(i, client.player) && !testalliance(i, client.player))
            requests |= 1 << i;
    }
    gameState.alliancerequests = requests;
    
    int totalLength = (WIDTH * WIDTH * sizeof(*gameState.visibletiles) +
                       WIDTH * WIDTH * sizeof(*gameState.visiblenow) +
                       gameState.tankscount * sizeof(*gameState.tanks) +
                       gameState.shellscount * sizeof(*gameState.shells) +
                       gameState.builderscount * sizeof(*gameState.builders) +
                       gameState.tankscount * (sizeof(*gameState.tankplayers) + sizeof(*gameState.tankspeeds)) +
                       gameState.builderscount * sizeof(*gameState.builderplayers) +
                       gameState.pillscount * sizeof(*gameState.pills) +
                       gameState.basescount * sizeof(*gameState.bases) +
                       gameState.playerscount * sizeof(*gameState.players));
    
    NSMutableData *data = [NSMutableData dataWithLength: totalLength];
    void *ptr = data.mutableBytes;
    
    memcpy(ptr, client.seentiles, WIDTH * WIDTH * sizeof(*gameState.visibletiles));
    gameState.visibletiles = ptr;
    ptr += WIDTH * WIDTH * sizeof(*gameState.visibletiles);
    
    uint8_t *visiblenow = ptr;
    for(int y = 0; y < WIDTH; y++)
        for(int x = 0; x < WIDTH; x++)
            visiblenow[y * WIDTH + x] = client.fog[y][x] > 0 ? 1 : 0;
    gameState.visiblenow = visiblenow;
    ptr += WIDTH * WIDTH * sizeof(*gameState.visiblenow);
    
    int size;
    
    size = gameState.tankscount * sizeof(*gameState.tanks);
    memcpy(ptr, tanks, size);
    gameState.tanks = ptr;
    ptr += size;
    
    size = gameState.shellscount * sizeof(*gameState.shells);
    memcpy(ptr, shells, size);
    gameState.shells = ptr;
    ptr += size;
    
    size = gameState.builderscount * sizeof(*gameState.builders);
    memcpy(ptr, builders, size);
    gameState.builders = ptr;
    ptr += size;
    
    size = gameState.tankscount * sizeof(*gameState.tankplayers);
    memcpy(ptr, tankPlayers, size);
    gameState.tankplayers = ptr;
    ptr += size;
    
    size = gameState.tankscount * sizeof(*gameState.tankspeeds);
    memcpy(ptr, tankSpeeds, size);
    gameState.tankspeeds = ptr;
    ptr += size;
    
    size = gameState.builderscount * sizeof(*gameState.builderplayers);
    memcpy(ptr, builderPlayers, size);
    gameState.builderplayers = ptr;
    ptr += size;
    
    size = gameState.pillscount * sizeof(*gameState.pills);
    memcpy(ptr, pills, size);
    gameState.pills = ptr;
    ptr += size;
    
    size = gameState.basescount * sizeof(*gameState.bases);
    memcpy(ptr, bases, size);
    gameState.bases = ptr;
    ptr += size;
    
    size = gameState.playerscount * sizeof(*gameState.players);
    memcpy(ptr, players, size);
    gameState.players = ptr;
    ptr += size;
    gameState.gamestateData = data;
    
    return gameState;
}

- (void)step
{
    NSParameterAssert(_robot);
    
    GSRobotGameState *gameState = [self _makeGameState];
    NSArray<GSRobotMessage*> *newChatMessages = [self _readChatHistory];

    [_condLock lock];
    if(_condLock.condition == THREAD_EXITED)
    {
        [_condLock unlock];
    }
    else
    {
        _gamestate = gameState;
        [_chatMessages addObjectsFromArray: newChatMessages];
        [_condLock unlockWithCondition: NEW_DATA];
    }
}

// Returns the engine's message type for the recipients of a robot message.
static int GSRobotMessageTypeForRecipients(GSRobotMessageRecipients recipients)
{
    switch(recipients)
    {
        case GSRobotMessageAllies:
            return MSGALLIES;
        case GSRobotMessageNearby:
            return MSGNEARBY;
        default:
            return MSGEVERYONE;
    }
}

// Returns the bit mask of the connected players with these names.
// Call this with the client locked.
static uint16_t GSRobotPlayersWithNames(NSArray<NSString*> *names)
{
    uint16_t players = 0;
    for(NSString *name in names)
    {
        const char *cname = name.UTF8String;
        for(int i = 0; i < MAX_PLAYERS; i++)
        {
            if(client.players[i].connected && strncmp(client.players[i].name, cname, MAXNAME) == 0)
                players |= 1 << i;
        }
    }
    return players;
}

static GSRobotMessageRecipients GSRobotRecipientsForMessageType(int type)
{
    switch(type)
    {
        case MSGALLIES:
            return GSRobotMessageAllies;
        case MSGNEARBY:
            return GSRobotMessageNearby;
        default:
            return GSRobotMessageEveryone;
    }
}

// Returns the chat messages that arrived since the previous call, and moves
// the chat cursor past them. Call this with the client locked.
- (NSArray<GSRobotMessage*> *)_readChatHistory
{
    uint32_t count = client.chat.count;
    if(!_chatCursor.started)
    {
        _chatCursor.read = count;
        _chatCursor.started = YES;
    }
    // A new game starts the history again from zero.
    if(count < _chatCursor.read)
        _chatCursor.read = 0;
    // Skip the messages that the history no longer holds.
    if(count - _chatCursor.read > MAXCHATHISTORY)
        _chatCursor.read = count - MAXCHATHISTORY;

    NSMutableArray<GSRobotMessage*> *result = [NSMutableArray array];
    for(; _chatCursor.read != count; _chatCursor.read++)
    {
        const struct ChatMessage *chatMessage = &client.chat.messages[_chatCursor.read % MAXCHATHISTORY];
        GSRobotMessage *message = [GSRobotMessage new];
        message.sender = chatMessage->player;
        message.recipients = GSRobotRecipientsForMessageType(chatMessage->to);
        message.text = [NSString stringWithUTF8String: chatMessage->text] ?: @"";
        [result addObject: message];
    }
    return result;
}

- (GSRobotCommandState *)stepSynchronously
{
    NSParameterAssert(_robot);
    NSParameterAssert(!_threaded);
    
    GSRobotGameState *gameState = [self _makeGameState];
    gameState.chatmessages = [self _readChatHistory];
    gameState.messages = [_messages copy];
    [_messages removeAllObjects];
    return [_robot stepXBoloRobotWithGameState: gameState];
}

- (void)applyCommand:(GSRobotCommandState *)commandState
{
    int keys = 0;
    if(commandState.accelerate) keys |= ACCELMASK;
    if(commandState.decelerate) keys |= BRAKEMASK;
    if(commandState.left)       keys |= TURNLMASK;
    if(commandState.right)      keys |= TURNRMASK;
    if(commandState.gunup)      keys |= INCREMASK;
    if(commandState.gundown)    keys |= DECREMASK;
    if(commandState.mine)       keys |= LMINEMASK;
    if(commandState.fire)       keys |= SHOOTMASK;
    
    keyevent(keys, 1);
    keyevent(~keys, 0);
    
    if(commandState.buildercommand != BUILDERNILL)
    {
        GSPoint p = { commandState.builderx, commandState.buildery };
        lockclient();
        buildercommand(commandState.buildercommand, p);
        unlockclient();
    }
    
    if(commandState.playersToAllyWith.count || commandState.playersToLeaveAllianceWith.count)
    {
        lockclient();
        uint16_t join = GSRobotPlayersWithNames(commandState.playersToAllyWith);
        uint16_t leave = GSRobotPlayersWithNames(commandState.playersToLeaveAllianceWith);
        if(join)
            requestalliance(join);
        if(leave)
            leavealliance(leave);
        unlockclient();
    }
    
    // sendmessage locks the client itself.
    for(GSRobotOutgoingMessage *message in commandState.messagestosend)
        sendmessage(message.text.UTF8String, GSRobotMessageTypeForRecipients(message.recipients));
}

- (nullable NSDictionary<NSString*, id> *)debugInfo
{
    if([_robot respondsToSelector: @selector(debugInfo)])
        return [_robot debugInfo];
    return nil;
}

- (nullable NSDictionary<NSString*, id> *)lastDebugInfo
{
    @synchronized(self) {
        return _lastDebugInfo;
    }
}

- (void)receivedMessage: (NSString *)message
{
    // The watcher thread takes the messages under the same lock.
    [_condLock lock];
    [_messages addObject: message];
    [_condLock unlock];
}

- (void)_watcherThread
{
    while(1)
    @autoreleasepool {
        [_condLock lockWhenCondition: NEW_DATA];
        if(_halt)
        {
            [_condLock unlockWithCondition: THREAD_EXITED];
            return;
        }
        
        GSRobotGameState *gsdata = _gamestate;
        NSArray *messages = [_messages copy];
        [_messages removeAllObjects];
        gsdata.messages = messages;
        gsdata.chatmessages = [_chatMessages copy];
        [_chatMessages removeAllObjects];
        [_condLock unlockWithCondition: NO_NEW_DATA];
        
        GSRobotCommandState *commandState = [_robot stepXBoloRobotWithGameState: gsdata];
        if(self.recordsDebugInfo)
        {
            NSDictionary *debug = [self debugInfo];
            @synchronized(self) {
                _lastDebugInfo = debug;
            }
        }
        
        [self applyCommand: commandState];
    }
}

@end
