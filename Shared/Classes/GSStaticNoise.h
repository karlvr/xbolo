//
//  GSStaticNoise.h
//  XBolo
//

@import Foundation;

NS_ASSUME_NONNULL_BEGIN

/// A field of black and white static that grows tick by tick, as Mac Bolo
/// shows over the map while the player's tank is dead.
///
/// On each tick, a fixed share of the pixels turns black or white at random.
/// A pixel can change again on a later tick. The other pixels stay clear, so
/// the static covers most of the field after a few seconds.
///
/// Make a field at the size of the view in game pixels. Then call
/// `advanceToTick:` with the ticks of static so far, and draw `pixelData`.
@interface GSStaticNoise : NSObject

/// The width of the field in pixels.
@property (nonatomic, readonly) NSUInteger width;
/// The height of the field in pixels.
@property (nonatomic, readonly) NSUInteger height;
/// The ticks of static in the field.
@property (nonatomic, readonly) NSUInteger tick;
/// The pixels of the field, row by row, with 4 bytes for each pixel in RGBA
/// order. A clear pixel is 4 bytes of 0. The data changes when the field
/// advances, so copy it to keep it.
@property (nonatomic, readonly) NSData *pixelData;

/// Makes a clear field. `width` and `height` must be more than 0.
- (instancetype)initWithWidth:(NSUInteger)width height:(NSUInteger)height NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// Adds the static of each tick after `tick` up to `newTick`, and sets `tick`
/// to `newTick`. A `newTick` that is not after `tick` does not change the
/// field. Returns true when the pixels changed.
- (BOOL)advanceToTick:(NSUInteger)newTick;

@end

NS_ASSUME_NONNULL_END
