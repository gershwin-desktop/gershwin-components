/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BookshelfView.h"
#include <math.h>

// One shelf row: room above the tallest cover, the covers, the board they
// stand on and the title and author under it
static const CGFloat kRowTopSpace = 28.0;
static const CGFloat kCoverMaxWidth = 104.0;
static const CGFloat kCoverMaxHeight = 150.0;
static const CGFloat kBoardTop = 7.0;      // the board's upper surface
static const CGFloat kBoardFront = 13.0;   // its front edge
static const CGFloat kCaptionHeight = 40.0;
static const CGFloat kShelfHeight = kRowTopSpace + kCoverMaxHeight + kBoardTop + kBoardFront + kCaptionHeight;
// Each book gets a column this wide; the columns are centered in the view
static const CGFloat kColumnWidth = 136.0;
static const CGFloat kSideInset = 20.0;
// Covers sit this far into the board's upper surface
static const CGFloat kStandDepth = 4.0;

@interface BookshelfView ()
{
  NSMutableArray<NSValue *> *_bookRects;
  NSMutableDictionary<NSString *, NSImage *> *_covers;
  NSTimeInterval _lastClickTime;
  NSInteger _lastClickIndex;
}
@end

// Asked of the object rather than its class, so the view needs nothing
// beyond the books it is given (the layout tests give it placeholders)
static BOOL IsBook(id object)
{
  return [object respondsToSelector:@selector(displayTitle)]
         && [object respondsToSelector:@selector(coverPath)];
}

@implementation BookshelfView

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self)
    {
      _bookRects = [NSMutableArray array];
      _covers = [NSMutableDictionary dictionary];
      _selectedIndex = -1;
      [self registerForDraggedTypes:@[ NSFilenamesPboardType ]];
    }
  return self;
}

- (void)setBooks:(NSArray<LibraryBook *> *)books
{
  _books = [books copy];
  [self reloadData];
}

- (void)reloadData
{
  // A book may have got its cover since: look again when it is drawn
  [_covers removeAllObjects];
  [self layoutBooks];
  [self setNeedsDisplay:YES];
}

+ (CGFloat)shelfHeight
{
  return kShelfHeight;
}

+ (NSInteger)booksPerRowForWidth:(CGFloat)w
{
  return MAX(1, (NSInteger)floor((w - 2.0 * kSideInset) / kColumnWidth));
}

+ (CGFloat)contentHeightForCount:(NSInteger)count width:(CGFloat)w
{
  NSInteger perRow = [self booksPerRowForWidth:w];
  NSInteger rows = MAX(1, (count + perRow - 1) / perRow);
  return (CGFloat)rows * kShelfHeight;
}

// Where row r's board starts (its upper surface), in the flipped view
static CGFloat BoardY(NSInteger row)
{
  return (CGFloat)row * kShelfHeight + kRowTopSpace + kCoverMaxHeight;
}

// WHY a pure function of count and width: the rects must not depend on the
// current frame height or on earlier layouts, or live resizing would move
// the books by the amount the visible height changes.  Each rect is the
// largest cover a book can have; the cover itself is fitted into it.
+ (NSArray<NSValue *> *)bookFramesForCount:(NSInteger)count width:(CGFloat)w
{
  NSInteger perRow = [self booksPerRowForWidth:w];
  CGFloat left = floor((w - (CGFloat)perRow * kColumnWidth) / 2.0);
  NSMutableArray *rects = [NSMutableArray arrayWithCapacity:count];
  for (NSInteger i = 0; i < count; i++)
    {
      NSInteger row = i / perRow;
      NSInteger col = i % perRow;
      CGFloat x = left + (CGFloat)col * kColumnWidth + (kColumnWidth - kCoverMaxWidth) / 2.0;
      CGFloat bottom = BoardY(row) + kStandDepth;
      [rects addObject:[NSValue valueWithRect:
          NSMakeRect(x, bottom - kCoverMaxHeight, kCoverMaxWidth, kCoverMaxHeight)]];
    }
  return rects;
}

