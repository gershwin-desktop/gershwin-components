/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ComicReaderController.h"
#import "ComicArchive.h"
#import "ComicSpread.h"
#import "LibraryStore.h"
#import "BooksToolbarView.h"

static const CGFloat PageGap = 4.0;

// Draws the pages of the current spread; the document view of a scroll view.
@interface ComicPageView : NSView
{
  NSPoint _pressPoint;
  BOOL _dragged;
}
@property (nonatomic, copy) NSArray<NSImage *> *images;   // in reading order
@property (nonatomic, assign) BOOL rightToLeft;
@property (nonatomic, assign) NSInteger fit;
@property (nonatomic, assign) NSSize available;           // the clip view's size
@property (nonatomic, copy) void (^keyHandler)(NSEvent *);
// A click without a drag: YES when it was on the left half of what is visible
@property (nonatomic, copy) void (^clickHandler)(BOOL onLeftHalf);
- (void)relayout;
@end

@implementation ComicPageView

- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }

// A click turns the page toward the side that was clicked, as in the EPUB
// reader; a drag does nothing.  The halves are those of the visible part,
// so they stay where the user sees them when the page is scrolled.
- (void)mouseDown:(NSEvent *)event
{
  [[self window] makeFirstResponder:self];
  _pressPoint = [event locationInWindow];
  _dragged = NO;
}

// A drag pans a page larger than the window, as grabbing it would
- (void)mouseDragged:(NSEvent *)event
{
  NSPoint now = [event locationInWindow];
  CGFloat dx = now.x - _pressPoint.x;
  CGFloat dy = now.y - _pressPoint.y;
  if (!_dragged && fabs(dx) < 4.0 && fabs(dy) < 4.0)
    {
      return;
    }
  _dragged = YES;
  NSClipView *clip = (NSClipView *)[self superview];
  NSRect b = [clip bounds];
  CGFloat x = MIN(MAX(0.0, b.origin.x - dx), MAX(0.0, [self frame].size.width - b.size.width));
  CGFloat y = MIN(MAX(0.0, b.origin.y + dy), MAX(0.0, [self frame].size.height - b.size.height));
  [clip scrollToPoint:NSMakePoint(x, y)];
  [(NSScrollView *)[clip superview] reflectScrolledClipView:clip];
  _pressPoint = now;
}

- (void)mouseUp:(NSEvent *)event
{
  NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
  NSRect visible = [self visibleRect];
  if (!_dragged && _clickHandler != nil && NSPointInRect(p, visible))
    {
      _clickHandler(p.x < NSMidX(visible));
    }
}

- (void)keyDown:(NSEvent *)event
{
  if (_keyHandler != nil)
    {
      _keyHandler(event);
    }
}

- (NSSize)contentSize
{
  CGFloat w = 0.0, h = 0.0;
  for (NSImage *img in _images)
    {
      w += [img size].width;
      h = MAX(h, [img size].height);
    }
  if ([_images count] > 1)
    {
      w += PageGap;
    }
  return NSMakeSize(w, h);
}

- (CGFloat)scale
{
  NSSize c = [self contentSize];
  if (c.width <= 0 || c.height <= 0)
    {
      return 1.0;
    }
  switch (_fit)
    {
    case ComicFitWidth:
      return _available.width / c.width;
    case ComicFitActual:
      return 1.0;
    default:
      return MIN(_available.width / c.width, _available.height / c.height);
    }
}

