/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SPGridView.h"
#import "SPPane.h"
#import "SPCatalog.h"
#import "AppearanceMetrics.h"

static const CGFloat kItemWidth = 88.0;
/* Icon and room for a name on two lines, with a gap around each. */
static const CGFloat kItemHeight = 74.0;
static const CGFloat kIconSize = 32.0;
static const CGFloat kHeaderHeight = 18.0;
static const CGFloat kBandPadding = 4.0;

/* A button drawn as an icon over its name; a pane that cannot be used is
 * dimmed but can still be clicked to learn why. */
@interface SPPaneButton : NSButton
{
  SPPane *_pane;
}
- (id)initWithPane:(SPPane *)pane;
- (SPPane *)pane;
@end

@implementation SPPaneButton

- (id)initWithPane:(SPPane *)pane
{
  self = [super initWithFrame: NSMakeRect(0, 0, kItemWidth, kItemHeight)];
  if (self != nil)
    {
      _pane = [pane retain];
      [self setTitle: [pane label]];
      [self setBordered: NO];
    }
  return self;
}

- (void)dealloc
{
  [_pane release];
  [super dealloc];
}

- (SPPane *)pane
{
  return _pane;
}

- (void)drawRect:(NSRect)dirtyRect
{
  BOOL disabled = [_pane disabledReason] != nil;
  CGFloat fraction = disabled ? 0.35
    : ([[self cell] isHighlighted] ? 0.6 : 1.0);
  NSImage *icon = [[[_pane icon] copy] autorelease];
  NSMutableParagraphStyle *centered
    = [[[NSMutableParagraphStyle alloc] init] autorelease];
  NSRect iconRect;
  CGFloat top;

  /* Laid out from the top, whichever way the button's coordinates run. */
  top = [self isFlipped] ? 0 : NSHeight([self bounds]);
  iconRect = NSMakeRect(floor((kItemWidth - kIconSize) / 2),
    [self isFlipped] ? 4 : top - 4 - kIconSize, kIconSize, kIconSize);
  [icon setScalesWhenResized: YES];
  [icon setSize: iconRect.size];
  [icon drawInRect: iconRect
          fromRect: NSZeroRect
         operation: NSCompositeSourceOver
          fraction: fraction
    respectFlipped: YES
             hints: nil];

  [centered setAlignment: NSCenterTextAlignment];
  [[self title] drawInRect: [SPGridView labelRectFlipped: [self isFlipped]]
            withAttributes: [NSDictionary dictionaryWithObjectsAndKeys:
    METRICS_FONT_SYSTEM_REGULAR_11, NSFontAttributeName,
    disabled ? [NSColor disabledControlTextColor] : [NSColor controlTextColor],
    NSForegroundColorAttributeName,
    centered, NSParagraphStyleAttributeName, nil]];
}

@end

@implementation SPGridView

+ (NSSize)itemSize
{
  return NSMakeSize(kItemWidth, kItemHeight);
}

+ (NSRect)labelRectFlipped:(BOOL)flipped
{
  return NSMakeRect(1, flipped ? kIconSize + 8 : 2,
    kItemWidth - 2, kItemHeight - kIconSize - 10);
}

+ (CGFloat)dropForNames:(NSArray *)names
{
  NSDictionary *attributes = [NSDictionary
    dictionaryWithObject: METRICS_FONT_SYSTEM_REGULAR_11
                  forKey: NSFontAttributeName];
  CGFloat width = NSWidth([self labelRectFlipped: YES]);
  NSString *name;

  for (name in names)
    {
      if ([name sizeWithAttributes: attributes].width > width)
        {
          return 0;
        }
    }
  /* Half of the line left empty under every name of the row. */
  return floor([@"X" sizeWithAttributes: attributes].height / 2);
}

- (NSArray *)visiblePanes
{
  NSMutableArray *visible = [NSMutableArray array];
  NSArray *categories = SPOrderCategories([_panes valueForKey: @"category"]);
  NSString *category;

  for (category in categories)
    {
      SPPane *pane;

      for (pane in _panes)
        {
          if ([[pane category] isEqualToString: category]
            && SPLabelMatches([pane label], _search))
            {
              [visible addObject: pane];
            }
        }
    }
  return visible;
}

