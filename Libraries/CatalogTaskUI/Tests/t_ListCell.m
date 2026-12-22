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

/* The rows of a white 200 x 36 image that got ink when the cell drew VALUE:
   bit 0 for the upper half, bit 1 for the lower half. */
static int inkedHalves(id value)
{
  NSRect frame = NSMakeRect(0, 0, 200, 36);
  NSWindow *window = [[[NSWindow alloc] initWithContentRect: frame
                                                  styleMask: NSBorderlessWindowMask
                                                    backing: NSBackingStoreBuffered
                                                      defer: NO] autorelease];
  BWListCell *cell = [[[BWListCell alloc] initTextCell: @""] autorelease];
  NSView *view = [window contentView];
  NSBitmapImageRep *rep;
  int halves = 0;
  NSInteger x, y;

  [window setReleasedWhenClosed: NO];
  [cell setObjectValue: value];
  [cell setTextColor: [NSColor blackColor]];
  [view lockFocus];
  [[NSColor whiteColor] set];
  NSRectFill(frame);
  [cell drawInteriorWithFrame: frame inView: view];
  rep = [[[NSBitmapImageRep alloc] initWithFocusedViewRect: frame] autorelease];
  [view unlockFocus];
  for (y = 0; y < [rep pixelsHigh]; y++)
    {
      for (x = 0; x < [rep pixelsWide]; x++)
        {
          NSColor *color = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSDeviceRGBColorSpace];
          if ([color redComponent] < 0.7)
            {
              halves |= (y < [rep pixelsHigh] / 2) ? 1 : 2;
            }
        }
    }
  return halves;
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
    PASS(inkedHalves(@"HHHHHHHH") != 0, "a plain string is drawn like in any cell")
  END_SET("list cell")

  [pool release];
  return 0;
}