- (void)relayout
{
  NSSize c = [self contentSize];
  CGFloat s = [self scale];
  NSSize size = NSMakeSize(MAX(c.width * s, _available.width), MAX(c.height * s, _available.height));
  [self setFrameSize:size];
  [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirty
{
  [[NSColor colorWithCalibratedWhite:0.16 alpha:1.0] set];
  NSRectFill(dirty);
  if ([_images count] == 0)
    {
      return;
    }
  NSSize c = [self contentSize];
  CGFloat s = [self scale];
  CGFloat total = c.width * s;
  CGFloat x = floor(MAX(0.0, ([self bounds].size.width - total) / 2.0));
  CGFloat y = floor(MAX(0.0, ([self bounds].size.height - c.height * s) / 2.0));
  NSArray *ordered = _images;
  if (_rightToLeft && [_images count] > 1)
    {
      ordered = [[_images reverseObjectEnumerator] allObjects];
    }
  for (NSImage *img in ordered)
    {
      NSSize is = [img size];
      NSRect r = NSMakeRect(x, y, floor(is.width * s), floor(is.height * s));
      [img drawInRect:r fromRect:NSZeroRect operation:NSCompositeSourceOver
             fraction:1.0 respectFlipped:YES hints:nil];
      x += r.size.width + PageGap * s;
    }
}

@end

@interface ComicReaderController () <NSWindowDelegate>
@end

@implementation ComicReaderController
{
  LibraryBook *_libBook;
  ComicArchive *_archive;
  NSMutableDictionary<NSNumber *, NSImage *> *_images;   // decoded pages in memory
  NSUInteger _page;                                      // first page on screen
  NSUInteger _shown;                                     // pages on screen
  NSScrollView *_scroll;
  ComicPageView *_pageView;
  BooksToolbarView *_toolbar;
  NSSegmentedControl *_pageControl;
  NSTextField *_pageField;
  NSSlider *_scrubber;
  NSPopUpButton *_fitPopUp;
  NSButton *_twoPageButton;
  NSButton *_rightToLeftButton;
}

@synthesize libraryBook = _libBook;


- (instancetype)initWithLibraryBook:(LibraryBook *)book
{
  NSError *error = nil;
  ComicArchive *archive = [ComicArchive archiveAtPath:book.epubPath error:&error];
  if (archive == nil)
    {
      NSAlert *a = [NSAlert alertWithMessageText:NSLocalizedString(@"This comic book cannot be opened", nil)
                                   defaultButton:@"OK"
                                 alternateButton:nil
                                     otherButton:nil
                       informativeTextWithFormat:@"%@", [error localizedDescription]];
      [a runModal];
      return nil;
    }
  self = [super initWithWindow:nil];
  if (self != nil)
    {
      _libBook = book;
      _archive = archive;
      _images = [NSMutableDictionary dictionary];
      _page = MIN(book.lastSpreadIndex, [[archive pageNames] count] - 1);
      [self buildWindow];
    }
  return self;
}

- (NSUInteger)pageCount
{
  return [[_archive pageNames] count];
}

- (NSImage *)imageForPage:(NSUInteger)index
{
  NSImage *img = _images[@(index)];
  if (img == nil)
    {
      NSData *data = [_archive dataForPageAtIndex:index error:NULL];
      img = data != nil ? [[NSImage alloc] initWithData:data] : nil;
      if (img != nil)
        {
          // Keep the pages around the reader's position only
          for (NSNumber *k in [_images allKeys])
            {
              if (labs((long)[k integerValue] - (long)index) > 3)
                {
                  [_images removeObjectForKey:k];
                }
            }
          _images[@(index)] = img;
        }
    }
  return img;
}

- (BOOL)isWide:(NSUInteger)index
{
  NSSize s = [[self imageForPage:index] size];
  return s.width > s.height;
}

- (BOOL (^)(NSUInteger))wideBlock
{
  return ^BOOL(NSUInteger p) { return [self isWide:p]; };
}

#pragma mark - Window

- (void)buildWindow
{
  NSRect screen = [[NSScreen mainScreen] frame];
  CGFloat w = MIN(1000.0, screen.size.width - 40.0);
  CGFloat h = MIN(760.0, screen.size.height - 80.0);
  NSWindow *win = [[NSWindow alloc]
      initWithContentRect:NSMakeRect(0, 0, w, h)
                styleMask:(NSTitledWindowMask | NSClosableWindowMask |
                           NSResizableWindowMask | NSMiniaturizableWindowMask)
                  backing:NSBackingStoreBuffered
                    defer:NO];
  [win setTitle:[_libBook displayTitle]];
  [win setMinSize:NSMakeSize(720, 360)];
  [win setDelegate:self];
  self.window = win;

  CGFloat barH = [BooksToolbarView barHeight];
  NSView *content = [win contentView];
  NSRect bounds = [content bounds];

  _toolbar = [[BooksToolbarView alloc] initWithFrame:NSMakeRect(0, bounds.size.height - barH,
                                                                bounds.size.width, barH)];
  [_toolbar setAutoresizingMask:(NSViewWidthSizable | NSViewMinYMargin)];

  // The left segment is the one on the left, which turns forward when the
  // book reads from the right
  _pageControl = [BooksToolbarView navigationControlWithTarget:self
                                                        action:@selector(turnPage:)
                                               previousToolTip:NSLocalizedString(@"Turn Page Left", nil)
                                                   nextToolTip:NSLocalizedString(@"Turn Page Right", nil)];
  _fitPopUp = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 9, 130, 26) pullsDown:NO];
  [_fitPopUp addItemsWithTitles:@[ NSLocalizedString(@"Fit Window", nil),
                                   NSLocalizedString(@"Fit Width", nil),
                                   NSLocalizedString(@"Actual Size", nil) ]];
  [_fitPopUp selectItemAtIndex:_libBook.comicFit];
  [_fitPopUp setTarget:self];
  [_fitPopUp setAction:@selector(changeFit:)];
  _twoPageButton = [BooksToolbarView buttonWithTitle:NSLocalizedString(@"Two Pages", nil)
                                              target:self action:@selector(toggleTwoPage:) width:100];
  [_twoPageButton setButtonType:NSPushOnPushOffButton];
  [_twoPageButton setState:_libBook.comicTwoPage ? NSOnState : NSOffState];
  _rightToLeftButton = [BooksToolbarView buttonWithTitle:NSLocalizedString(@"Right to Left", nil)
                                                  target:self action:@selector(toggleRightToLeft:) width:120];
  [_rightToLeftButton setButtonType:NSPushOnPushOffButton];
  [_rightToLeftButton setState:_libBook.comicRightToLeft ? NSOnState : NSOffState];

  // Scrubber + page field: drag to move through the book, or type a page number.
  _scrubber = [[NSSlider alloc] initWithFrame:NSMakeRect(0, 9, 140, 26)];
  [_scrubber setTarget:self];
  [_scrubber setAction:@selector(scrubberMoved:)];
  [_scrubber setMinValue:1.0];
  [_scrubber setMaxValue:MAX(2.0, (double)[self pageCount])];
  [_scrubber setContinuous:NO];
  _pageField = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 9, 90, 26)];
  [_pageField setTarget:self];
  [_pageField setAction:@selector(pageFieldEntered:)];
  [_pageField setBezeled:YES];

  for (NSView *v in @[ _pageControl, _fitPopUp, _twoPageButton,
                       _rightToLeftButton, _scrubber, _pageField ])
    {
      [_toolbar addSubview:v];
    }
  _toolbar.groups = @[ @[ _pageControl ], @[ _fitPopUp ],
                       @[ _twoPageButton, _rightToLeftButton ],
                       @[ _scrubber, _pageField ] ];
  [_toolbar layoutGroups];
  [content addSubview:_toolbar];

  _scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, bounds.size.width,
                                                           bounds.size.height - barH)];
  [_scroll setHasVerticalScroller:YES];
  [_scroll setHasHorizontalScroller:YES];
  [_scroll setAutohidesScrollers:YES];
  [_scroll setBorderType:NSNoBorder];
  [_scroll setDrawsBackground:YES];
  [_scroll setBackgroundColor:[NSColor colorWithCalibratedWhite:0.16 alpha:1.0]];
  [_scroll setAutoresizingMask:(NSViewWidthSizable | NSViewHeightSizable)];
  _pageView = [[ComicPageView alloc] initWithFrame:[_scroll contentView].bounds];
  __weak ComicReaderController *weakSelf = self;
  _pageView.keyHandler = ^(NSEvent *e) { [weakSelf handleKey:e]; };
  _pageView.clickHandler = ^(BOOL onLeftHalf) { [weakSelf clickedLeftHalf:onLeftHalf]; };
  [_scroll setDocumentView:_pageView];
  [content addSubview:_scroll];
  [[_scroll contentView] setPostsFrameChangedNotifications:YES];
  [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(clipResized:)
                                               name:NSViewFrameDidChangeNotification
                                             object:[_scroll contentView]];
  [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(barResized:)
                                               name:NSViewFrameDidChangeNotification
                                             object:_toolbar];
  [_toolbar setPostsFrameChangedNotifications:YES];
}

