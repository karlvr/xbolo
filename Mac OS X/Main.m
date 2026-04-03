#import <Cocoa/Cocoa.h>
#import "GSXBoloController.h"

// Import the generated Swift header for programmatic controller creation
#if __has_include("XBolo-Swift.h")
#import "XBolo-Swift.h"
#elif __has_include("Magma-Swift.h")
#import "Magma-Swift.h"
#endif

#include "bolo.h"
#include "server.h"
#include "client.h"
#include "errchk.h"

int main(int argc, const char *argv[]) {
TRY
  if (initbolo(setplayerstatus, setpillstatus, setbasestatus, settankstatus, playsound, printmessage, joinprogress, clientloopupdate)) LOGFAIL(errno)

CLEANUP
  switch (ERROR) {
  case 0:
    {
      // Create the application
      [NSApplication sharedApplication];

      // Create the controller programmatically (replaces XIB-based instantiation)
      GSXBoloController *controller = [[GSXBoloController alloc] init];
      [controller setupWindows];

      // Set as app delegate
      [NSApp setDelegate:controller];

      // Run the application
      [NSApp run];

      RETURN(0)
    }

  default:
    PCRIT(ERROR);
    printlineinfo();
    CLEARERRLOG
    exit(EXIT_FAILURE);
  }
END
}

