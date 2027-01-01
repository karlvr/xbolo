#import <Cocoa/Cocoa.h>
#import <AVFoundation/AVFoundation.h>
#import "XBolo-Swift.h"

#include "bolo.h"
#include "client.h"

#include <assert.h>
#include <netdb.h>

// These C callback functions are registered with initbolo() in Main.m.
// They dispatch to the Swift GSXBoloController via the BoloGlobals.controller reference.

void setplayerstatus(int player) {
    assert(player >= 0 && player < MAX_PLAYERS);
    @autoreleasepool {
        GSXBoloController *controller = BoloGlobals.controller;
        NSString *str = [NSString stringWithFormat:@"%d", player];
        dispatch_async(dispatch_get_main_queue(), ^{
            [controller setPlayerStatus:str];
        });
    }
}

void setpillstatus(int pill) {
    assert(pill >= 0 && pill < MAX_PILLS);
    @autoreleasepool {
        GSXBoloController *controller = BoloGlobals.controller;
        NSString *str = [NSString stringWithFormat:@"%d", pill];
        dispatch_async(dispatch_get_main_queue(), ^{
            [controller setPillStatus:str];
        });
    }
}

void setbasestatus(int base) {
    assert(base >= 0 && base < MAX_BASES);
    @autoreleasepool {
        GSXBoloController *controller = BoloGlobals.controller;
        NSString *str = [NSString stringWithFormat:@"%d", base];
        dispatch_async(dispatch_get_main_queue(), ^{
            [controller setBaseStatus:str];
        });
    }
}

void settankstatus(void) {
    @autoreleasepool {
        GSXBoloController *controller = BoloGlobals.controller;
        dispatch_async(dispatch_get_main_queue(), ^{
            [controller setTankStatusBars];
        });
    }
}

void playsound(int snd) {
    if (BoloGlobals.muteGlobal) return;

    @autoreleasepool {
        NSArray<AVAudioPlayer *> *array = nil;

        switch (snd) {
        case kBubblesSound:
            array = BoloGlobals.bubblessounds;
            break;
        case kBuildSound:
            array = BoloGlobals.buildsounds;
            break;
        case kBuilderDeathSound:
            array = BoloGlobals.builderdeathsounds;
            break;
        case kExplosionSound:
            array = BoloGlobals.explosionsounds;
            break;
        case kFarBuildSound:
            array = BoloGlobals.farbuildsounds;
            break;
        case kFarBuilderDeathSound:
            array = BoloGlobals.farbuilderdeathsounds;
            break;
        case kFarExplosionSound:
            array = BoloGlobals.farexplosionsounds;
            break;
        case kFarHitTankSound:
            array = BoloGlobals.farhittanksounds;
            break;
        case kFarHitTerrainSound:
            array = BoloGlobals.farhitterrainsounds;
            break;
        case kFarHitTreeSound:
            array = BoloGlobals.farhittreesounds;
            break;
        case kFarShotSound:
            array = BoloGlobals.farshotsounds;
            break;
        case kFarSinkSound:
            array = BoloGlobals.farsinksounds;
            break;
        case kFarSuperBoomSound:
            array = BoloGlobals.farsuperboomsounds;
            break;
        case kFarTreeSound:
            array = BoloGlobals.fartreesounds;
            break;
        case kHitTankSound:
            array = BoloGlobals.hittanksounds;
            break;
        case kHitTerrainSound:
            array = BoloGlobals.hitterrainsounds;
            break;
        case kHitTreeSound:
            array = BoloGlobals.hittreesounds;
            break;
        case kMineSound:
            array = BoloGlobals.minesounds;
            break;
        case kMsgReceivedSound:
            array = BoloGlobals.msgreceivedsounds;
            break;
        case kPillShotSound:
            array = BoloGlobals.pillshotsounds;
            break;
        case kSinkSound:
            array = BoloGlobals.sinksounds;
            break;
        case kSuperBoomSound:
            array = BoloGlobals.superboomsounds;
            break;
        case kTankShotSound:
            array = BoloGlobals.tankshotsounds;
            break;
        case kTreeSound:
            array = BoloGlobals.treesounds;
            break;
        default:
            array = nil;
            break;
        }

        for (NSInteger i = 0; i < array.count; i++) {
            if (![array[i] isPlaying]) {
                [array[i] setCurrentTime:0];
                [array[i] play];
                break;
            }
        }
    }
}

