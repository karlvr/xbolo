/* GSXBoloController.h - Minimal header for ObjC callbacks and bridging header */
/* The actual class implementation is in GSXBoloController.swift. */
/* ObjC files that need the full class interface should import XBolo-Swift.h. */

#import <Cocoa/Cocoa.h>

#include "vector.h"
#include "rect.h"
#include "bolo.h"
#include "server.h"
#include "client.h"
#include "resolver.h"
#include "tracker.h"

// Forward declaration so ObjC code can declare pointers to the class.
// The full class interface is generated in XBolo-Swift.h.
@class GSXBoloController;

// C callback functions registered with initbolo() in Main.m.
// Implemented in BoloCallbacks.m.
void setplayerstatus(int player);
void setpillstatus(int pill);
void setbasestatus(int base);
void settankstatus(void);
void playsound(int sound);
void printmessage(int type, const char *text);
void joinprogress(int statuscode, float progress);
void trackerprogress(int statuscode);
void clientloopupdate(void);
