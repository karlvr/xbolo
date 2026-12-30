//
//  GSAutoScroll.c
//  XBolo
//

#include "GSAutoScroll.h"

#include <math.h>
#include <stdbool.h>

#define SQUARE 16.0

/* The distances to keep between an edge of the view and the center of each
 * thing. A small view uses a fraction of its size for the tank. */
static const CGFloat kTankMargin = 2.5 * SQUARE;
static const CGFloat kGunsightMargin = 0.4 * SQUARE;
static const CGFloat kObjectMargin = 0.5 * SQUARE;
/* An object in view stays in view up to this distance from the tank, as a
 * fraction of half the view. It is 12 squares in the view of Mac Bolo, which is
 * 15 squares wide. */
static const CGFloat kKeepDistance = 1.6;
/* The tank does not see farther than this. */
static const CGFloat kMaxKeepDistance = 14 * SQUARE;
/* An object out of view must be nearer by this distance to scroll the view. The
 * difference prevents a jump back and forth when an object is at the limit. */
static const CGFloat kShowGap = SQUARE;
/* The space that the camera must still have after it shows an object. An object
 * that moves needs space, or the view follows each movement. An object out of
 * view needs more, for the same reason as above. */
static const CGFloat kMovingSpace = SQUARE;
static const CGFloat kShowSpace = SQUARE;
/* An object in view keeps its priority until an object out of view is nearer
 * to the tank by more than this. */
static const CGFloat kShownAdvantage = SQUARE;
/* A scroll for the gunsight goes as far as the tank moves in this time. */
static const CGFloat kScrollSeconds = 1.25;

/** The positions on one axis that are possible for the camera. */
typedef struct {
  CGFloat min, max;
} Range;

/** One axis of the view, the tank and the gunsight. */
typedef struct {
  CGFloat camera, half, tank, gunsight;
} Axis;

static Axis xAxis(GSTankView view) {
  return (Axis){ view.camera.x, view.halfView.width, view.tank.x, view.gunsight.x };
}

static Axis yAxis(GSTankView view) {
  return (Axis){ view.camera.y, view.halfView.height, view.tank.y, view.gunsight.y };
}

static Range intersection(Range a, Range b) {
  return (Range){ fmax(a.min, b.min), fmin(a.max, b.max) };
}

static bool contains(Range range, CGFloat value) {
  return value >= range.min && value <= range.max;
}

static CGFloat clamp(CGFloat value, Range range) {
  return fmin(fmax(value, range.min), range.max);
}

/** Returns the camera positions that keep the value in view, not nearer than
 * the margin to an edge. */
static Range rangeShowing(CGFloat value, CGFloat half, CGFloat margin) {
  return (Range){ value - (half - margin), value + (half - margin) };
}

static Range rangeShowingTank(Axis axis) {
  return rangeShowing(axis.tank, axis.half, fmin(kTankMargin, axis.half * 0.4));
}

/** Returns the camera positions that show all of an object at the value. */
static Range rangeShowingObject(CGFloat value, CGFloat half) {
  return rangeShowing(value, half, fmin(kObjectMargin, half * 0.25));
}

/** Returns the camera positions that keep the gunsight in view. For a gunsight
 * that is farther than half the view, the middle of the view is the tank. */
static Range rangeShowingGunsight(Axis axis) {
  const CGFloat margin = fmin(kGunsightMargin, axis.half * 0.25);
  const CGFloat reach = axis.half - margin;
  const CGFloat offset = clamp(axis.gunsight - axis.tank, (Range){ -reach, reach });
  return rangeShowing(axis.tank + offset, axis.half, margin);
}

static CGFloat wholeSquares(CGFloat distance) {
  return ceil(distance / SQUARE) * SQUARE;
}

/** Returns the part of the range between whole pixels. The map is not sharp
 * when the camera is at a fraction of a pixel. */
static Range wholePixels(Range range) {
  const Range whole = { ceil(range.min), floor(range.max) };
  if (whole.min > whole.max) {
    const CGFloat middle = round((range.min + range.max) * 0.5);
    return (Range){ middle, middle };
  }
  return whole;
}

/** Returns the camera position for one axis. The allowed range shows the
 * objects, and must be a part of the range that shows the tank. The position is
 * in that range, except when an object would pull the view away from the
 * gunsight. The tank is in view in all cases. */