- (void)barResized:(NSNotification *)note
{
  [_toolbar layoutGroups];
}

- (void)show
{
  [self showWindow:nil];
  [self.window makeFirstResponder:_pageView];
  [self showPage:_page];
}

- (void)clipResized:(NSNotification *)note
{
  _pageView.available = [[_scroll contentView] bounds].size;
  [_pageView relayout];
}

#pragma mark - Pages

- (void)showPage:(NSUInteger)index
{
  NSUInteger count = [self pageCount];
  if (index >= count)
    {
      index = count - 1;
    }
  [[NSCursor arrowCursor] set];
  BOOL twoPage = _libBook.comicTwoPage;
  NSRange spread = [ComicSpread spreadAtIndex:index pageCount:count twoPage:twoPage isWide:[self wideBlock]];
  NSMutableArray *images = [NSMutableArray array];
  for (NSUInteger p = spread.location; p < NSMaxRange(spread); p++)
    {
      NSImage *img = [self imageForPage:p];
      if (img != nil)
        {
          [images addObject:img];
        }
    }
  _page = spread.location;
  _shown = spread.length;
  _pageView.images = images;
  _pageView.rightToLeft = _libBook.comicRightToLeft;
  _pageView.fit = _libBook.comicFit;
  _pageView.available = [[_scroll contentView] bounds].size;
  [_pageView relayout];
  [self scrollToStart];
  [self reflectPage];
  [self prefetchAround];
}

