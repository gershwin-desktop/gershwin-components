/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentCell.h"
#import "TorrentFormat.h"
#import "TorrentIcons.h"
#import "TorrentItem.h"
#import "TorrentText.h"

static const CGFloat kMargin = 6;
static const CGFloat kIconSize = 32;
static const CGFloat kSmallIconSize = 16;
static const CGFloat kBarHeight = 11;
static const CGFloat kCompactBarWidth = 110;

@implementation TorrentCell

+ (CGFloat)rowHeightCompact: (BOOL)compact
{
  return compact ? 22 : 68;
}

- (id)copyWithZone: (NSZone *)zone
{
  TorrentCell *copy = [super copyWithZone: zone];

  /* NSCell copies the object's bits, so the copy holds the torrent without
   * owning it. Clear the pointer without releasing, then take a reference of
   * its own. */
  memset((void *)&copy->_item, 0, sizeof(copy->_item));
  copy.item = _item;
  return copy;
}

static void DrawText(NSString *text, NSRect rect, NSFont *font, NSColor *color, NSTextAlignment alignment)
{
  NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];

  [style setLineBreakMode: NSLineBreakByTruncatingMiddle];
  [style setAlignment: alignment];
  [text drawInRect: rect
    withAttributes: @{ NSFontAttributeName: font,
                       NSForegroundColorAttributeName: color,
                       NSParagraphStyleAttributeName: style }];
}

- (NSColor *)barColor
{
  if ([_item isPaused] || [_item isQueued])
    {
      return [NSColor colorWithCalibratedWhite: 0.65 alpha: 1];
    }
  if ([_item isSeeding])
    {
      return [NSColor colorWithCalibratedRed: 0.3 green: 0.68 blue: 0.3 alpha: 1];
    }
  return [NSColor colorWithCalibratedRed: 0.24 green: 0.52 blue: 0.86 alpha: 1];
}

- (double)barFraction
{
  if ([_item isVerifying])
    {
      return _item.recheckProgress;
    }
  if ([_item isSeeding] && _item.seedRatioLimit >= 0)
    {
      double goal = _item.seedRatioLimit;
      double ratio = _item.ratio == -2 ? goal : _item.ratio;
      return goal > 0 ? MIN(MAX(ratio / goal, 0), 1) : 1;
    }
  return _item.hasMetadata ? _item.percentDone : _item.metadataPercentDone;
}

- (void)drawBar: (NSRect)rect
{
  [[NSColor colorWithCalibratedWhite: 0.87 alpha: 1] set];
  NSRectFill(rect);
  NSRect done = rect;
  done.size.width = floor(NSWidth(rect) * MIN(MAX([self barFraction], 0), 1));
  [[self barColor] set];
  NSRectFill(done);
  [[NSColor colorWithCalibratedWhite: 0.55 alpha: 1] set];
  NSFrameRect(rect);
}

- (NSImage *)iconOfSize: (CGFloat)size
{
  NSImage *image = _item.isFolder
    ? [TorrentIcons folderImageWithSize: size]
    : [TorrentIcons imageForGlyph: TorrentGlyphFile size: size];

  if (![_item hasError])
    {
      return image;
    }
  NSImage *badged = [[NSImage alloc] initWithSize: NSMakeSize(size, size)];
  [badged lockFocus];
  [image compositeToPoint: NSZeroPoint operation: NSCompositeSourceOver];
  [[TorrentIcons imageNamed: @"warning" size: size / 2]
    compositeToPoint: NSMakePoint(size / 2, 0) operation: NSCompositeSourceOver];
  [badged unlockFocus];
  return badged;
}

- (void)drawWithFrame: (NSRect)frame inView: (NSView *)view
{
  [self drawInteriorWithFrame: frame inView: view];
}

- (void)drawInteriorWithFrame: (NSRect)frame inView: (NSView *)view
{
  if (_item == nil)
    {
      return;
    }
  /* The theme's selection is blue only where the keyboard goes; elsewhere it
   * is pale, and white text would vanish in it. */
  NSWindow *window = [view window];
  BOOL selected = [self isHighlighted] && [window isKeyWindow] && [window firstResponder] == view;
  BOOL paused = [_item isPaused];
  /* The theme names no white text for its blue selection. */
  NSColor *plain = selected ? [NSColor whiteColor]
    : (paused ? [NSColor disabledControlTextColor] : [NSColor controlTextColor]);
  NSColor *status = ([_item hasError] && !selected) ? [NSColor redColor] : plain;
  BOOL flipped = [view isFlipped];
  CGFloat iconSize = _compact ? kSmallIconSize : kIconSize;

  NSRect iconRect = NSMakeRect(NSMinX(frame) + kMargin, NSMidY(frame) - iconSize / 2, iconSize, iconSize);
  [[self iconOfSize: iconSize] drawInRect: iconRect
                                 fromRect: NSZeroRect
                                operation: NSCompositeSourceOver
                                 fraction: paused ? 0.6 : 1.0
                           respectFlipped: flipped
                                    hints: nil];

  CGFloat x = NSMaxX(iconRect) + kMargin;
  CGFloat width = NSMaxX(frame) - x - kMargin;
  NSFont *name = [NSFont boldSystemFontOfSize: [NSFont systemFontSize]];
  NSFont *small = [NSFont systemFontOfSize: [NSFont smallSystemFontSize]];

  if (_compact)
    {
      CGFloat statusWidth = MIN(width * 0.45, 260);
      NSRect bar = NSMakeRect(NSMaxX(frame) - kMargin - kCompactBarWidth, NSMidY(frame) - kBarHeight / 2,
                              kCompactBarWidth, kBarHeight);
      NSRect line = NSMakeRect(x, NSMidY(frame) - 8, width - statusWidth - kCompactBarWidth - 2 * kMargin, 16);

      DrawText(_item.name, line, [NSFont systemFontOfSize: [NSFont systemFontSize]], plain, NSTextAlignmentLeft);
      DrawText([TorrentText shortStatusText: _item],
               NSMakeRect(NSMinX(bar) - statusWidth - kMargin, NSMidY(frame) - 7, statusWidth, 14),
               small, status, NSTextAlignmentRight);
      [self drawBar: bar];
      DrawText([NSString stringWithFormat: @"%@%%", [TorrentFormat percentString: [self barFraction] * 100.0]],
               NSMakeRect(NSMinX(bar), NSMidY(frame) - 7, NSWidth(bar), 14), small,
               [NSColor blackColor], NSTextAlignmentCenter);
      return;
    }

  /* The list is a flipped view, so rows are laid out from their top. */
  CGFloat y = NSMinY(frame) + 5;
  DrawText(_item.name, NSMakeRect(x, y, width, 17), name, plain, NSTextAlignmentLeft);
  y += 18;
  DrawText([TorrentText progressText: _item], NSMakeRect(x, y, width, 14), small, plain, NSTextAlignmentLeft);
  y += 16;
  [self drawBar: NSMakeRect(x, y, width, kBarHeight)];
  y += kBarHeight + 2;
  DrawText([TorrentText statusText: _item], NSMakeRect(x, y, width, 14), small, status, NSTextAlignmentLeft);
}

@end
