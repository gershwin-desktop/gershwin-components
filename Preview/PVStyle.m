/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PVStyle.h"
#import <GNUstepGUI/GSTheme.h>

/* A color the theme names, else the standard one. */
static NSColor *
PVThemeColor (NSString *name, NSColor *fallback)
{
  NSColor *c = [[GSTheme theme] colorNamed: name state: GSThemeNormalState];

  return c != nil ? c : fallback;
}

@implementation PVStyle

/* The status bar takes the theme's toolbar background, so it reads as
   part of the window and not of the document. */
+ (NSColor *) bar { return [[GSTheme theme] toolbarBackgroundColor]; }
+ (NSColor *) sidebar { return [NSColor controlBackgroundColor]; }
+ (NSColor *) backdrop { return [NSColor grayColor]; }
+ (NSColor *) line { return [NSColor controlShadowColor]; }
+ (NSColor *) text { return [NSColor controlTextColor]; }
+ (NSColor *) dim { return [NSColor darkGrayColor]; }
+ (NSColor *) faint { return [NSColor disabledControlTextColor]; }

/* The names the theme's tables use, so a chosen row here looks like one
   in every list. */
+ (NSColor *) selectionActive: (BOOL)active
{
  if (active)
    {
      return PVThemeColor (@"highlightedTableRowBackgroundColor",
                           [NSColor alternateSelectedControlColor]);
    }
  return PVThemeColor (@"inactiveHighlightedTableRowBackgroundColor",
                       [NSColor secondarySelectedControlColor]);
}

+ (NSColor *) selectedTextActive: (BOOL)active
{
  if (active)
    {
      return PVThemeColor (@"highlightedTableRowTextColor",
                           [NSColor alternateSelectedControlTextColor]);
    }
  return [self text];
}

/* Laid over the page's picture, so the text under it stays readable. */
+ (NSColor *) textSelection
{
  return [[NSColor selectedTextBackgroundColor] colorWithAlphaComponent: 0.5];
}

+ (NSColor *) match: (BOOL)current
{
  return current ? [[NSColor orangeColor] colorWithAlphaComponent: 0.55]
    : [[NSColor yellowColor] colorWithAlphaComponent: 0.45];
}

/* ---- images ---- */

/* The shapes, solid as classic toolbar glyphs are, on a 16 x 16 grid
   with y going up. */