// Reading starts at the top, at the side the language reads from
- (void)scrollToStart
{
  CGFloat docW = [_pageView frame].size.width;
  CGFloat clipW = [[_scroll contentView] bounds].size.width;
  CGFloat x = _libBook.comicRightToLeft ? MAX(0.0, docW - clipW) : 0.0;
  [[_scroll contentView] scrollToPoint:NSMakePoint(x, 0)];
  [_scroll reflectScrolledClipView:[_scroll contentView]];
}

- (void)reflectPage
{
  NSUInteger count = [self pageCount];
  [_pageField setStringValue:[NSString stringWithFormat:@"%lu / %lu",
                              (unsigned long)_page + 1, (unsigned long)count]];
  [_scrubber setDoubleValue:(double)_page + 1.0];
  BOOL canBack = _page > 0;
  BOOL canForward = _page + _shown < count;
  BOOL rtl = _libBook.comicRightToLeft;
  [BooksToolbarView setPrevious:rtl ? canForward : canBack
                           next:rtl ? canBack : canForward
            onNavigationControl:_pageControl];
  _libBook.lastSpreadIndex = _page;
}

// The next pages are decoded ahead on another queue so turning is quick
// even in a RAR, which has to be read from its start to reach a page.
- (void)prefetchAround
{
  NSUInteger next = _page + _shown;
  NSUInteger count = [self pageCount];
  NSMutableArray *wanted = [NSMutableArray array];
  for (NSUInteger p = next; p < MIN(next + 2, count); p++)
    {
      [wanted addObject:@(p)];
    }
  [self performSelectorInBackground:@selector(readPages:) withObject:wanted];
}

- (void)readPages:(NSArray<NSNumber *> *)pages
{
  @autoreleasepool
    {
      for (NSNumber *p in pages)
        {
          [_archive dataForPageAtIndex:[p unsignedIntegerValue] error:NULL];
        }
    }
}

- (void)goForward
{
  NSUInteger n = [ComicSpread nextStartFrom:_page pageCount:[self pageCount]
                                    twoPage:_libBook.comicTwoPage isWide:[self wideBlock]];
  if (n != _page)
    {
      [self showPage:n];
    }
}

- (void)goBack
{
  NSUInteger n = [ComicSpread previousStartFrom:_page pageCount:[self pageCount]
                                        twoPage:_libBook.comicTwoPage isWide:[self wideBlock]];
  if (n != _page)
    {
      [self showPage:n];
    }
}

