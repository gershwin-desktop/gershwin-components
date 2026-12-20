/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "BookshelfController.h"
#import "BookshelfView.h"
#import "LibraryStore.h"
#import "LibraryBook.h"
#import "BookReaderController.h"
#import "ComicReaderController.h"
#import "ComicArchive.h"
#import "AppearanceMetrics.h"

@interface BookshelfController () <BookshelfViewDelegate, NSWindowDelegate>
@property (nonatomic, strong) BookshelfView *shelf;
@property (nonatomic, strong) NSScrollView *scroll;
@property (nonatomic, strong) NSMutableArray<NSWindowController *> *openReaders;
@property (nonatomic, strong) NSButton *openButton;
@property (nonatomic, strong) NSButton *removeButton;
@end

// Toolbar strip laid out per the house metrics: the window's top and side
// margins, 20px-high buttons at least 100px wide with 12px between them,
// and 12px below the buttons before the shelf starts.
static const CGFloat kToolbarTopMargin = METRICS_CONTENT_TOP_MARGIN;
static const CGFloat kToolbarSideMargin = METRICS_CONTENT_SIDE_MARGIN;
static const CGFloat kButtonHeight = METRICS_BUTTON_HEIGHT;
static const CGFloat kButtonMinWidth = METRICS_BUTTON_MIN_WIDTH;
static const CGFloat kButtonSpacing = METRICS_BUTTON_HORIZ_INTERSPACE;
static const CGFloat kToolbarHeight = METRICS_CONTENT_TOP_MARGIN + METRICS_BUTTON_HEIGHT
                                      + METRICS_SPACE_12;

@implementation BookshelfController

- (instancetype)init
{
  self = [super initWithWindow:nil];
  if (self)
    {
      [self buildWindow];
    }
  return self;
}

- (void)buildWindow
{
  NSRect r = NSMakeRect(0, 0, 940, 660);

  NSWindow *win = [[NSWindow alloc]
      initWithContentRect:r
                styleMask:(NSTitledWindowMask | NSClosableWindowMask |
                           NSResizableWindowMask | NSMiniaturizableWindowMask)
                  backing:NSBackingStoreBuffered
                    defer:NO];
  [win setTitle:NSLocalizedString(@"Books", nil)];
  [win setMinSize:NSMakeSize(520, 380)];
  [win setDelegate:self];
  self.window = win;

  NSView *content = [win contentView];
  NSRect bar = NSMakeRect(0, r.size.height - kToolbarHeight, r.size.width, kToolbarHeight);
  NSView *toolbar = [[NSView alloc] initWithFrame:bar];
  [toolbar setAutoresizingMask:(NSViewWidthSizable | NSViewMinYMargin)];
  CGFloat x = kToolbarSideMargin;
  x = NSMaxX([[self addButtonTo:toolbar title:NSLocalizedString(@"Add Book...", nil) action:@selector(addBook:) x:x target:self] frame]) + kButtonSpacing;
  _openButton = [self addButtonTo:toolbar title:NSLocalizedString(@"Open", nil) action:@selector(openSelected:) x:x target:self];
  x = NSMaxX([_openButton frame]) + kButtonSpacing;
  _removeButton = [self addButtonTo:toolbar title:NSLocalizedString(@"Remove", nil) action:@selector(removeSelected:) x:x target:self];
  x = NSMaxX([_removeButton frame]) + kButtonSpacing;
  // nil target: the app delegate owns the single Book Store window that the
  // File menu opens as well.
  [self addButtonTo:toolbar title:NSLocalizedString(@"Book Store", nil) action:@selector(browseStore:) x:x target:nil];
  [content addSubview:toolbar];

  NSRect sv = NSMakeRect(0, 0, r.size.width, r.size.height - kToolbarHeight);
  _scroll = [[NSScrollView alloc] initWithFrame:sv];
  [_scroll setAutoresizingMask:(NSViewWidthSizable | NSViewHeightSizable)];
  [_scroll setHasVerticalScroller:YES];
  [_scroll setBorderType:NSNoBorder];
  _shelf = [[BookshelfView alloc] initWithFrame:NSMakeRect(0, 0, sv.size.width, sv.size.height)];
  [_shelf setAutoresizingMask:NSViewWidthSizable];
  [  _shelf setDelegate:self];
  [_scroll setDocumentView:_shelf];
  // WHY: the document must be exactly as wide as the clip view, or the
  // columns are laid out for a width partly hidden behind the scroller.
  [_shelf setFrameSize:NSMakeSize([_scroll contentSize].width, [_shelf frame].size.height)];
  [content addSubview:_scroll];

  _openReaders = [NSMutableArray array];
  // Covers of books from older libraries arrive after the window is up
  [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(coversDidUpdate:)
                                               name:LibraryStoreDidUpdateCoversNotification
                                             object:nil];
  [self reload];
}

