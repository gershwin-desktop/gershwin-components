/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BookshelfView.h"
#import "ComicArchive.h"
#import "BookCoverThumbnails.h"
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
  // Only so many covers stay in memory: a large library scrolled through
  // would otherwise keep every one it has shown
  NSCache *_covers;
  // Until when the current draw may read kept covers itself; past it the
  // rest are read in the background, so a large window full of books
  // still shows at once
  NSTimeInterval _coverReadDeadline;
  // Covers being made in the background, by path; the queue is shared with
  // the worker thread and guarded by itself
  NSMutableSet<NSString *> *_pendingCovers;
  NSMutableArray<NSString *> *_coverQueue;
  BOOL _coverWorkerRunning;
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

// What the shelf accepts when files are dropped on it
static BOOL IsBookFile(NSString *path)
{
  return [[path pathExtension] caseInsensitiveCompare:@"epub"] == NSOrderedSame
         || [ComicArchive isComicPath:path];
}

@implementation BookshelfView

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self)
    {
      _bookRects = [NSMutableArray array];
      _covers = [[NSCache alloc] init];
      [_covers setCountLimit:160];
      _pendingCovers = [NSMutableSet set];
      _coverQueue = [NSMutableArray array];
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

// The book's own cover, as small as the shelf draws it (twice that, for
// sharp scaled screens), and nil while it has none or while it is being
// made.  A small copy kept on disk is read at once, being a few kilobytes;
// only a cover the shelf has not shown before is scaled down, in the
// background, so the shelf never waits for a large cover to decode.
- (NSImage *)coverForBook:(LibraryBook *)book
{
  NSString *path = IsBook(book) ? book.coverPath : nil;
  if ([path length] == 0)
    {
      return nil;
    }
  NSImage *cached = [_covers objectForKey:path];
  if (cached != nil)
    {
      return [cached isValid] && [cached size].width > 0 ? cached : nil;
    }
  if ([_pendingCovers containsObject:path])
    {
      return nil;
    }
  NSString *dir = [BookCoverThumbnails defaultCacheDirectory];
  NSString *kept = [BookCoverThumbnails thumbnailPathForCoverPath:path inDirectory:dir];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSDate *coverDate = [[fm attributesOfItemAtPath:path error:NULL] fileModificationDate];
  NSDate *keptDate = [[fm attributesOfItemAtPath:kept error:NULL] fileModificationDate];
  if (coverDate != nil && keptDate != nil && [keptDate compare:coverDate] != NSOrderedAscending
      && [NSDate timeIntervalSinceReferenceDate] < _coverReadDeadline)
    {
      NSData *data = [NSData dataWithContentsOfFile:kept];
      NSBitmapImageRep *rep = data ? [NSBitmapImageRep imageRepWithData:data] : nil;
      if (rep != nil)
        {
          return [self keepCover:rep forPath:path];
        }
    }
  [self queueCoverAtPath:path];
  return nil;
}

- (BOOL)isCoverPendingForBook:(LibraryBook *)book
{
  return IsBook(book) && [book.coverPath length] > 0 && [_pendingCovers containsObject:book.coverPath];
}

- (NSImage *)keepCover:(NSBitmapImageRep *)rep forPath:(NSString *)path
{
  NSImage *image = nil;
  if (rep != nil && [rep pixelsWide] > 0 && [rep pixelsHigh] > 0)
    {
      // Sized in pixels: the cover rect keeps its proportions and draws
      // it smaller
      image = [[NSImage alloc] initWithSize:NSMakeSize([rep pixelsWide], [rep pixelsHigh])];
      [rep setSize:[image size]];
      [image addRepresentation:rep];
    }
  // A cover that does not load is remembered too, so it is not read again
  // on every redraw
  [_covers setObject:(image ?: [[NSImage alloc] initWithSize:NSZeroSize]) forKey:path];
  return image;
}

- (void)queueCoverAtPath:(NSString *)path
{
  [_pendingCovers addObject:path];
  BOOL start = NO;
  @synchronized (_coverQueue)
    {
      [_coverQueue addObject:path];
      if (!_coverWorkerRunning)
        {
          _coverWorkerRunning = YES;
          start = YES;
        }
    }
  // A thread of its own rather than a dispatch queue, which is not
  // dependable in every build of the runtime here
  if (start)
    {
      [NSThread detachNewThreadSelector:@selector(makeQueuedCovers) toTarget:self withObject:nil];
    }
}

// The worker: makes the queued covers one after the other, handing each
// to the main thread as soon as it is ready, and ends when none are left
- (void)makeQueuedCovers
{
  NSString *dir = [BookCoverThumbnails defaultCacheDirectory];
  NSSize max = NSMakeSize(2.0 * kCoverMaxWidth, 2.0 * kCoverMaxHeight);
  for (;;)
    {
      NSString *path = nil;
      @synchronized (_coverQueue)
        {
          if ([_coverQueue count] == 0)
            {
              _coverWorkerRunning = NO;
              return;
            }
          path = _coverQueue[0];
          [_coverQueue removeObjectAtIndex:0];
        }
      @autoreleasepool
        {
          NSBitmapImageRep *rep = [BookCoverThumbnails thumbnailForCoverAtPath:path cacheDirectory:dir
                                                                fittingPixels:max];
          NSMutableDictionary *result = [NSMutableDictionary dictionaryWithObject:path forKey:@"path"];
          if (rep != nil)
            {
              result[@"rep"] = rep;
            }
          [self performSelectorOnMainThread:@selector(coverMade:) withObject:result waitUntilDone:NO];
        }
    }
}

- (void)coverMade:(NSDictionary *)result
{
  NSString *path = result[@"path"];
  NSBitmapImageRep *rep = result[@"rep"];
  [_pendingCovers removeObject:path];
  if (rep != nil)
    {
      [self keepCover:rep forPath:path];
    }
  else
    {
      [self keepCover:[self scaledCoverAtPath:path] forPath:path];
    }
  [self setNeedsDisplay:YES];
}

// For the few image layouts the background scaling does not read: drawn
// down here, on the main thread, as drawing must be
- (NSBitmapImageRep *)scaledCoverAtPath:(NSString *)path
{
  NSImage *full = [[NSImage alloc] initWithContentsOfFile:path];
  if (full == nil || [full size].width <= 0 || [full size].height <= 0)
    {
      return nil;
    }
  NSSize fs = [full size];
  CGFloat scale = MIN(1.0, MIN(2.0 * kCoverMaxWidth / fs.width, 2.0 * kCoverMaxHeight / fs.height));
  NSSize ts = NSMakeSize(MAX(1.0, floor(fs.width * scale)), MAX(1.0, floor(fs.height * scale)));
  NSImage *thumb = [[NSImage alloc] initWithSize:ts];
  [thumb lockFocus];
  [[NSGraphicsContext currentContext] setImageInterpolation:NSImageInterpolationHigh];
  [full drawInRect:NSMakeRect(0, 0, ts.width, ts.height) fromRect:NSZeroRect
         operation:NSCompositeCopy fraction:1.0];
  NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithFocusedViewRect:NSMakeRect(0, 0, ts.width, ts.height)];
  [thumb unlockFocus];
  return rep;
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
  _coverReadDeadline = [NSDate timeIntervalSinceReferenceDate] + 0.06;
  NSRect b = [self bounds];
  [self drawBackWallInRect:b dirtyRect:dirty];

  [self drawSidesInRect:b dirtyRect:dirty];
  // Shelves all the way down, empty ones too, so the case looks whole.
  // The boards span the case in front of the sides' inner faces and end
  // at their front edges
  NSInteger rows = (NSInteger)ceil(NSHeight(b) / kShelfHeight);
  [NSGraphicsContext saveGraphicsState];
  NSRectClip(NSInsetRect(b, kPostFront, 0));
  for (NSInteger r = 0; r < rows; r++)
    {
      [self drawShelfBoardAtY:BoardY(r) width:NSWidth(b) row:r];
    }
  [NSGraphicsContext restoreGraphicsState];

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

#pragma mark - Wood

// The wood is made here rather than shipped as a picture: value noise
// shaped into growth rings, fibers and slow swirls.  Every lattice wraps
// at the tile's size, so the tile repeats without a seam.
static const int kGrainLength = 512;   // along the grain
static const int kGrainAcross = 256;   // across it
// Side posts as wide as the room left beside the outer columns
static const CGFloat kPostFront = 10.0;
static const CGFloat kPostSide = 8.0;

static float WoodHash(int x, int y, uint32_t seed)
{
  uint32_t h = (uint32_t)x * 374761393u + (uint32_t)y * 668265263u + seed * 2246822519u;
  h = (h ^ (h >> 13)) * 1274126177u;
  h ^= h >> 16;
  return (float)(h & 0xffffff) / 16777215.0f;
}

static float WoodSmooth(float t)
{
  return t * t * (3.0f - 2.0f * t);
}

// Value noise whose lattice repeats every px by py cells
static float WoodNoise(float x, float y, int px, int py, uint32_t seed)
{
  int xi = (int)floorf(x);
  int yi = (int)floorf(y);
  float fx = WoodSmooth(x - (float)xi);
  float fy = WoodSmooth(y - (float)yi);
  int x0 = ((xi % px) + px) % px;
  int y0 = ((yi % py) + py) % py;
  int x1 = (x0 + 1) % px;
  int y1 = (y0 + 1) % py;
  float a = WoodHash(x0, y0, seed) + (WoodHash(x1, y0, seed) - WoodHash(x0, y0, seed)) * fx;
  float b = WoodHash(x0, y1, seed) + (WoodHash(x1, y1, seed) - WoodHash(x0, y1, seed)) * fx;
  return a + (b - a) * fy;
}

static float WoodFractal(float x, float y, int px, int py, uint32_t seed)
{
  float sum = 0.0f;
  float amp = 0.5f;
  for (int o = 0; o < 3; o++)
    {
      sum += amp * WoodNoise(x, y, px, py, seed + (uint32_t)o);
      x *= 2.0f;
      y *= 2.0f;
      px *= 2;
      py *= 2;
      amp *= 0.5f;
    }
  return sum / 0.875f;
}

// How dark the wood is at a point: 0 for the pale early wood, 1 for the
// thin dark rings
static float WoodDarkness(int along, int across)
{
  float u = (float)along;
  float v = (float)across;
  // Slow drift along the grain: a board's rings run nearly straight
  float swirl = WoodFractal(u / 256.0f, v / 128.0f, kGrainLength / 256, kGrainAcross / 128, 11u) - 0.5f;
  float wobble = WoodNoise(u / 64.0f, v / 32.0f, kGrainLength / 64, kGrainAcross / 32, 17u) - 0.5f;
  // A whole number of rings across the tile keeps it seamless
  float t = v / (float)kGrainAcross * 22.0f + swirl * 2.2f + wobble * 0.35f;
  float r = t - floorf(t);
  // Each ring: pale early wood darkening gradually into a thin late band
  float ring = powf(r, 2.5f);
  if (r > 0.9f)
    {
      ring *= 1.0f - WoodSmooth((r - 0.9f) / 0.1f);
    }
  // Fibers: long thin streaks along the grain
  float fiber = WoodNoise(u / 64.0f, v / 2.0f, kGrainLength / 64, kGrainAcross / 2, 23u);
  float fine = WoodNoise(u / 16.0f, v / 0.5f, kGrainLength / 16, kGrainAcross * 2, 37u);
  // Broad patches of lighter and darker wood
  float patch = WoodFractal(u / 128.0f, v / 64.0f, kGrainLength / 128, kGrainAcross / 64, 41u) - 0.5f;
  float k = 0.22f + 0.34f * ring + 0.16f * fiber + 0.08f * fine + 0.30f * patch;
  return fmaxf(0.0f, fminf(1.0f, k));
}

// The grain runs across the image when horizontal, up and down otherwise
static NSImage *WoodTexture(BOOL horizontal)
{
  int w = horizontal ? kGrainLength : kGrainAcross;
  int h = horizontal ? kGrainAcross : kGrainLength;
  NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                  pixelsWide:w
                                                                  pixelsHigh:h
                                                               bitsPerSample:8
                                                             samplesPerPixel:3
                                                                    hasAlpha:NO
                                                                    isPlanar:NO
                                                              colorSpaceName:NSDeviceRGBColorSpace
                                                                 bytesPerRow:w * 3
                                                                bitsPerPixel:24];
  unsigned char *px = [rep bitmapData];
  // Warm honey for the early wood, dark umber for the rings
  const float light[3] = { 0.64f, 0.44f, 0.26f };
  const float dark[3] = { 0.57f, 0.38f, 0.21f };
  for (int y = 0; y < h; y++)
    {
      for (int x = 0; x < w; x++)
        {
          float k = horizontal ? WoodDarkness(x, y) : WoodDarkness(y, x);
          unsigned char *p = px + (y * w + x) * 3;
          for (int c = 0; c < 3; c++)
            {
              p[c] = (unsigned char)lrintf(255.0f * (light[c] + (dark[c] - light[c]) * k));
            }
        }
    }
  NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(w, h)];
  [image addRepresentation:rep];
  return image;
}