// WHY flipped: the scroll view rounds a bottom-up document's origin to whole
// window units while the visible height is fractional (GSScaleFactor 1.2),
// so content placed relative to the top jittered during live resize. A
// flipped view keeps the origin at 0 and the first shelf at the top.
- (BOOL)isFlipped
{
  return YES;
}

- (void)setFrameSize:(NSSize)size
{
  CGFloat oldW = [self frame].size.width;
  [super setFrameSize:size];
  // Height-only changes (the clip view resizing us) leave the layout alone.
  if (size.width != oldW)
    {
      [self layoutBooks];
    }
}

- (void)layoutBooks
{
  NSRect b = [self bounds];
  NSInteger count = [_books count];
  [_bookRects setArray:[[self class] bookFramesForCount:count width:b.size.width]];

  // Fill the visible area so the wood has no gap below the last shelf; the
  // document never shrinks below its shelves.
  CGFloat totalH = [[self class] contentHeightForCount:count width:b.size.width];
  CGFloat visibleH = [self enclosingScrollView]
      ? [[self enclosingScrollView] contentSize].height : 0.0;
  CGFloat h = MAX(totalH, visibleH);
  if (h != b.size.height)
    {
      [super setFrameSize:NSMakeSize(b.size.width, h)];
    }
}

- (NSRect)rectForBookAtIndex:(NSInteger)index
{
  if (index < 0 || index >= (NSInteger)[_bookRects count])
    {
      return NSZeroRect;
    }
  return [self coverRectForBookAtIndex:index];
}

#pragma mark - Covers

// The book's own cover, scaled down once to what the shelf draws (twice
// that, for sharp scaled screens), and nil while it has none
- (NSImage *)coverForBook:(LibraryBook *)book
{
  NSString *path = IsBook(book) ? book.coverPath : nil;
  if ([path length] == 0)
    {
      return nil;
    }
  NSImage *cached = _covers[path];
  if (cached != nil)
    {
      return [cached isValid] && [cached size].width > 0 ? cached : nil;
    }
  NSImage *full = [[NSImage alloc] initWithContentsOfFile:path];
  NSImage *thumb = nil;
  if (full != nil && [full size].width > 0 && [full size].height > 0)
    {
      NSSize fs = [full size];
      CGFloat scale = MIN(2.0 * kCoverMaxWidth / fs.width, 2.0 * kCoverMaxHeight / fs.height);
      scale = MIN(scale, 1.0);
      NSSize ts = NSMakeSize(MAX(1.0, floor(fs.width * scale)), MAX(1.0, floor(fs.height * scale)));
      thumb = [[NSImage alloc] initWithSize:ts];
      [thumb lockFocus];
      [[NSGraphicsContext currentContext] setImageInterpolation:NSImageInterpolationHigh];
      [full drawInRect:NSMakeRect(0, 0, ts.width, ts.height) fromRect:NSZeroRect
             operation:NSCompositeCopy fraction:1.0];
      [thumb unlockFocus];
    }
  // A file that does not load is remembered too, so it is not read again
  // on every redraw
  _covers[path] = thumb ?: [[NSImage alloc] initWithSize:NSZeroSize];
  return thumb;
}

// The cover's place: as wide and tall as its picture allows within the
// book's frame, standing on the board and centered in its column.  Books
// without a picture get the shape of a common paperback.
- (NSRect)coverRectForBookAtIndex:(NSInteger)index
{
  NSRect frame = [_bookRects[index] rectValue];
  LibraryBook *book = index < (NSInteger)[_books count] ? _books[index] : nil;
  NSImage *cover = [self coverForBook:book];
  NSSize size = cover != nil ? [cover size] : NSMakeSize(2.0, 3.0);
  CGFloat scale = MIN(NSWidth(frame) / size.width, NSHeight(frame) / size.height);
  CGFloat w = floor(size.width * scale);
  CGFloat h = floor(size.height * scale);
  return NSMakeRect(floor(NSMidX(frame) - w / 2.0), NSMaxY(frame) - h, w, h);
}

#pragma mark - Drawing