- (NSButton *)addButtonTo:(NSView *)parent title:(NSString *)title action:(SEL)action
                        x:(CGFloat)x target:(id)target
{
  CGFloat y = NSHeight([parent frame]) - kToolbarTopMargin - kButtonHeight;
  NSButton *b = [[NSButton alloc] initWithFrame:NSMakeRect(x, y, kButtonMinWidth, kButtonHeight)];
  [b setBezelStyle:NSRoundedBezelStyle];
  [b setTitle:title];
  [b setTarget:target];
  [b setAction:action];
  [b sizeToFit];
  [b setFrame:NSMakeRect(x, y, MAX(kButtonMinWidth, NSWidth([b frame])), kButtonHeight)];
  [b setAutoresizingMask:NSViewMinYMargin];
  [parent addSubview:b];
  return b;
}

- (void)coversDidUpdate:(NSNotification *)note
{
  [_shelf reloadData];
}

- (void)reload
{
  [_shelf setBooks:[[LibraryStore sharedStore] books]];
  [self updateSelectionButtons];
}

- (void)updateSelectionButtons
{
  BOOL hasSelection = _shelf.selectedIndex >= 0;
  [_openButton setEnabled:hasSelection];
  [_removeButton setEnabled:hasSelection];
}

- (void)addBook:(id)sender
{
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  [panel setAllowedFileTypes:@[ @"epub", @"cbz", @"cbr", @"cb7" ]];
  [panel setAllowsMultipleSelection:YES];
  [panel setTitle:NSLocalizedString(@"Add Books", nil)];
  NSInteger rc = [panel runModal];
  if (rc == NSOKButton)
    {
      for (NSURL *u in [panel URLs])
        [[LibraryStore sharedStore] addBookAtPath:[u path]];
      [self reload];
    }
}

- (void)openSelected:(id)sender
{
  if (_shelf.selectedIndex < 0) return;
  NSArray *books = [[LibraryStore sharedStore] books];
  if (_shelf.selectedIndex >= (NSInteger)[books count]) return;
  [self openBook:books[_shelf.selectedIndex]];
}

- (void)removeSelected:(id)sender
{
  if (_shelf.selectedIndex < 0) return;
  NSArray *books = [[LibraryStore sharedStore] books];
  if (_shelf.selectedIndex >= (NSInteger)[books count]) return;
  [[LibraryStore sharedStore] removeBook:books[_shelf.selectedIndex]];
  _shelf.selectedIndex = -1;
  [self reload];
}