// The arrow that turns forward follows the reading direction
- (void)handleKey:(NSEvent *)event
{
  NSString *s = [event charactersIgnoringModifiers];
  if ([s length] == 0)
    {
      return;
    }
  unichar c = [s characterAtIndex:0];
  BOOL shift = ([event modifierFlags] & NSShiftKeyMask) != 0;
  BOOL rtl = _libBook.comicRightToLeft;
  switch (c)
    {
    case NSRightArrowFunctionKey:
      rtl ? [self goBack] : [self goForward];
      break;
    case NSLeftArrowFunctionKey:
      rtl ? [self goForward] : [self goBack];
      break;
    case NSPageDownFunctionKey:
      [self goForward];
      break;
    case NSPageUpFunctionKey:
      [self goBack];
      break;
    case ' ':
      shift ? [self scrollOrGoBack] : [self scrollOrGoForward];
      break;
    case NSHomeFunctionKey:
      [self showPage:0];
      break;
    case NSEndFunctionKey:
      [self showPage:[self pageCount] - 1];
      break;
    case NSDownArrowFunctionKey:
      [self scrollBy:40.0];
      break;
    case NSUpArrowFunctionKey:
      [self scrollBy:-40.0];
      break;
    default:
      break;
    }
}

- (void)scrollBy:(CGFloat)dy
{
  NSClipView *clip = [_scroll contentView];
  NSRect b = [clip bounds];
  CGFloat maxY = MAX(0.0, [_pageView frame].size.height - b.size.height);
  CGFloat y = MIN(MAX(0.0, b.origin.y + dy), maxY);
  [clip scrollToPoint:NSMakePoint(b.origin.x, y)];
  [_scroll reflectScrolledClipView:clip];
}

// Space reads down a page that is taller than the window, then turns it
- (void)scrollOrGoForward
{
  NSRect b = [[_scroll contentView] bounds];
  if (NSMaxY(b) < [_pageView frame].size.height - 1.0)
    {
      [self scrollBy:b.size.height * 0.9];
    }
  else
    {
      [self goForward];
    }
}

- (void)scrollOrGoBack
{
  NSRect b = [[_scroll contentView] bounds];
  if (b.origin.y > 1.0)
    {
      [self scrollBy:-b.size.height * 0.9];
    }
  else
    {
      [self goBack];
    }
}

#pragma mark - Actions

- (void)turnPage:(id)sender
{
  NSInteger segment = [sender selectedSegment];
  // A momentary segment stays selected after the click and would be drawn pressed
  [sender setSelected:NO forSegment:0];
  [sender setSelected:NO forSegment:1];
  if (segment >= 0)
    {
      [self clickedLeftHalf:segment == 0];
    }
  [self.window makeFirstResponder:_pageView];
}

- (void)changeFit:(id)sender
{
  _libBook.comicFit = [_fitPopUp indexOfSelectedItem];
  [self showPage:_page];
  [self.window makeFirstResponder:_pageView];
}

- (void)toggleTwoPage:(id)sender
{
  _libBook.comicTwoPage = [_twoPageButton state] == NSOnState;
  [self showPage:_page];
  [self.window makeFirstResponder:_pageView];
}

- (void)toggleRightToLeft:(id)sender
{
  _libBook.comicRightToLeft = [_rightToLeftButton state] == NSOnState;
  [self showPage:_page];
  [self.window makeFirstResponder:_pageView];
}

- (void)scrubberMoved:(id)sender
{
  [self showPage:(NSUInteger)MAX(1.0, round([_scrubber doubleValue])) - 1];
  [self.window makeFirstResponder:_pageView];
}

- (void)pageFieldEntered:(id)sender
{
  NSInteger n = [_pageField integerValue];
  if (n >= 1 && n <= (NSInteger)[self pageCount])
    {
      [self showPage:(NSUInteger)n - 1];
    }
  else
    {
      [self reflectPage];
    }
  [self.window makeFirstResponder:_pageView];
}

// The left half of the window turns toward the left: back, or forward when
// the book reads from the right
- (void)clickedLeftHalf:(BOOL)left
{
  if (left == !_libBook.comicRightToLeft)
    {
      [self goBack];
    }
  else
    {
      [self goForward];
    }
}

#pragma mark - NSWindowDelegate

- (void)windowWillClose:(NSNotification *)note
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  [[LibraryStore sharedStore] save];
}

@end
