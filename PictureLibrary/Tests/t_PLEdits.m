/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PLEdits.m - edits kept as settings: turning (the crop turns along),
 * straightening, cropping and the adjustments, stored and read back;
 * and the pixels they make: camera orientations, quarter turns, crops,
 * reduced sizes and the color adjustments.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PLEdits.h"
#import "PLRender.h"

static const uint32_t RED = 0xFF0000FF;
static const uint32_t GREEN = 0x00FF00FF;
static const uint32_t BLUE = 0x0000FFFF;
static const uint32_t WHITE = 0xFFFFFFFF;

/* A 2 x 2 picture: red, green on top; blue, white below */
static PLBitmap *quad(void)
{
  PLBitmap *b = [[[PLBitmap alloc] initWithWidth: 2 height: 2] autorelease];
  [b setPixel: RED atX: 0 y: 0];
  [b setPixel: GREEN atX: 1 y: 0];
  [b setPixel: BLUE atX: 0 y: 1];
  [b setPixel: WHITE atX: 1 y: 1];
  return b;
}

static BOOL corners(PLBitmap *b, uint32_t tl, uint32_t tr, uint32_t bl, uint32_t br)
{
  NSUInteger w = b.width - 1, h = b.height - 1;
  return [b pixelAtX: 0 y: 0] == tl && [b pixelAtX: w y: 0] == tr
    && [b pixelAtX: 0 y: h] == bl && [b pixelAtX: w y: h] == br;
}