- (BOOL)isFlipped
{
  return YES;
}

/* Places the buttons; returns the height used. */
- (CGFloat)layoutPanes
{
  NSArray *visible = [self visiblePanes];
  NSUInteger perRow = floor((NSWidth([self bounds]) - 2 * METRICS_SPACE_16)
    / kItemWidth);
  NSString *category = nil;
  CGFloat y = 0;
  NSUInteger column = 0;
  CGFloat drop = 0;
  SPPane *pane;

  while ([[self subviews] count])
    {
      [[[self subviews] lastObject] removeFromSuperview];
    }
  for (pane in visible)
    {
      SPPaneButton *button;

      if (![[pane category] isEqualToString: category])
        {
          NSTextField *header;

          if (category != nil)
            {
              y += kItemHeight + kBandPadding;
            }
          category = [pane category];
          column = 0;
          y += kBandPadding;
          header = [[[NSTextField alloc] initWithFrame:
            NSMakeRect(METRICS_SPACE_16, y,
              NSWidth([self bounds]) - 2 * METRICS_SPACE_16, kHeaderHeight)]
            autorelease];
          [header setStringValue:
            [[NSBundle mainBundle] localizedStringForKey: category
                                                   value: category
                                                   table: nil]];
          [header setEditable: NO];
          [header setSelectable: NO];
          [header setBezeled: NO];
          [header setDrawsBackground: NO];
          [header setFont: METRICS_FONT_SYSTEM_BOLD_13];
          [self addSubview: header];
          y += kHeaderHeight;
        }
      else if (column == perRow)
        {
          column = 0;
          y += kItemHeight;
        }
      if (column == 0)
        {
          NSMutableArray *names = [NSMutableArray array];
          NSUInteger i = [visible indexOfObjectIdenticalTo: pane];

          while (i < [visible count] && [names count] < perRow
            && [[[visible objectAtIndex: i] category]
                 isEqualToString: category])
            {
              [names addObject: [[visible objectAtIndex: i++] label]];
            }
          drop = [SPGridView dropForNames: names];
        }
      button = [[[SPPaneButton alloc] initWithPane: pane] autorelease];
      [button setFrameOrigin:
        NSMakePoint(METRICS_SPACE_16 + column * kItemWidth, y + drop)];
      [button setTarget: self];
      [button setAction: @selector(choose:)];
      [self addSubview: button];
      column++;
    }
  [self setNeedsDisplay: YES];
  return category == nil ? 0 : y + kItemHeight + kBandPadding;
}

- (id)initWithWidth:(CGFloat)width
              panes:(NSArray *)panes
             target:(id <SPGridViewTarget>)target
{
  self = [super initWithFrame: NSMakeRect(0, 0, width, 0)];
  if (self != nil)
    {
      _panes = [panes retain];
      _target = target;
      [self setFrameSize: NSMakeSize(width, [self layoutPanes])];
    }
  return self;
}

- (void)dealloc
{
  [_panes release];
  [_search release];
  [super dealloc];
}

- (void)setSearch:(NSString *)search
{
  if (![search isEqualToString: _search])
    {
      ASSIGNCOPY(_search, search);
      [self layoutPanes];
    }
}

- (void)choose:(SPPaneButton *)sender
{
  [_target gridChosePane: [sender pane]];
}

- (void)drawRect:(NSRect)dirtyRect
{
  NSView *view;
  NSMutableArray *headers = [NSMutableArray array];
  NSUInteger i;

  for (view in [self subviews])
    {
      if ([view isKindOfClass: [NSTextField class]])
        {
          [headers addObject: view];
        }
    }
  /* Every second category sits on a slightly darker band. */
  for (i = 1; i < [headers count]; i += 2)
    {
      CGFloat top = NSMinY([[headers objectAtIndex: i] frame]) - kBandPadding;
      CGFloat bottom = i + 1 < [headers count]
        ? NSMinY([[headers objectAtIndex: i + 1] frame]) - kBandPadding
        : NSHeight([self bounds]);

      [[NSColor colorWithCalibratedWhite: 0.0 alpha: 0.04] set];
      NSRectFillUsingOperation(
        NSMakeRect(0, top, NSWidth([self bounds]), bottom - top),
        NSCompositeSourceOver);
    }
}

@end