- (void)drawRect:(NSRect)dirty
{
  NSRect b = [self bounds];
  [self drawBackWallInRect:b dirtyRect:dirty];

  // Shelves all the way down, empty ones too, so the case looks whole
  NSInteger rows = (NSInteger)ceil(NSHeight(b) / kShelfHeight);
  for (NSInteger r = 0; r < rows; r++)
    {
      [self drawShelfBoardAtY:BoardY(r) width:NSWidth(b)];
    }

  NSInteger perRow = [[self class] booksPerRowForWidth:NSWidth(b)];
  for (NSInteger i = 0; i < (NSInteger)[_bookRects count]; i++)
    {
      NSRect frame = [_bookRects[i] rectValue];
      NSRect column = NSMakeRect(NSMidX(frame) - kColumnWidth / 2.0, NSMinY(frame) - kRowTopSpace,
                                 kColumnWidth, kShelfHeight);
      if (!NSIntersectsRect(column, dirty))
        {
          continue;
        }
      [self drawBookAtIndex:i selected:(i == _selectedIndex)];
      [self drawCaptionForBook:_books[i] row:i / perRow inColumn:column];
    }

  if ([_books count] == 0)
    {
      [self drawEmptyHint];
    }
}

// The back of the case: warm honey-colored wood, darker towards the sides
// as if lit from the front, with faint grain; drawn so it scales without
// seams
- (void)drawBackWallInRect:(NSRect)r dirtyRect:(NSRect)dirty
{
  NSColor *edge = [NSColor colorWithCalibratedRed:0.42 green:0.27 blue:0.15 alpha:1.0];
  NSColor *middle = [NSColor colorWithCalibratedRed:0.56 green:0.38 blue:0.22 alpha:1.0];
  NSGradient *g = [[NSGradient alloc] initWithColorsAndLocations:
      edge, 0.0, middle, 0.5, edge, 1.0, nil];
  [g drawInRect:r angle:0.0];

  // Deterministic grain: every line's position and strength depend only on
  // its y, so the wall looks the same on every redraw and while scrolling.
  for (CGFloat y = 2.0 * floor(NSMinY(dirty) / 2.0); y < NSMaxY(dirty); y += 2.0)
    {
      CGFloat strength = 0.5 + 0.5 * sin(y * 0.29) * sin(y * 0.041 + 1.3);
      [[NSColor colorWithCalibratedRed:0.20 green:0.10 blue:0.03 alpha:0.09 * strength] set];
      NSRectFillUsingOperation(NSMakeRect(NSMinX(dirty), y, NSWidth(dirty), 1.0), NSCompositeSourceOver);
    }
}

// A board seen a little from above: its lit upper surface, a front edge
// with a highlight along its top, and the shadow it casts on the wall
- (void)drawShelfBoardAtY:(CGFloat)y width:(CGFloat)width
{
  NSRect top = NSMakeRect(0, y, width, kBoardTop);
  NSRect front = NSMakeRect(0, NSMaxY(top), width, kBoardFront);
  NSRect shadow = NSMakeRect(0, NSMaxY(front), width, 12.0);

  [[[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedRed:0.0 green:0.0 blue:0.0 alpha:0.40]
                                 endingColor:[NSColor colorWithCalibratedRed:0.0 green:0.0 blue:0.0 alpha:0.0]]
      drawInRect:shadow angle:90.0];
  [[[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedRed:0.50 green:0.33 blue:0.18 alpha:1.0]
                                 endingColor:[NSColor colorWithCalibratedRed:0.70 green:0.50 blue:0.31 alpha:1.0]]
      drawInRect:top angle:90.0];
  [[[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedRed:0.62 green:0.42 blue:0.24 alpha:1.0]
                                 endingColor:[NSColor colorWithCalibratedRed:0.40 green:0.25 blue:0.12 alpha:1.0]]
      drawInRect:front angle:90.0];
  [[NSColor colorWithCalibratedRed:0.86 green:0.68 blue:0.46 alpha:0.9] set];
  NSRectFill(NSMakeRect(0, NSMinY(front), width, 1.0));
  [[NSColor colorWithCalibratedRed:0.20 green:0.11 blue:0.04 alpha:0.9] set];
  NSRectFill(NSMakeRect(0, NSMaxY(front) - 1.0, width, 1.0));
}

