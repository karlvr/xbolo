//
//  SimImage.h
//  XBolo Sim
//
//  Draws pictures of a game in the simulator: the map that the player knows,
//  the path of the tank, the robot's planned path and markers.
//

#import <Foundation/Foundation.h>
#include "bolo.h"

NS_ASSUME_NONNULL_BEGIN

/// The kinds of marker that a picture can show.
typedef NS_ENUM(int, SimMarkerKind) {
    SimMarkerDeath,     ///< where the tank died: a red cross
    SimMarkerCapture,   ///< a base that the robot captured: a green ring
    SimMarkerTank,      ///< the tank and its angle: a white arrow
    SimMarkerTarget,    ///< the robot's goal: a yellow ring
};

/// A marker on a picture of the map.
typedef struct {
    SimMarkerKind kind;
    Vec2f position;     ///< in tiles
    float angle;        ///< radians, for SimMarkerTank
} SimMarker;

/// An area of the map, in tiles.
typedef struct {
    int x, y, width, height;
} SimArea;

/// Returns the smallest area that holds `count` points, with `margin` tiles
/// around them, inside the map.
SimArea SimAreaAround(const Vec2f *points, int count, int margin);

/// Writes a PNG picture of `area` at `scale` pixels per tile to `path`. The
/// picture shows the tiles that the local player knows, the bases and pills,
/// the trail of the tank (blue at the start, red at the end), the planned
/// path (white) and the markers. Call this with the client locked. Returns
/// NO when the file cannot be written.
BOOL SimWriteMapImage(NSString *path, SimArea area, int scale,
                      const Vec2f *_Nullable trail, int trailCount,
                      NSArray<NSArray<NSNumber *> *> *_Nullable plannedPath,
                      const SimMarker *_Nullable markers, int markerCount);

NS_ASSUME_NONNULL_END
