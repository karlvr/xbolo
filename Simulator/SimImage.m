//
//  SimImage.m
//  XBolo Sim
//

#import "SimImage.h"
#include "client.h"

#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>

// The color of a tile that the player knows, as red, green and blue.
static void SimTileColor(GSTile tile, CGFloat rgb[3])
{
    static const CGFloat colors[][3] = {
        [kWallTile] = { 0.42, 0.33, 0.25 },
        [kRiverTile] = { 0.30, 0.55, 0.90 },
        [kSwampTile] = { 0.33, 0.45, 0.33 },
        [kCraterTile] = { 0.45, 0.40, 0.32 },
        [kRoadTile] = { 0.12, 0.12, 0.12 },
        [kForestTile] = { 0.08, 0.40, 0.12 },
        [kRubbleTile] = { 0.55, 0.50, 0.40 },
        [kGrassTile] = { 0.45, 0.72, 0.33 },
        [kDamagedWallTile] = { 0.55, 0.42, 0.30 },
        [kBoatTile] = { 0.70, 0.50, 0.25 },
    };
    GSTile base = tile;
    switch (tile) {
        case kMinedSwampTile: base = kSwampTile; break;
        case kMinedCraterTile: base = kCraterTile; break;
        case kMinedRoadTile: base = kRoadTile; break;
        case kMinedForestTile: base = kForestTile; break;
        case kMinedRubbleTile: base = kRubbleTile; break;
        case kMinedGrassTile: base = kGrassTile; break;
        default: break;
    }
    if (base <= kBoatTile) {
        memcpy(rgb, colors[base], sizeof(colors[base]));
        return;
    }
    if (tile == kSeaTile || tile == kMinedSeaTile) {
        rgb[0] = 0.10; rgb[1] = 0.22; rgb[2] = 0.50;
    }
    else if (tile == kUnknownTile) {
        rgb[0] = 0.06; rgb[1] = 0.06; rgb[2] = 0.08;
    }
    else {
        // Bases and pills: their markers cover the tile, so use grass.
        memcpy(rgb, colors[kGrassTile], sizeof(colors[kGrassTile]));
    }
}

static BOOL SimIsMined(GSTile tile)
{
    return (tile >= kMinedSwampTile && tile <= kMinedGrassTile) || tile == kMinedSeaTile;
}

SimArea SimAreaAround(const Vec2f *points, int count, int margin)
{
    float minX = WIDTH, minY = WIDTH, maxX = 0, maxY = 0;
    for (int i = 0; i < count; i++) {
        minX = MIN(minX, points[i].x); maxX = MAX(maxX, points[i].x);
        minY = MIN(minY, points[i].y); maxY = MAX(maxY, points[i].y);
    }
    if (count == 0) { minX = minY = 0; maxX = maxY = WIDTH - 1; }
    int x0 = MAX(0, (int)minX - margin), y0 = MAX(0, (int)minY - margin);
    int x1 = MIN(WIDTH - 1, (int)maxX + margin), y1 = MIN(WIDTH - 1, (int)maxY + margin);
    return (SimArea){ x0, y0, x1 - x0 + 1, y1 - y0 + 1 };
}