- (void)drawEmptyHint
{
  NSString *hint = @"No books yet. Click Add Book or drag EPUB files here.";
  NSDictionary *attrs = @{ NSFontAttributeName: [NSFont boldSystemFontOfSize:13.0],
                           NSForegroundColorAttributeName: [NSColor colorWithCalibratedWhite:0.96 alpha:0.9] };
  NSSize ts = [hint sizeWithAttributes:attrs];
  NSRect visible = [self visibleRect];
  // Centered over the empty top shelf, so the hint sits where books would.
  CGFloat midY = kRowTopSpace + kCoverMaxHeight / 2.0;
  [self drawShadowedText:hint at:NSMakePoint(floor(NSMidX(visible) - ts.width / 2.0),
                                             floor(midY - ts.height / 2.0))
              attributes:attrs];
}

// Light text with a dark line under it, readable on the wood
- (void)drawShadowedText:(NSString *)text at:(NSPoint)p attributes:(NSDictionary *)attrs
{
  NSMutableDictionary *dark = [attrs mutableCopy];
  dark[NSForegroundColorAttributeName] = [NSColor colorWithCalibratedRed:0.12 green:0.06 blue:0.02 alpha:0.75];
  [text drawAtPoint:NSMakePoint(p.x, p.y + 1.0) withAttributes:dark];
  [text drawAtPoint:p withAttributes:attrs];
}

// A soft shadow under and behind the book, falling on the wall and board
- (void)drawShadowForCover:(NSRect)r
{
  for (NSInteger i = 6; i >= 1; i--)
    {
      CGFloat grow = (CGFloat)i;
      NSRect s = NSOffsetRect(NSInsetRect(r, -grow, -grow), 2.0, 3.0);
      [[NSColor colorWithCalibratedWhite:0.0 alpha:0.05] set];
      [[NSBezierPath bezierPathWithRoundedRect:s xRadius:grow + 1.0 yRadius:grow + 1.0] fill];
    }
  // Where it stands, the board is darker right under it
  NSRect contact = NSMakeRect(NSMinX(r) - 4.0, NSMaxY(r) - 3.0, NSWidth(r) + 10.0, 6.0);
  [[NSColor colorWithCalibratedWhite:0.0 alpha:0.30] set];
  [[NSBezierPath bezierPathWithOvalInRect:contact] fill];
}

- (void)drawBookAtIndex:(NSInteger)index selected:(BOOL)selected
{
  LibraryBook *book = _books[index];
  NSRect r = [self coverRectForBookAtIndex:index];

  if (selected)
    {
      NSRect ring = NSInsetRect(r, -5.0, -5.0);
      [[NSColor colorWithCalibratedRed:0.35 green:0.60 blue:0.98 alpha:0.85] set];
      [[NSBezierPath bezierPathWithRoundedRect:ring xRadius:5.0 yRadius:5.0] fill];
    }
  else
    {
      [self drawShadowForCover:r];
    }

  NSImage *cover = [self coverForBook:book];
  if (cover != nil)
    {
      [cover drawInRect:r fromRect:NSZeroRect operation:NSCompositeSourceOver
               fraction:1.0 respectFlipped:YES hints:nil];
    }
  else
    {
      [self drawPlainCoverInRect:r book:book];
    }

  // The fold where the cover meets the spine, and a thin edge all round,
  // so every picture reads as a book
  [[[NSGradient alloc] initWithColorsAndLocations:
      [NSColor colorWithCalibratedWhite:0.0 alpha:0.30], 0.0,
      [NSColor colorWithCalibratedWhite:1.0 alpha:0.22], 0.35,
      [NSColor colorWithCalibratedWhite:0.0 alpha:0.12], 0.7,
      [NSColor colorWithCalibratedWhite:0.0 alpha:0.0], 1.0, nil]
      drawInRect:NSMakeRect(NSMinX(r), NSMinY(r), 8.0, NSHeight(r)) angle:0.0];
  [[NSColor colorWithCalibratedWhite:0.0 alpha:0.35] set];
  NSFrameRectWithWidthUsingOperation(r, 1.0, NSCompositeSourceOver);
}