- (BOOL)openBook:(LibraryBook *)book
{
  if (![[NSFileManager defaultManager] fileExistsAtPath:book.epubPath])
    {
      NSAlert *a = [NSAlert alertWithMessageText:NSLocalizedString(@"Book not found", nil)
                                    defaultButton:@"OK"
                                  alternateButton:nil
                                      otherButton:nil
                        informativeTextWithFormat:
                          NSLocalizedString(@"The file %@ could not be found.", nil), book.epubPath];
      [a runModal];
      return NO;
    }
  NSWindowController *reader = [book isComic]
      ? [[ComicReaderController alloc] initWithLibraryBook:book]
      : [[BookReaderController alloc] initWithLibraryBook:book];
  if (reader == nil) return NO;
  NSRect screenRect;
  if (_shelf.selectedIndex >= 0)
    {
      NSRect shelfRect = [_shelf rectForBookAtIndex:_shelf.selectedIndex];
      NSRect localRect = [_shelf convertRect:shelfRect toView:nil];
      NSPoint p = [[self window] convertBaseToScreen:localRect.origin];
      screenRect = localRect;
      screenRect.origin = p;
    }
  else
    {
      NSRect sr = [[NSScreen mainScreen] frame];
      screenRect = NSMakeRect(NSMidX(sr) - 120, NSMidY(sr) - 120, 240, 240);
    }
  if ([reader isKindOfClass:[ComicReaderController class]])
    {
      [(ComicReaderController *)reader show];
    }
  else
    {
      [(BookReaderController *)reader showWithZoomFromRect:screenRect];
    }
  [_openReaders addObject:reader];
  [[LibraryStore sharedStore] setCurrentBookPath:book.epubPath];
  // A book is open: hide the bookshelf until every reader is closed again.
  [[self window] orderOut:nil];
  [[NSNotificationCenter defaultCenter]
      addObserver:self
         selector:@selector(readerWindowWillClose:)
             name:NSWindowWillCloseNotification
           object:reader.window];
  return YES;
}

- (LibraryBook *)bookForPath:(NSString *)path
{
  NSString *std = [path stringByStandardizingPath];
  for (LibraryBook *b in [[LibraryStore sharedStore] books])
    if ([[b.epubPath stringByStandardizingPath] isEqualToString:std])
      return b;
  return nil;
}

- (BOOL)openBookForPath:(NSString *)path
{
  LibraryBook *b = [self bookForPath:path];
  if (b == nil) return NO;
  return [self openBook:b];
}

- (void)readerWindowWillClose:(NSNotification *)note
{
  NSWindow *win = [note object];
  for (NSUInteger i = 0; i < [_openReaders count]; i++)
    {
      if (_openReaders[i].window == win)
        {
          [[NSNotificationCenter defaultCenter] removeObserver:self
                                                          name:NSWindowWillCloseNotification
                                                        object:win];
          [_openReaders removeObjectAtIndex:i];
          break;
        }
    }
  // No readers left: forget the open book and bring the shelf back.
  if ([_openReaders count] == 0)
    {
      [[LibraryStore sharedStore] setCurrentBookPath:nil];
      [self reload];
      [self showWindow:self];
    }
  else
    {
      [[LibraryStore sharedStore] setCurrentBookPath:[(id)[_openReaders lastObject] libraryBook].epubPath];
    }
}

#pragma mark - BookshelfViewDelegate

- (void)bookshelfSelectionDidChange
{
  [self updateSelectionButtons];
}

- (void)bookshelfDidRequestOpen:(LibraryBook *)book
{
  [self openBook:book];
}

- (void)bookshelfDidRequestAddFiles:(NSArray<NSString *> *)paths
{
  for (NSString *p in paths)
    [[LibraryStore sharedStore] addBookAtPath:p];
  [self reload];
}

- (void)bookshelfDidRequestDelete:(LibraryBook *)book
{
  [[LibraryStore sharedStore] removeBook:book];
  _shelf.selectedIndex = -1;
  [self reload];
}

#pragma mark - NSWindowDelegate

- (void)windowDidResize:(NSNotification *)note
{
  [_shelf reloadData];
}

- (void)showWindow:(id)sender
{
  [super showWindow:sender];
  [NSApp activateIgnoringOtherApps:YES];
}

@end