static CGFloat scrolledCamera(Axis axis, Range allowed, CGFloat speed) {
  const Range wanted = intersection(rangeShowingTank(axis), rangeShowingGunsight(axis));
  const CGFloat extra = fmax(round(speed * kScrollSeconds / SQUARE) - 1, 0) * SQUARE;
  const CGFloat camera = axis.camera;
  const CGFloat up = camera < wanted.min ? wholeSquares(wanted.min - camera) + extra : 0;
  const CGFloat down = camera > wanted.max ? wholeSquares(camera - wanted.max) + extra : 0;

  /* An object can hold the view, but it does not pull the view back while the
   * gunsight is at the opposite edge. The view would then jump. */
  if ((up > 0 && camera > allowed.max) || (down > 0 && camera < allowed.min)) {
    return camera;
  }

  /* The tank and the objects have priority over the gunsight. A whole square
   * prevents many small scrolls when an object moves. */
  if (camera < allowed.min) {
    return clamp(camera + fmax(up, wholeSquares(allowed.min - camera)), allowed);
  }
  if (camera > allowed.max) {
    return clamp(camera - fmax(down, wholeSquares(camera - allowed.max)), allowed);
  }

  /* An object that holds the view back can leave space for less than a square.
   * Wait until there is more space. */
  const CGFloat end = clamp(camera + up - down, allowed);
  return fabs(end - camera) < SQUARE ? camera : end;
}

static CGFloat distanceFromTank(GSTankView view, CGPoint point) {
  return hypot(point.x - view.tank.x, point.y - view.tank.y);
}

static bool isShown(GSTankView view, CGPoint point) {
  return contains(rangeShowing(point.x, view.halfView.width, 0), view.camera.x) &&
    contains(rangeShowing(point.y, view.halfView.height, 0), view.camera.y);
}

/** Returns true when the interest is near enough to have an effect. */
static bool isNear(GSTankView view, GSInterest interest) {
  const CGFloat half = fmin(view.halfView.width, view.halfView.height);
  const CGFloat keep = fmin(half * kKeepDistance, kMaxKeepDistance);
  return distanceFromTank(view, interest.point) <= (isShown(view, interest.point) ? keep : keep - kShowGap);
}

/** Returns the space that the camera must have on each axis after it shows the
 * interest. */
static CGFloat neededSpace(GSTankView view, GSInterest interest) {
  return (interest.kind == GSInterestTank ? kMovingSpace : 0) + (isShown(view, interest.point) ? 0 : kShowSpace);
}

/** Returns true when interest a has priority over interest b. */
static bool precedes(GSTankView view, GSInterest a, GSInterest b) {
  if (a.kind != b.kind) {
    return a.kind < b.kind;
  }
  const CGFloat aDistance = distanceFromTank(view, a.point) - (isShown(view, a.point) ? kShownAdvantage : 0);
  const CGFloat bDistance = distanceFromTank(view, b.point) - (isShown(view, b.point) ? kShownAdvantage : 0);
  return aDistance < bDistance;
}

/** Limits the ranges to camera positions that show the near interests, in the
 * order of their priority. Ignores each interest that does not fit. */
static void showInterests(Range *x, Range *y, GSTankView view, const GSInterest *interests, size_t count) {
  bool done[count > 0 ? count : 1];
  for (size_t i = 0; i < count; i++) {
    done[i] = !isNear(view, interests[i]);
  }
  for (;;) {
    size_t next = count;
    for (size_t i = 0; i < count; i++) {
      if (!done[i] && (next == count || precedes(view, interests[i], interests[next]))) {
        next = i;
      }
    }
    if (next == count) {
      return;
    }
    done[next] = true;

    const Range xBoth = intersection(*x, rangeShowingObject(interests[next].point.x, view.halfView.width));
    const Range yBoth = intersection(*y, rangeShowingObject(interests[next].point.y, view.halfView.height));
    const CGFloat space = neededSpace(view, interests[next]);
    if (xBoth.max - xBoth.min >= space && yBoth.max - yBoth.min >= space) {
      *x = xBoth;
      *y = yBoth;
    }
  }
}

CGPoint cameraShowingTank(GSTankView view, CGPoint camera) {
  const Range x = rangeShowingObject(view.tank.x, view.halfView.width);
  const Range y = rangeShowingObject(view.tank.y, view.halfView.height);
  return CGPointMake(clamp(camera.x, wholePixels(x)), clamp(camera.y, wholePixels(y)));
}

CGPoint autoScrollCamera(GSTankView view, const GSInterest *interests, size_t count) {
  const Axis x = xAxis(view);
  const Axis y = yAxis(view);
  Range xAllowed = rangeShowingTank(x);
  Range yAllowed = rangeShowingTank(y);
  showInterests(&xAllowed, &yAllowed, view, interests, count);
  return CGPointMake(scrolledCamera(x, wholePixels(xAllowed), view.speed),
                     scrolledCamera(y, wholePixels(yAllowed), view.speed));
}