// Raise this whenever WoodDarkness or the wood's colors change: the copies
// kept on disk carry it in their names, so old ones are not used
static const int kWoodRevision = 1;

// Made once and kept on disk: the noise takes tens of milliseconds, which
// would hold up the first sight of the shelf at every launch
static NSImage *KeptWood(BOOL horizontal)
{
  NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
  NSString *dir = [[dirs firstObject] stringByAppendingPathComponent:@"Books"];
  NSString *name = [NSString stringWithFormat:@"Wood-%d-%@.tiff", kWoodRevision,
                    horizontal ? @"across" : @"upright"];
  NSString *path = dir ? [dir stringByAppendingPathComponent:name] : nil;
  NSData *data = path ? [NSData dataWithContentsOfFile:path] : nil;
  NSBitmapImageRep *rep = data ? [NSBitmapImageRep imageRepWithData:data] : nil;
  int w = horizontal ? kGrainLength : kGrainAcross;
  int h = horizontal ? kGrainAcross : kGrainLength;
  if (rep != nil && [rep pixelsWide] == w && [rep pixelsHigh] == h)
    {
      NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(w, h)];
      [image addRepresentation:rep];
      return image;
    }
  NSImage *image = WoodTexture(horizontal);
  if (dir != nil)
    {
      [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES
                                                 attributes:nil error:NULL];
      NSBitmapImageRep *made = (NSBitmapImageRep *)[[image representations] firstObject];
      [[made TIFFRepresentation] writeToFile:path atomically:YES];
    }
  return image;
}