static NSBezierPath *
PVIconPath (PVIcon icon)
{
  NSBezierPath *p = [NSBezierPath bezierPath];

  switch (icon)
    {
    case PVIconSidebar:
      /* A window with its drawer filled in. */
      [p setWindingRule: NSEvenOddWindingRule];
      [p appendBezierPathWithRect: NSMakeRect (1, 2, 14, 12)];
      [p appendBezierPathWithRect: NSMakeRect (6, 3, 8, 10)];
      break;
    case PVIconRotate:
      {
        /* Three quarters of a circle, counterclockwise from the left
           round to the top, where the head points on to the left. */
        NSBezierPath *arc = [NSBezierPath bezierPath];

        [arc appendBezierPathWithArcWithCenter: NSMakePoint (8, 7.5)
                                        radius: 5
                                    startAngle: 180 endAngle: 450
                                     clockwise: NO];
        [arc setLineWidth: 2];
        p = arc;
        break;
      }
    case PVIconSlideshow:
      /* A screen on its stand, a play mark on it. */
      [p setWindingRule: NSEvenOddWindingRule];
      [p appendBezierPathWithRect: NSMakeRect (1, 4, 14, 10)];
      [p appendBezierPathWithRect: NSMakeRect (2, 5, 12, 8)];
      [p moveToPoint: NSMakePoint (6.5, 6.5)];
      [p lineToPoint: NSMakePoint (11, 9)];
      [p lineToPoint: NSMakePoint (6.5, 11.5)];
      [p closePath];
      [p appendBezierPathWithRect: NSMakeRect (7, 2, 2, 2)];
      [p appendBezierPathWithRect: NSMakeRect (4, 1, 8, 1)];
      break;
    case PVIconExport:
      /* An arrow out of a tray. */
      [p moveToPoint: NSMakePoint (8, 15)];
      [p lineToPoint: NSMakePoint (12.5, 10.5)];
      [p lineToPoint: NSMakePoint (9.5, 10.5)];
      [p lineToPoint: NSMakePoint (9.5, 6)];
      [p lineToPoint: NSMakePoint (6.5, 6)];
      [p lineToPoint: NSMakePoint (6.5, 10.5)];
      [p lineToPoint: NSMakePoint (3.5, 10.5)];
      [p closePath];
      [p moveToPoint: NSMakePoint (1, 8)];
      [p lineToPoint: NSMakePoint (3, 8)];
      [p lineToPoint: NSMakePoint (3, 3)];
      [p lineToPoint: NSMakePoint (13, 3)];
      [p lineToPoint: NSMakePoint (13, 8)];
      [p lineToPoint: NSMakePoint (15, 8)];
      [p lineToPoint: NSMakePoint (15, 1)];
      [p lineToPoint: NSMakePoint (1, 1)];
      [p closePath];
      break;
    case PVIconInfo:
      /* A solid disc with the i cut out of it. */
      [p setWindingRule: NSEvenOddWindingRule];
      [p appendBezierPathWithOvalInRect: NSMakeRect (1, 1, 14, 14)];
      [p appendBezierPathWithOvalInRect: NSMakeRect (6.75, 10, 2.5, 2.5)];
      [p appendBezierPathWithRect: NSMakeRect (6.75, 3.5, 2.5, 5.5)];
      break;
    case PVIconZoomOut:
      [p appendBezierPathWithRect: NSMakeRect (3, 7, 10, 2)];
      break;
    case PVIconZoomIn:
      [p appendBezierPathWithRect: NSMakeRect (3, 7, 10, 2)];
      [p appendBezierPathWithRect: NSMakeRect (7, 3, 2, 10)];
      break;
    case PVIconPrevious:
      /* Up: the match before */
      [p moveToPoint: NSMakePoint (8, 12)];
      [p lineToPoint: NSMakePoint (13, 5)];
      [p lineToPoint: NSMakePoint (3, 5)];
      [p closePath];
      break;
    case PVIconNext:
      [p moveToPoint: NSMakePoint (8, 4)];
      [p lineToPoint: NSMakePoint (13, 11)];
      [p lineToPoint: NSMakePoint (3, 11)];
      [p closePath];
      break;
    }
  return p;
}

+ (NSImage *) icon: (PVIcon)icon
{
  NSImage *image = [[NSImage alloc] initWithSize: NSMakeSize (16, 16)];
  NSBezierPath *p = PVIconPath (icon);

  [image lockFocus];
  [[self text] set];
  if (icon == PVIconRotate)
    {
      NSBezierPath *head = [NSBezierPath bezierPath];

      /* The arc is stroked; its head sits where it starts, at the top,
         pointing left. */
      [p stroke];
      [head moveToPoint: NSMakePoint (4.5, 12.5)];
      [head lineToPoint: NSMakePoint (9, 16)];
      [head lineToPoint: NSMakePoint (9, 9)];
      [head closePath];
      [head fill];
    }
  else
    {
      [p fill];
    }
  [image unlockFocus];
  return image;
}

/* ---- text ---- */

+ (void) drawText: (NSString *)s at: (NSPoint)point font: (NSFont *)font
            color: (NSColor *)color
{
  NSDictionary *a = [NSDictionary dictionaryWithObjectsAndKeys:
                                    font, NSFontAttributeName,
                                  color, NSForegroundColorAttributeName,
                                  nil];

  [s drawAtPoint: point withAttributes: a];
}

+ (NSSize) sizeOfText: (NSString *)s font: (NSFont *)font
{
  return [s sizeWithAttributes:
              [NSDictionary dictionaryWithObject: font
                                          forKey: NSFontAttributeName]];
}

+ (NSString *) text: (NSString *)s fitting: (CGFloat)width
               font: (NSFont *)font
{
  NSUInteger n;

  if ([self sizeOfText: s font: font].width <= width)
    return s;
  for (n = [s length]; n > 1; n--)
    {
      NSString *t = [[s substringToIndex: n - 1]
                      stringByAppendingString: @"…"];

      if ([self sizeOfText: t font: font].width <= width)
        return t;
    }
  return @"…";
}

