/* t_ListCell.m - ObjectTesting coverage for the list cell: it draws any
   object that adopts BWListEntry, with or without a description.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "BWListCell.h"
#import "BWListEntry.h"

@interface TestEntry : NSObject <BWListEntry>
@property (copy) NSString *name;
@property (copy) NSString *desc;
@end

@implementation TestEntry
- (void)dealloc
{
  [_name release];
  [_desc release];
  [super dealloc];
}
@end

@interface TestIconEntry : TestEntry
@property (retain) NSImage *icon;
@end

@implementation TestIconEntry
- (void)dealloc
{
  [_icon release];
  [super dealloc];
}
@end

static NSImage *blackSquare(void)
{
  NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(32, 32)] autorelease];
  [image lockFocus];
  [[NSColor blackColor] set];
  NSRectFill(NSMakeRect(0, 0, 32, 32));
  [image unlockFocus];
  return image;
}

/* A white 200 x 36 image on which the cell drew VALUE. */
static NSBitmapImageRep *drawnCell(id value)
{
  NSRect frame = NSMakeRect(0, 0, 200, 36);
  NSWindow *window = [[[NSWindow alloc] initWithContentRect: frame
                                                  styleMask: NSBorderlessWindowMask
                                                    backing: NSBackingStoreBuffered
                                                      defer: NO] autorelease];
  BWListCell *cell = [[[BWListCell alloc] initTextCell: @""] autorelease];
  NSView *view = [window contentView];
  NSBitmapImageRep *rep;

  [window setReleasedWhenClosed: NO];
  [cell setObjectValue: value];
  [cell setTextColor: [NSColor blackColor]];
  [view lockFocus];
  [[NSColor whiteColor] set];
  NSRectFill(frame);
  [cell drawInteriorWithFrame: frame inView: view];
  rep = [[[NSBitmapImageRep alloc] initWithFocusedViewRect: frame] autorelease];
  [view unlockFocus];
  return rep;
}

static BOOL isInk(NSBitmapImageRep *rep, NSInteger x, NSInteger y)
{
  NSColor *color = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSDeviceRGBColorSpace];
  return [color redComponent] < 0.7;
}

/* Where there is ink: bit 0 for the upper half, bit 1 for the lower half. */
static int inkedHalves(id value)
{
  NSBitmapImageRep *rep = drawnCell(value);
  int halves = 0;
  NSInteger x, y;

  for (y = 0; y < [rep pixelsHigh]; y++)
    {
      for (x = 0; x < [rep pixelsWide]; x++)
        {
          if (isInk(rep, x, y))
            {
              halves |= (y < [rep pixelsHigh] / 2) ? 1 : 2;
            }
        }
    }
  return halves;
}

/* How many rows of pixels have ink at the right end of the text. */
static int inkedRowsAtEnd(id value)
{
  NSBitmapImageRep *rep = drawnCell(value);
  int rows = 0;
  NSInteger x, y;

  for (y = 0; y < [rep pixelsHigh]; y++)
    {
      BOOL inked = NO;
      for (x = 187; x < 200; x++)
        {
          inked = inked || isInk(rep, x, y);
        }
      rows += inked;
    }
  return rows;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  [NSApplication sharedApplication];

  START_SET("list cell")
    TestEntry *entry = [[TestEntry new] autorelease];
    PASS(inkedHalves(entry) == 0, "an entry without texts draws nothing")
    entry.name = @"HHHHHHHH";
    entry.desc = @"HHHHHHHHHHHH";
    PASS(inkedHalves(entry) == 3, "the name and the description are drawn in two lines")
    entry.name = nil;
    PASS(inkedHalves(entry) == 2, "the description is the lower line")
    entry.desc = nil;
    entry.name = [@"" stringByPaddingToLength: 60 withString: @"H" startingAtIndex: 0];
    PASS(inkedRowsAtEnd(entry) > 0 && inkedRowsAtEnd(entry) <= 4,
         "a text that is too long ends with dots, not with a letter cut off")
    PASS(inkedHalves(@"HHHHHHHH") != 0, "a plain string is drawn like in any cell")
  END_SET("list cell")

  START_SET("list cell with an icon")
    TestIconEntry *entry = [[TestIconEntry new] autorelease];
    PASS(!isInk(drawnCell(entry), 18, 18), "an icon that has not arrived draws nothing")
    entry.icon = blackSquare();
    PASS(isInk(drawnCell(entry), 18, 18), "the icon is drawn at the left")
    entry.icon = nil;
    entry.name = @"HHHHHHHH";
    NSBitmapImageRep *rep = drawnCell(entry);
    NSInteger x, y;
    BOOL leftInk = NO;
    for (x = 0; x < 36; x++)
      {
        for (y = 0; y < [rep pixelsHigh]; y++)
          {
            leftInk = leftInk || isInk(rep, x, y);
          }
      }
    PASS(!leftInk, "the text leaves room for an icon that may still arrive")
  END_SET("list cell with an icon")

  [pool release];
  return 0;
}