static NSImage *HorizontalWood(void)
{
  static NSImage *wood = nil;
  if (wood == nil)
    {
      wood = KeptWood(YES);
    }
  return wood;
}

static NSImage *VerticalWood(void)
{
  static NSImage *wood = nil;
  if (wood == nil)
    {
      wood = KeptWood(NO);
    }
  return wood;
}

// Each board is cut from its own part of the wood, so neighboring boards
// do not repeat each other
static uint32_t BoardSeed(NSInteger row)
{
  uint32_t h = (uint32_t)(row + 1) * 2654435761u;
  h ^= h >> 15;
  h *= 0x45d9f3bu;
  h ^= h >> 16;
  return h;
}

// Lays the horizontal wood along dest, starting offset pixels into the
// grain, taking srcHeight rows from srcY (fewer rows than dest is high
// stretch the grain, more squeeze it, as a surface seen at a slant does)
static void DrawGrainStrip(NSRect dest, CGFloat offset, CGFloat srcY, CGFloat srcHeight)
{
  NSImage *wood = HorizontalWood();
  CGFloat len = (CGFloat)kGrainLength;
  CGFloat x = NSMinX(dest) - fmod(offset, len);
  [NSGraphicsContext saveGraphicsState];
  NSRectClip(dest);
  for (; x < NSMaxX(dest); x += len)
    {
      [wood drawInRect:NSMakeRect(x, NSMinY(dest), len, NSHeight(dest))
              fromRect:NSMakeRect(0, srcY, len, srcHeight)
             operation:NSCompositeCopy
              fraction:1.0];
    }
  [NSGraphicsContext restoreGraphicsState];
}