static BOOL near(double a, double b)
{
  return a > b - 0.0001 && a < b + 0.0001;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("settings")
    PLEdits *e = [PLEdits edits];
    PASS([e isOriginal] && [e propertyList] == nil, "no edits are the original");
    PLEdits *turned = [e editsByRotatingClockwise: YES];
    PASS(turned.quarterTurns == 1 && ![turned isOriginal], "a quarter turn clockwise");
    PASS([[turned editsByRotatingClockwise: NO] isOriginal], "and back again");
    PASS([[[[[e editsByRotatingClockwise: YES] editsByRotatingClockwise: YES] editsByRotatingClockwise: YES]
            editsByRotatingClockwise: YES] isOriginal], "four turns come round");
    PASS(e.quarterTurns == 0, "edits are not changed in place");

    PLEdits *cropped = [e editsWithCrop: NSMakeRect(0, 0, 0.5, 0.25)];
    PLEdits *cw = [cropped editsByRotatingClockwise: YES];
    PASS(near(NSMinX(cw.crop), 0.75) && near(NSMinY(cw.crop), 0) && near(NSWidth(cw.crop), 0.25)
         && near(NSHeight(cw.crop), 0.5), "the crop turns with the picture: the top left goes top right");
    PLEdits *ccw = [cropped editsByRotatingClockwise: NO];
    PASS(near(NSMinX(ccw.crop), 0) && near(NSMinY(ccw.crop), 0.5), "and bottom left the other way");

    PASS([e editsWithStraighten: 25].straighten == PLStraightenLimit, "straightening has a limit");
    PLEdits *crazy = [e editsWithCrop: NSMakeRect(-1, 0.5, 5, 5)];
    PASS(NSMinX(crazy.crop) == 0 && NSMaxY(crazy.crop) <= 1.0001, "a crop stays inside the picture");
    PASS([[e editsWithBrightness: 0.0001 contrast: 0 saturation: 0] isOriginal],
         "a slider left near the middle changes nothing");

    PLEdits *all = [[[[e editsByRotatingClockwise: NO] editsWithStraighten: -3.5]
                      editsWithCrop: NSMakeRect(0.1, 0.2, 0.5, 0.6)]
                     editsWithBrightness: 0.2 contrast: -0.3 saturation: 0.4];
    PLEdits *back = [PLEdits editsWithPropertyList: [all propertyList]];
    PASS([back isEqual: all], "edits are stored and read back");
    PASS(back.quarterTurns == 3 && near(back.straighten, -3.5) && near(back.saturation, 0.4), "every part of them");
    PASS([[PLEdits editsWithPropertyList: @"nonsense"] isOriginal], "anything else reads as no edits");

    NSSize s = [all outputSizeForSourceSize: NSMakeSize(4000, 3000)];
    PASS(s.width == 1500 && s.height == 2400, "the edited size: turned, then cropped");
  END_SET("settings")

  START_SET("camera orientation")
    PLBitmap *b = quad();
    PASS(PLBitmapOriented(b, 1) == b, "upright stays as it is");
    PASS(corners(PLBitmapOriented(b, 6), BLUE, RED, WHITE, GREEN), "6 turns a quarter clockwise");
    PASS(corners(PLBitmapOriented(b, 8), GREEN, WHITE, RED, BLUE), "8 anticlockwise");
    PASS(corners(PLBitmapOriented(b, 3), WHITE, BLUE, GREEN, RED), "3 upside down");
    PASS(corners(PLBitmapOriented(b, 2), GREEN, RED, WHITE, BLUE), "2 mirrored");
    PLBitmap *wide = [[[PLBitmap alloc] initWithWidth: 3 height: 1] autorelease];
    PLBitmap *tall = PLBitmapOriented(wide, 6);
    PASS(tall.width == 1 && tall.height == 3, "lying on its side swaps width and height");
  END_SET("camera orientation")

  START_SET("rendering")
    PLBitmap *b = quad();
    PLBitmap *same = PLBitmapRender(b, [PLEdits edits], 0);
    PASS(same.width == 2 && corners(same, RED, GREEN, BLUE, WHITE), "no edits draw the picture as it is");
    PLBitmap *cw = PLBitmapRender(b, [[PLEdits edits] editsByRotatingClockwise: YES], 0);
    PASS(corners(cw, BLUE, RED, WHITE, GREEN), "a turn clockwise");
    PLBitmap *ccw = PLBitmapRender(b, [[PLEdits edits] editsByRotatingClockwise: NO], 0);
    PASS(corners(ccw, GREEN, WHITE, RED, BLUE), "a turn anticlockwise");
    PLBitmap *crop = PLBitmapRender(b, [[PLEdits edits] editsWithCrop: NSMakeRect(0.5, 0, 0.5, 0.5)], 0);
    PASS(crop.width == 1 && crop.height == 1 && [crop pixelAtX: 0 y: 0] == GREEN, "a crop keeps its part");

    PLBitmap *big = [[[PLBitmap alloc] initWithWidth: 400 height: 200] autorelease];
    NSUInteger x, y;
    for (y = 0; y < 200; y++)
      {
        for (x = 0; x < 400; x++)
          {
            [big setPixel: x < 200 ? RED : BLUE atX: x y: y];
          }
      }
    PLBitmap *small = PLBitmapRender(big, [PLEdits edits], 100);
    PASS(small.width == 100 && small.height == 50, "made smaller to fit, keeping its shape");
    PASS([small pixelAtX: 10 y: 25] == RED && [small pixelAtX: 90 y: 25] == BLUE, "still red and blue");
    PLBitmap *straight = PLBitmapRender(big, [[PLEdits edits] editsWithStraighten: 5], 0);
    PASS(straight.width == 400 && straight.height == 200, "straightening keeps the size");
    PASS([straight pixelAtX: 0 y: 0] != 0 && ([straight pixelAtX: 0 y: 0] & 0xff) == 0xff,
         "and fills the corners");
    PASS(PLStraightenZoom(400, 200, 0) == 1 && PLStraightenZoom(400, 200, 5) > 1, "by enlarging");
    NSSize fit = PLFitSize(NSMakeSize(300, 100), 600);
    PASS(fit.width == 300 && fit.height == 100, "never made larger than it is");
  END_SET("rendering")

  START_SET("adjustments")
    PLBitmap *b = [[[PLBitmap alloc] initWithWidth: 1 height: 1] autorelease];
    [b setPixel: 0x804020FF atX: 0 y: 0];
    PLBitmapAdjust(b, 0.5, 0, 0);
    PASS(([b pixelAtX: 0 y: 0] >> 24) > 0x80, "brightness lightens");
    [b setPixel: 0x804020FF atX: 0 y: 0];
    PLBitmapAdjust(b, 0, 0, -1);
    uint32_t p = [b pixelAtX: 0 y: 0];
    PASS(((p >> 24) & 0xff) == ((p >> 16) & 0xff) && ((p >> 16) & 0xff) == ((p >> 8) & 0xff),
         "no saturation is gray");
    [b setPixel: 0xC04020FF atX: 0 y: 0];
    PLBitmapAdjust(b, 0, 1, 0);
    p = [b pixelAtX: 0 y: 0];
    PASS(((p >> 24) & 0xff) > 0xC0 && ((p >> 16) & 0xff) < 0x40, "contrast spreads light and dark");
    PASS((p & 0xff) == 0xff, "and keeps the alpha");
    PLBitmap *r = PLBitmapRender(quad(), [[PLEdits edits] editsWithBrightness: -1 contrast: 0 saturation: 0], 0);
    PASS(([r pixelAtX: 1 y: 1] >> 24) < 0xFF, "rendering applies them");
  END_SET("adjustments")

  [arp release];
  return 0;
}
