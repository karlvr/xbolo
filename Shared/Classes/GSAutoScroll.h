//
//  GSAutoScroll.h
//  XBolo
//
//  Decides where the map view moves when it scrolls automatically.
//

#ifndef GSAUTOSCROLL_H
#define GSAUTOSCROLL_H

#include <CoreGraphics/CoreGraphics.h>
#include <stddef.h>

/** The view and the tank that decide an automatic scroll. All positions and
 * distances are in one coordinate system, with 16 units for each map square. */
typedef struct {
  CGPoint camera;   /* center of the view */
  CGSize halfView;  /* half of the visible size */
  CGPoint tank;
  CGPoint gunsight;
  CGFloat speed;    /* distance that the tank moves in a second */
} GSTankView;

/** The kinds of objects that an automatic scroll tries to show. A kind with a
 * lower value has priority when the view cannot show all the objects. */
typedef enum {
  GSInterestTank,
  GSInterestStructure, /* a pillbox or a base */
} GSInterestKind;

/** An object that the player wants to see. */
typedef struct {
  GSInterestKind kind;
  CGPoint point;
} GSInterest;

/** Returns the position nearest to the given camera position that shows all of
 * the tank. Use this when something other than the automatic scroll moves the
 * camera. */
CGPoint cameraShowingTank(GSTankView view, CGPoint camera);

/** Returns the position that the camera must have. It is the current position
 * when the view does not need to scroll.
 *
 * These are the rules of Mac Bolo, measured from a recording:
 * - A gunsight that touches an edge scrolls the view. A faster tank scrolls it
 *   farther.
 * - An object of interest near the tank stays in view, also when the gunsight
 *   then goes out of the view.
 * - An object of interest that comes near the tank scrolls the view.
 * - The tank does not come near an edge.
 *
 * Mac Bolo can jump between two positions when an object is at the limit of
 * "near". Here, an object must come nearer to scroll the view than to stay in
 * it, and does not pull the view away from a gunsight at the opposite edge. A
 * larger view also shows objects that are farther from the tank. */
CGPoint autoScrollCamera(GSTankView view, const GSInterest *interests, size_t count);

#endif