static void FillWithShade(NSRect r, CGFloat white, CGFloat alpha)
{
  [[NSColor colorWithCalibratedWhite:white alpha:alpha] set];
  NSRectFillUsingOperation(r, NSCompositeSourceOver);
}

// In this flipped view an angle of 90 runs from the top of r downwards
static void DrawShadeGradient(NSRect r, CGFloat startAlpha, CGFloat endAlpha, CGFloat angle)
{
  NSGradient *g = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedWhite:0.0 alpha:startAlpha]
                                                endingColor:[NSColor colorWithCalibratedWhite:0.0 alpha:endAlpha]];
  [g drawInRect:r angle:angle];
}

// The back panel: the same wood, in the shade of the case, darker at the
// sides; anchored to the view so it scrolls with the shelves
- (void)drawBackWallInRect:(NSRect)r dirtyRect:(NSRect)dirty
{
  NSImage *wood = HorizontalWood();
  CGFloat len = (CGFloat)kGrainLength;
  CGFloat across = (CGFloat)kGrainAcross;
  for (CGFloat y = across * floor(NSMinY(dirty) / across); y < NSMaxY(dirty); y += across)
    {
      for (CGFloat x = len * floor(NSMinX(dirty) / len); x < NSMaxX(dirty); x += len)
        {
          [wood drawInRect:NSMakeRect(x, y, len, across)
                  fromRect:NSMakeRect(0, 0, len, across)
                 operation:NSCompositeCopy
                  fraction:1.0];
        }
    }
  // Far back in the case, where little of the light from above reaches
  FillWithShade(dirty, 0.0, 0.38);
  NSColor *clear = [NSColor colorWithCalibratedWhite:0.0 alpha:0.0];
  NSColor *edge = [NSColor colorWithCalibratedWhite:0.0 alpha:0.55];
  NSGradient *sides = [[NSGradient alloc] initWithColorsAndLocations:
      edge, 0.0, clear, 0.18, clear, 0.82, edge, 1.0, nil];
  [sides drawInRect:NSMakeRect(NSMinX(r), NSMinY(dirty), NSWidth(r), NSHeight(dirty)) angle:0.0];
}