void printmessage(int type, const char *text) {
    assert(type == MSGEVERYONE || type == MSGALLIES || type == MSGNEARBY || type == MSGGAME);

    @autoreleasepool {
        NSDictionary *attr;

        switch (type) {
        case MSGEVERYONE:
            attr = @{};
            break;
        case MSGALLIES:
            attr = @{NSForegroundColorAttributeName: [NSColor purpleColor]};
            break;
        case MSGNEARBY:
            attr = @{NSForegroundColorAttributeName: [NSColor redColor]};
            break;
        case MSGGAME:
            attr = @{NSForegroundColorAttributeName: [NSColor blueColor]};
            break;
        default:
            assert(0);
            break;
        }

        NSString *string = @(text);
        NSAttributedString *attrstring = [[NSAttributedString alloc] initWithString:string attributes:attr];
        GSXBoloController *controller = BoloGlobals.controller;
        int msgType = type;
        dispatch_async(dispatch_get_main_queue(), ^{
            [controller printMessage:attrstring];
            [[BoloGameState shared] appendMessageWithType:msgType text:string];
        });

        if (type == MSGEVERYONE || type == MSGALLIES || type == MSGNEARBY) {
            playsound(kMsgReceivedSound);
        }
        // The robot gets each line that the player can read, the announcements
        // of the game included.
        [controller sendMessageToRobot:string];
    }
}

void joinprogress(int statuscode, float progress) {
    @autoreleasepool {
        __unsafe_unretained GSXBoloController *controller = BoloGlobals.controller;
        switch (statuscode) {
        /* status updates */
        case kJoinRESOLVING:
            dispatch_async(dispatch_get_main_queue(), ^{
                [controller updateJoinProgressStatus:NSLocalizedString(@"Resolving Hostname...", @"Resolving Hostname...")];
            });
            break;

        case kJoinCONNECTING:
            dispatch_async(dispatch_get_main_queue(), ^{
                [controller updateJoinProgressStatus:NSLocalizedString(@"Connecting...", @"Connecting...")];
            });
            break;

        case kJoinSENDJOIN:
            dispatch_async(dispatch_get_main_queue(), ^{
                [controller updateJoinProgressStatus:NSLocalizedString(@"Sending Client Data", @"Sending Client Data")];
            });
            break;

        case kJoinRECVPREAMBLE:
            dispatch_async(dispatch_get_main_queue(), ^{
                [controller updateJoinProgressStatus:NSLocalizedString(@"Receiving Server Data", @"Receiving Server Data")];
            });
            break;

        case kJoinRECVMAP:
            dispatch_async(dispatch_get_main_queue(), ^{
                [controller updateJoinProgressStatus:NSLocalizedString(@"Receving Map Data", @"Receving Map Data")];
                [controller updateJoinProgressIndicator:@(progress)];
            });
            break;

        case kJoinSUCCESS:
            dispatch_async(dispatch_get_main_queue(), ^{
                [controller joinSuccess];
            });
            break;

        /* errors */
        case kJoinEHOSTNOTFOUND:
            dispatch_async(dispatch_get_main_queue(), ^{
                [controller joinDNSError:@(hstrerror(HOST_NOT_FOUND))];
            });
            break;

        case kJoinEHOSTNORECOVERY:
            dispatch_async(dispatch_get_main_queue(), ^{
                [controller joinDNSError:@(hstrerror(NO_RECOVERY))];
            });
            break;

        case kJoinEHOSTNODATA:
            dispatch_async(dispatch_get_main_queue(), ^{
                [controller joinDNSError:@(hstrerror(NO_DATA))];
            });
            break;

        case kJoinETIMEOUT:
            dispatch_async(dispatch_get_main_queue(), ^{
                [controller joinTimeOut];
            });
            break;

        case kJoinECONNREFUSED:
            dispatch_async(dispatch_get_main_queue(), ^{
                [controller joinConnectionRefused];
            });
            break;

        case kJoinENETUNREACH:
            dispatch_async(dispatch_get_main_queue(), ^{
                [controller joinNetUnreachable];
            });
            break;

        case kJoinEHOSTUNREACH:
            dispatch_async(dispatch_get_main_queue(), ^{
                [controller joinHostUnreachable];
            });
            break;

        case kJoinEBADVERSION:
            dispatch_async(dispatch_get_main_queue(), ^{
                [controller joinBadVersion];
            });
            break;

        case kJoinEDISALLOW:
            dispatch_async(dispatch_get_main_queue(), ^{
                [controller joinDisallow];
            });
            break;

        case kJoinEBADPASS:
            dispatch_async(dispatch_get_main_queue(), ^{
                [controller joinBadPassword];
            });
            break;

        case kJoinESERVERFULL:
            dispatch_async(dispatch_get_main_queue(), ^{
                [controller joinServerFull];
            });
            break;

        case kJoinETIMELIMIT:
            dispatch_async(dispatch_get_main_queue(), ^{
                [controller joinTimeLimit];
            });
            break;

        case kJoinEBANNEDPLAYER:
            dispatch_async(dispatch_get_main_queue(), ^{
                [controller joinBannedPlayer];
            });
            break;

        case kJoinESERVERERROR:
            dispatch_async(dispatch_get_main_queue(), ^{
                [controller joinServerError];
            });
            break;

        case kJoinECONNRESET:
            dispatch_async(dispatch_get_main_queue(), ^{
                [controller joinConnectionReset];
            });
            break;

        default:
            assert(0);
            break;
        }
    }
}

void clientloopupdate(void) {
    [BoloGlobals.controller clientLoopUpdate];
}

void trackerprogress(int statuscode) {
    /* Not implemented in original - placeholder */
}