+ (void) drawImage: (NSImage *)image inRect: (NSRect)rect
{
  NSAffineTransform *t = [NSAffineTransform transform];

  /* GNUstep draws an image upside down in a flipped view: flip it back
     around the rectangle. */
  [NSGraphicsContext saveGraphicsState];
  [t translateXBy: NSMinX (rect) yBy: NSMaxY (rect)];
  [t scaleXBy: 1 yBy: -1];
  [t concat];
  [image drawInRect: NSMakeRect (0, 0, rect.size.width, rect.size.height)
           fromRect: NSZeroRect operation: NSCompositeSourceOver
           fraction: 1.0];
  [NSGraphicsContext restoreGraphicsState];
}

+ (NSString *) sizeString: (long long)bytes
{
  if (bytes <= 0)
    return @"Zero KB";
  if (bytes < 1000 * 1000)
    return [NSString stringWithFormat: @"%lld KB",
                     (bytes + 999) / 1000];
  if (bytes < 1000LL * 1000 * 1000)
    return [NSString stringWithFormat: @"%.1f MB", bytes / 1e6];
  return [NSString stringWithFormat: @"%.2f GB", bytes / 1e9];
}

@end

@implementation PVStyle (Layout)

+ (CGFloat) lineHeight: (NSFont *)font
{
  return ceil ([font defaultLineHeightForFont]);
}

+ (CGFloat) widthOfWidest: (NSArray *)strings font: (NSFont *)font
{
  CGFloat w = 0;

  for (NSString *s in strings)
    {
      w = MAX (w, ceil ([self sizeOfText: s font: font].width));
    }
  return w;
}

+ (NSTextField *) label: (NSString *)s font: (NSFont *)font
                  color: (NSColor *)color
              alignment: (NSTextAlignment)alignment
{
  NSTextField *t = [[NSTextField alloc] initWithFrame: NSZeroRect];

  [t setStringValue: s != nil ? s : @""];
  [t setEditable: NO];
  [t setSelectable: NO];
  [t setBordered: NO];
  [t setBezeled: NO];
  [t setDrawsBackground: NO];
  [t setFont: font];
  [t setTextColor: color];
  [t setAlignment: alignment];
  return t;
}

+ (NSButton *) pushButton: (NSString *)title target: (id)target
                   action: (SEL)action key: (NSString *)key
{
  NSButton *b = [[NSButton alloc] initWithFrame: NSZeroRect];

  [b setBezelStyle: NSRoundedBezelStyle];
  [b setFont: METRICS_FONT_SYSTEM_REGULAR_13];
  [b setTitle: title];
  [b setTarget: target];
  [b setAction: action];
  if (key != nil)
    {
      [b setKeyEquivalent: key];
    }
  [b sizeToFit];
  [b setFrameSize: NSMakeSize (MAX (METRICS_BUTTON_MIN_WIDTH,
                                    [b frame].size.width),
                               METRICS_BUTTON_HEIGHT)];
  return b;
}

+ (void) placeButtons: (NSArray *)buttons inView: (NSView *)view
{
  CGFloat x = NSMaxX ([view bounds]) - METRICS_CONTENT_SIDE_MARGIN;

  for (NSButton *b in buttons)
    {
      x -= [b frame].size.width;
      [b setFrameOrigin: NSMakePoint (x, METRICS_CONTENT_BOTTOM_MARGIN)];
      [b setAutoresizingMask: NSViewMinXMargin | NSViewMaxYMargin];
      [view addSubview: b];
      x -= METRICS_BUTTON_HORIZ_INTERSPACE;
    }
}

+ (CGFloat) widthOfButtons: (NSArray *)buttons
{
  CGFloat w = 2 * METRICS_CONTENT_SIDE_MARGIN;

  for (NSButton *b in buttons)
    {
      w += [b frame].size.width;
    }
  if ([buttons count] > 1)
    {
      w += ([buttons count] - 1) * METRICS_BUTTON_HORIZ_INTERSPACE;
    }
  return w;
}

@end