// A board seen a little from above, lit from above and in front: its
// upper surface catches the most light, its front edge less towards the
// bottom; above it the wall darkens where little light gets in, below it
// the board casts a soft shadow onto the wall
- (void)drawShelfBoardAtY:(CGFloat)y width:(CGFloat)width row:(NSInteger)row
{
  uint32_t seed = BoardSeed(row);
  CGFloat offset = (CGFloat)(seed % (uint32_t)kGrainLength);
  CGFloat band = (CGFloat)((seed >> 9) % (uint32_t)(kGrainAcross - 48));
  NSRect top = NSMakeRect(0, y, width, kBoardTop);
  NSRect front = NSMakeRect(0, NSMaxY(top), width, kBoardFront);

  // The corner between wall and board gets little light
  DrawShadeGradient(NSMakeRect(0, y - 16.0, width, 16.0), 0.40, 0.0, -90.0);
  // The board's shadow on the wall: deep close under it, reaching well down
  // because the light comes steeply from above
  DrawShadeGradient(NSMakeRect(0, NSMaxY(front), width, 7.0), 0.65, 0.0, 90.0);
  DrawShadeGradient(NSMakeRect(0, NSMaxY(front), width, 70.0), 0.40, 0.0, 90.0);

  // The upper surface, foreshortened: many rows of grain in a few pixels
  DrawGrainStrip(top, offset, band, 28.0);
  // Lighter towards the front where it meets the light
  NSGradient *lit = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedWhite:0.0 alpha:0.28]
                                                  endingColor:[NSColor colorWithCalibratedWhite:1.0 alpha:0.12]];
  [lit drawInRect:top angle:90.0];

  // The front edge, with the grain as it is
  DrawGrainStrip(front, offset + 97.0, band + 30.0, kBoardFront);
  DrawShadeGradient(front, 0.05, 0.38, 90.0);
  // Some boards a shade lighter or darker than others, as real ones are
  CGFloat tone = (CGFloat)((seed >> 20) % 100) / 100.0;
  FillWithShade(front, tone > 0.5 ? 1.0 : 0.0, fabs(tone - 0.5) * 0.12);
  FillWithShade(top, tone > 0.5 ? 1.0 : 0.0, fabs(tone - 0.5) * 0.12);

  // A rounded front edge catches a line of light; the lower edge is dark
  FillWithShade(NSMakeRect(0, NSMinY(front), width, 1.0), 1.0, 0.38);
  FillWithShade(NSMakeRect(0, NSMinY(front) + 1.0, width, 1.0), 1.0, 0.12);
  FillWithShade(NSMakeRect(0, NSMaxY(front) - 1.0, width, 1.0), 0.0, 0.55);
}