- (NSColor *)clothColorForTitle:(NSString *)title
{
  // Muted bookcloth colors; the title picks one, so a book keeps its color
  static const CGFloat cloth[][3] = {
    {0.45, 0.13, 0.14}, {0.13, 0.26, 0.40}, {0.18, 0.33, 0.22}, {0.36, 0.24, 0.40},
    {0.52, 0.36, 0.14}, {0.20, 0.20, 0.22}, {0.12, 0.35, 0.37}, {0.48, 0.25, 0.18},
  };
  uint32_t h = 2166136261u;
  const char *c = [title UTF8String];
  for (; c != NULL && *c != 0; c++)
    {
      h = (h ^ (unsigned char)*c) * 16777619u;
    }
  // FNV's low bits depend only on the low bits of each character; mixing
  // the high bits in spreads titles over all the colors
  h ^= h >> 16;
  h *= 0x45d9f3bu;
  h ^= h >> 16;
  const CGFloat *rgb = cloth[h % (sizeof(cloth) / sizeof(cloth[0]))];
  return [NSColor colorWithCalibratedRed:rgb[0] green:rgb[1] blue:rgb[2] alpha:1.0];
}

// A book without a picture of its own (or before its cover has loaded): a
// cloth cover with the title and author set on it between two thin rules
- (void)drawPlainCoverInRect:(NSRect)r book:(LibraryBook *)book
{
  NSString *title = IsBook(book) ? [book displayTitle] : @"";
  NSString *author = IsBook(book) ? [book displayAuthor] : @"";
  NSColor *cloth = [self clothColorForTitle:title];
  [[[NSGradient alloc] initWithStartingColor:[cloth highlightWithLevel:0.12]
                                 endingColor:[cloth shadowWithLevel:0.25]] drawInRect:r angle:90.0];

  NSColor *gilt = [NSColor colorWithCalibratedRed:0.93 green:0.84 blue:0.62 alpha:1.0];
  CGFloat inset = 10.0;
  NSRect text = NSInsetRect(r, inset, 0.0);
  [gilt set];
  NSRectFill(NSMakeRect(NSMinX(text), NSMinY(r) + 18.0, NSWidth(text), 1.0));
  NSRectFill(NSMakeRect(NSMinX(text), NSMaxY(r) - 34.0, NSWidth(text), 1.0));

  NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
  [style setAlignment:NSCenterTextAlignment];
  [style setLineBreakMode:NSLineBreakByWordWrapping];
  NSDictionary *titleAttrs = @{ NSFontAttributeName: [NSFont boldSystemFontOfSize:12.0],
                                NSForegroundColorAttributeName: gilt,
                                NSParagraphStyleAttributeName: style };
  NSRect titleRect = NSMakeRect(NSMinX(text), NSMinY(r) + 26.0, NSWidth(text), NSHeight(r) - 26.0 - 44.0);
  [title drawInRect:titleRect withAttributes:titleAttrs];

  // Cut at its end by hand: centered text that GNUstep truncates loses
  // both ends
  NSDictionary *authorAttrs = @{ NSFontAttributeName: [NSFont systemFontOfSize:9.5],
                                 NSForegroundColorAttributeName: [gilt colorWithAlphaComponent:0.85] };
  NSString *fitted = [self string:author fittingWidth:NSWidth(text) attributes:authorAttrs];
  CGFloat aw = [fitted sizeWithAttributes:authorAttrs].width;
  [fitted drawAtPoint:NSMakePoint(floor(NSMidX(text) - aw / 2.0), NSMaxY(r) - 28.0) withAttributes:authorAttrs];
}