BOOL SimWriteMapImage(NSString *path, SimArea area, int scale,
                      const Vec2f *trail, int trailCount,
                      NSArray<NSArray<NSNumber *> *> *plannedPath,
                      const SimMarker *markers, int markerCount)
{
    size_t width = (size_t)(area.width * scale), height = (size_t)(area.height * scale);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, width, height, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!c) return NO;

    // Use map coordinates: x to the right and y down, in tiles.
    CGContextTranslateCTM(c, 0, height);
    CGContextScaleCTM(c, scale, -scale);
    CGContextTranslateCTM(c, -area.x, -area.y);

    for (int y = area.y; y < area.y + area.height; y++) {
        for (int x = area.x; x < area.x + area.width; x++) {
            GSTile tile = client.seentiles[y][x];
            CGFloat rgb[3];
            SimTileColor(tile, rgb);
            CGContextSetRGBFillColor(c, rgb[0], rgb[1], rgb[2], 1);
            CGContextFillRect(c, CGRectMake(x, y, 1, 1));
            if (SimIsMined(tile)) {
                CGContextSetRGBFillColor(c, 0.9, 0.1, 0.1, 1);
                CGContextFillEllipseInRect(c, CGRectMake(x + 0.35, y + 0.35, 0.3, 0.3));
            }
        }
    }

    // Bases: green when friendly, red when hostile, yellow when neutral.
    for (int i = 0; i < client.nbases; i++) {
        int owner = client.bases[i].owner;
        BOOL friendly = owner == client.player || (owner != NEUTRAL && testalliance(owner, client.player));
        if (owner == NEUTRAL) CGContextSetRGBFillColor(c, 0.95, 0.85, 0.20, 1);
        else if (friendly) CGContextSetRGBFillColor(c, 0.20, 0.90, 0.30, 1);
        else CGContextSetRGBFillColor(c, 0.90, 0.20, 0.20, 1);
        CGContextFillRect(c, CGRectMake(client.bases[i].x + 0.1, client.bases[i].y + 0.1, 0.8, 0.8));
        CGContextSetRGBStrokeColor(c, 0, 0, 0, 1);
        CGContextSetLineWidth(c, 0.08);
        CGContextStrokeRect(c, CGRectMake(client.bases[i].x + 0.1, client.bases[i].y + 0.1, 0.8, 0.8));
    }

    // Pills: cyan when friendly, magenta when hostile; brighter with more armour.
    for (int i = 0; i < client.npills; i++) {
        if (client.pills[i].armour == ONBOARD) continue;
        int owner = client.pills[i].owner;
        BOOL friendly = owner == client.player || (owner != NEUTRAL && testalliance(owner, client.player));
        CGFloat strength = 0.35 + 0.65 * client.pills[i].armour / 15.0;
        if (friendly) CGContextSetRGBFillColor(c, 0.1, 0.8 * strength, 0.9 * strength, 1);
        else CGContextSetRGBFillColor(c, 0.9 * strength, 0.1, 0.8 * strength, 1);
        CGContextFillEllipseInRect(c, CGRectMake(client.pills[i].x + 0.15, client.pills[i].y + 0.15, 0.7, 0.7));
    }

    // The planned path.
    if (plannedPath.count > 1) {
        CGContextSetRGBStrokeColor(c, 1, 1, 1, 0.8);
        CGContextSetLineWidth(c, 0.15);
        for (NSUInteger i = 0; i < plannedPath.count; i++) {
            CGFloat px = plannedPath[i][0].doubleValue + 0.5, py = plannedPath[i][1].doubleValue + 0.5;
            if (i == 0) CGContextMoveToPoint(c, px, py);
            else CGContextAddLineToPoint(c, px, py);
        }
        CGContextStrokePath(c);
    }

    // The trail, from blue at the start to red at the end.
    CGContextSetLineWidth(c, 0.12);
    CGContextSetLineCap(c, kCGLineCapRound);
    for (int i = 1; i < trailCount; i++) {
        float dx = trail[i].x - trail[i - 1].x, dy = trail[i].y - trail[i - 1].y;
        if (dx * dx + dy * dy > 1.0f) continue; // a respawn
        CGFloat t = trailCount > 1 ? (CGFloat)i / (trailCount - 1) : 1;
        CGContextSetRGBStrokeColor(c, t, 0.2, 1 - t, 0.9);
        CGContextMoveToPoint(c, trail[i - 1].x, trail[i - 1].y);
        CGContextAddLineToPoint(c, trail[i].x, trail[i].y);
        CGContextStrokePath(c);
    }

    for (int i = 0; i < markerCount; i++) {
        Vec2f p = markers[i].position;
        switch (markers[i].kind) {
            case SimMarkerDeath:
                CGContextSetRGBStrokeColor(c, 1, 0.1, 0.1, 1);
                CGContextSetLineWidth(c, 0.2);
                CGContextMoveToPoint(c, p.x - 0.5, p.y - 0.5); CGContextAddLineToPoint(c, p.x + 0.5, p.y + 0.5);
                CGContextMoveToPoint(c, p.x + 0.5, p.y - 0.5); CGContextAddLineToPoint(c, p.x - 0.5, p.y + 0.5);
                CGContextStrokePath(c);
                break;
            case SimMarkerCapture:
                CGContextSetRGBStrokeColor(c, 0.2, 1, 0.3, 1);
                CGContextSetLineWidth(c, 0.2);
                CGContextStrokeEllipseInRect(c, CGRectMake(p.x - 0.4, p.y - 0.4, 1.8, 1.8));
                break;
            case SimMarkerTarget:
                CGContextSetRGBStrokeColor(c, 1, 0.9, 0.1, 1);
                CGContextSetLineWidth(c, 0.15);
                CGContextStrokeEllipseInRect(c, CGRectMake(p.x - 0.3, p.y - 0.3, 1.6, 1.6));
                break;
            case SimMarkerTank: {
                // The angle increases counterclockwise from east, and north is -y.
                CGFloat ax = cos(markers[i].angle), ay = -sin(markers[i].angle);
                CGContextSetRGBFillColor(c, 1, 1, 1, 1);
                CGContextMoveToPoint(c, p.x + ax * 0.6, p.y + ay * 0.6);
                CGContextAddLineToPoint(c, p.x - ax * 0.4 - ay * 0.35, p.y - ay * 0.4 + ax * 0.35);
                CGContextAddLineToPoint(c, p.x - ax * 0.4 + ay * 0.35, p.y - ay * 0.4 - ax * 0.35);
                CGContextClosePath(c);
                CGContextFillPath(c);
                break;
            }
        }
    }

    CGImageRef image = CGBitmapContextCreateImage(c);
    CGContextRelease(c);
    if (!image) return NO;
    NSURL *url = [NSURL fileURLWithPath: path];
    CGImageDestinationRef destination = CGImageDestinationCreateWithURL((__bridge CFURLRef)url, CFSTR("public.png"), 1, NULL);
    BOOL ok = NO;
    if (destination) {
        CGImageDestinationAddImage(destination, image, NULL);
        ok = CGImageDestinationFinalize(destination);
        CFRelease(destination);
    }
    CGImageRelease(image);
    return ok;
}