// The case's sides, drawn before the boards: the inner face of each side, turned towards the
// books and in shade, then its front edge, which takes the same light as
// the boards' fronts
- (void)drawSidesInRect:(NSRect)b dirtyRect:(NSRect)dirty
{
  NSImage *wood = VerticalWood();
  CGFloat len = (CGFloat)kGrainLength;
  CGFloat inner = kPostFront + kPostSide;
  NSRect posts[2] = { NSMakeRect(0, NSMinY(dirty), inner, NSHeight(dirty)),
                      NSMakeRect(NSMaxX(b) - inner, NSMinY(dirty), inner, NSHeight(dirty)) };
  for (int i = 0; i < 2; i++)
    {
      if (!NSIntersectsRect(posts[i], dirty))
        {
          continue;
        }
      [NSGraphicsContext saveGraphicsState];
      NSRectClip(posts[i]);
      // Each side from its own part of the wood
      CGFloat srcX = i == 0 ? 20.0 : 150.0;
      for (CGFloat y = len * floor(NSMinY(dirty) / len); y < NSMaxY(dirty); y += len)
        {
          [wood drawInRect:NSMakeRect(NSMinX(posts[i]), y, inner, len)
                  fromRect:NSMakeRect(srcX, 0, inner * 2.0, len)
                 operation:NSCompositeCopy
                  fraction:1.0];
        }
      [NSGraphicsContext restoreGraphicsState];

      BOOL left = i == 0;
      NSRect face = left ? NSMakeRect(kPostFront, NSMinY(dirty), kPostSide, NSHeight(dirty))
                         : NSMakeRect(NSMaxX(b) - inner, NSMinY(dirty), kPostSide, NSHeight(dirty));
      NSRect edge = left ? NSMakeRect(0, NSMinY(dirty), kPostFront, NSHeight(dirty))
                         : NSMakeRect(NSMaxX(b) - kPostFront, NSMinY(dirty), kPostFront, NSHeight(dirty));
      // Darker towards the back of the case, where it meets the wall
      DrawShadeGradient(face, 0.28, 0.55, left ? 0.0 : 180.0);
      FillWithShade(edge, 0.0, 0.10);
      // The edge's corners: light on the outside, a dark line where it
      // turns into the inner face
      FillWithShade(NSMakeRect(left ? NSMinX(edge) : NSMaxX(edge) - 1.0, NSMinY(edge), 1.0, NSHeight(edge)),
                    0.0, 0.35);
      FillWithShade(NSMakeRect(left ? NSMaxX(edge) - 1.0 : NSMinX(edge), NSMinY(edge), 1.0, NSHeight(edge)),
                    1.0, 0.22);
      // The sides cast a little shade onto the back wall beside them
      NSRect wallShade = left ? NSMakeRect(inner, NSMinY(dirty), 10.0, NSHeight(dirty))
                              : NSMakeRect(NSMaxX(b) - inner - 10.0, NSMinY(dirty), 10.0, NSHeight(dirty));
      DrawShadeGradient(wallShade, 0.30, 0.0, left ? 0.0 : 180.0);
    }
}

- (void)drawEmptyHint
{
  NSString *hint = NSLocalizedString(@"No books yet. Click Add Book or drag EPUB files here.", nil);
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
  else if ([self isCoverPendingForBook:book])
    {
      // A blank board while the cover is made, rather than a cloth cover
      // that would be replaced a moment later
      [[NSColor colorWithCalibratedRed:0.86 green:0.83 blue:0.77 alpha:1.0] set];
      NSRectFill(r);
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
      // The book's whole frame first: only the book under the pointer needs
      // its cover, to know the cover's shape
      if (NSMouseInRect(p, [_bookRects[i] rectValue], YES)
          && NSMouseInRect(p, [self coverRectForBookAtIndex:i], YES))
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
        if (IsBookFile(f))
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
    if (IsBookFile(f))
      [epubs addObject:f];
  if ([epubs count] && _delegate &&
      [_delegate respondsToSelector:@selector(bookshelfDidRequestAddFiles:)])
    [_delegate bookshelfDidRequestAddFiles:epubs];
  return YES;
}

@end