// Title and author on the wood under the board, cut at the end when they
// do not fit the column
- (void)drawCaptionForBook:(LibraryBook *)book row:(NSInteger)row inColumn:(NSRect)column
{
  if (!IsBook(book))
    {
      return;
    }
  CGFloat y = BoardY(row) + kBoardTop + kBoardFront + 7.0;
  CGFloat width = NSWidth(column) - 12.0;
  NSDictionary *titleAttrs = @{ NSFontAttributeName: [NSFont boldSystemFontOfSize:11.0],
                                NSForegroundColorAttributeName: [NSColor colorWithCalibratedWhite:0.98 alpha:1.0] };
  NSDictionary *authorAttrs = @{ NSFontAttributeName: [NSFont systemFontOfSize:10.0],
                                 NSForegroundColorAttributeName: [NSColor colorWithCalibratedRed:0.96 green:0.89 blue:0.78 alpha:1.0] };
  NSString *title = [self string:[book displayTitle] fittingWidth:width attributes:titleAttrs];
  NSString *author = [self string:[book displayAuthor] fittingWidth:width attributes:authorAttrs];
  CGFloat tw = [title sizeWithAttributes:titleAttrs].width;
  CGFloat aw = [author sizeWithAttributes:authorAttrs].width;
  [self drawShadowedText:title at:NSMakePoint(floor(NSMidX(column) - tw / 2.0), y) attributes:titleAttrs];
  [self drawShadowedText:author at:NSMakePoint(floor(NSMidX(column) - aw / 2.0), y + 15.0)
              attributes:authorAttrs];
}

- (NSString *)string:(NSString *)s fittingWidth:(CGFloat)width attributes:(NSDictionary *)attrs
{
  if ([s sizeWithAttributes:attrs].width <= width)
    {
      return s;
    }
  NSString *ellipsis = @"...";
  NSUInteger n = [s length];
  while (n > 1)
    {
      n--;
      NSString *cut = [[[s substringToIndex:n]
          stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]
          stringByAppendingString:ellipsis];
      if ([cut sizeWithAttributes:attrs].width <= width)
        {
          return cut;
        }
    }
  return ellipsis;
}

- (NSInteger)bookIndexAtPoint:(NSPoint)p
{
  for (NSInteger i = 0; i < (NSInteger)[_bookRects count]; i++)
    {
      if (NSMouseInRect(p, [self coverRectForBookAtIndex:i], YES))
        {
          return i;
        }
    }
  return -1;
}

- (void)mouseDown:(NSEvent *)event
{
  NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
  NSInteger idx = [self bookIndexAtPoint:p];
  if (idx != _selectedIndex)
    {
      _selectedIndex = idx;
      [self setNeedsDisplay:YES];
      [_delegate bookshelfSelectionDidChange];
    }

  // WHY manual double-click: GNUstep's NSEvent clickCount is unreliable, so we
  // detect a double-click ourselves by comparing time and index of the last
  // mouseDown.
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  BOOL isDouble = (idx >= 0 && idx == _lastClickIndex &&
                   (now - _lastClickTime) < 0.4);
  _lastClickTime = now;
  _lastClickIndex = idx;

  if (isDouble && idx >= 0)
    {
      _lastClickIndex = -1;
      if (_delegate && [_delegate respondsToSelector:@selector(bookshelfDidRequestOpen:)])
        [_delegate bookshelfDidRequestOpen:_books[idx]];
    }
}

- (void)keyDown:(NSEvent *)event
{
  NSString *s = [event characters];
  if ([s length] && ([s characterAtIndex:0] == NSCarriageReturnCharacter ||
                     [s characterAtIndex:0] == NSEnterCharacter))
    {
      if (_selectedIndex >= 0 && _delegate)
        [_delegate bookshelfDidRequestOpen:_books[_selectedIndex]];
    }
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender
{
  NSPasteboard *pb = [sender draggingPasteboard];
  if ([[pb types] containsObject:NSFilenamesPboardType])
    {
      NSArray *files = [pb propertyListForType:NSFilenamesPboardType];
      for (NSString *f in files)
        if ([[f pathExtension] caseInsensitiveCompare:@"epub"] == NSOrderedSame)
          return NSDragOperationCopy;
    }
  return NSDragOperationNone;
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender
{
  NSPasteboard *pb = [sender draggingPasteboard];
  NSArray *files = [pb propertyListForType:NSFilenamesPboardType];
  NSMutableArray *epubs = [NSMutableArray array];
  for (NSString *f in files)
    if ([[f pathExtension] caseInsensitiveCompare:@"epub"] == NSOrderedSame)
      [epubs addObject:f];
  if ([epubs count] && _delegate &&
      [_delegate respondsToSelector:@selector(bookshelfDidRequestAddFiles:)])
    [_delegate bookshelfDidRequestAddFiles:epubs];
  return YES;
}

@end
