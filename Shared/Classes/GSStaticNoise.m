//
//  GSStaticNoise.m
//  XBolo
//

#import "GSStaticNoise.h"

#include <stdlib.h>

/* The share of the pixels that turns black or white on each tick. A
 * recording of Mac Bolo shows the static cover about two thirds of the view
 * 60 ticks after it starts, and almost all of it after 190 ticks. */
static const double GSStaticNoiseSharePerTick = 1.0 / 60.0;

@implementation GSStaticNoise {
  NSMutableData *_pixels;
}

- (instancetype)initWithWidth:(NSUInteger)width height:(NSUInteger)height {
  NSParameterAssert(width > 0 && height > 0);
  if (self = [super init]) {
    _width = width;
    _height = height;
    _tick = 0;
    _pixels = [NSMutableData dataWithLength:width * height * 4];
  }
  return self;
}

- (NSData *)pixelData {
  return _pixels;
}

- (BOOL)advanceToTick:(NSUInteger)newTick {
  if (newTick <= _tick) {
    return NO;
  }

  const uint32_t count = (uint32_t)(_width * _height);
  const NSUInteger perTick = MAX((NSUInteger)1, (NSUInteger)llround(count * GSStaticNoiseSharePerTick));
  uint8_t *bytes = _pixels.mutableBytes;
  uint32_t colourBits = 0;
  int colourBitsLeft = 0;

  for (NSUInteger tick = _tick; tick < newTick; tick++) {
    for (NSUInteger n = 0; n < perTick; n++) {
      if (colourBitsLeft == 0) {
        colourBits = arc4random();
        colourBitsLeft = 32;
      }
      const uint8_t value = (colourBits & 1) ? 0xff : 0x00;
      colourBits >>= 1;
      colourBitsLeft--;

      uint8_t *pixel = bytes + (size_t)arc4random_uniform(count) * 4;
      pixel[0] = value;
      pixel[1] = value;
      pixel[2] = value;
      pixel[3] = 0xff;
    }
  }

  _tick = newTick;
  return YES;
}

@end
