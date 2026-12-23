/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AGSourceMarkView.h"

static const CGFloat AGMarkFontSize = 9.0;
static const CGFloat AGMarkSidePadding = 5.0;
static const CGFloat AGMarkEdgePadding = 1.0;

static NSDictionary *AGMarkAttributes(void)
{
  static NSDictionary *attributes = nil;
  if (attributes == nil)
    {
      attributes = @{ NSFontAttributeName : [NSFont systemFontOfSize:AGMarkFontSize],
                      NSForegroundColorAttributeName : [NSColor disabledControlTextColor] };
    }
  return attributes;
}

@implementation AGSourceMarkView
{
  NSString *_mark;
}

- (instancetype)initWithMark:(NSString *)mark
{
  NSSize size = [AGSourceMarkView sizeForMark:mark];
  self = [super initWithFrame:NSMakeRect(0.0, 0.0, size.width, size.height)];
  if (self != nil)
    {
      _mark = [mark copy];
    }
  return self;
}

/* For tools that read the widget tree. */
- (NSString *)title
{
  return _mark;
}

+ (NSSize)sizeForMark:(NSString *)mark
{
  if (mark == nil)
    {
      return NSZeroSize;
    }
  NSSize text = [mark sizeWithAttributes:AGMarkAttributes()];
  return NSMakeSize(ceil(text.width) + 2.0 * AGMarkSidePadding,
                    ceil(text.height) + 2.0 * AGMarkEdgePadding);
}

+ (void)drawMark:(NSString *)mark inRect:(NSRect)rect
{
  CGFloat radius = NSHeight(rect) / 2.0 - 0.5;
  NSBezierPath *frame = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(rect, 0.5, 0.5)
                                                        xRadius:radius
                                                        yRadius:radius];
  [[NSColor disabledControlTextColor] setStroke];
  [frame setLineWidth:1.0];
  [frame stroke];
  [mark drawInRect:NSInsetRect(rect, AGMarkSidePadding, AGMarkEdgePadding)
      withAttributes:AGMarkAttributes()];
}

- (void)drawRect:(NSRect)dirtyRect
{
  (void)dirtyRect;
  [AGSourceMarkView drawMark:_mark inRect:[self bounds]];
}

@end
