/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PVPrint.h"
#import "PVViewer.h"
#import "PVExport.h"
#import "PVImage.h"
#import "PVPDFDocument.h"
#import "PVPageList.h"
#import "PVPDFFile.h"
#import "PVPDFOutline.h"
#import "PVSlideshow.h"
#import "PVStyle.h"

NSString *const PVViewerClosedNotification = @"PVViewerClosed";

#define PVStatusHeight 26
#define PVSidebarWidth 156
/* Titles need more room than thumbnails. */
#define PVContentsWidth 224
#define PVMargin 22
#define PVSidebarKey @"PreviewShowsSidebar"

/* The window's content: lays its views out when it changes size. */
@interface PVContentView : NSView
{
  __unsafe_unretained PVViewer *viewer;	/* its owner */
}
- (id) initWithFrame: (NSRect)frame viewer: (PVViewer *)v;
@end

@implementation PVContentView
- (id) initWithFrame: (NSRect)frame viewer: (PVViewer *)v
{
  if ((self = [super initWithFrame: frame]) != nil)
    viewer = v;
  return self;
}
- (BOOL) isFlipped
{
  return YES;
}
- (void) resizeSubviewsWithOldSize: (NSSize)old
{
  [viewer layoutViews];
}
@end

/* "Scan 2" before "Scan 10", ignoring case, as File Viewer sorts. */
static NSInteger
PVCompareNames (id a, id b, void *context)
{
  return [(NSString *) a compare: b
                         options: NSCaseInsensitiveSearch | NSNumericSearch];
}

static NSString *
PVQuoted (NSString *s)
{
  return [NSString stringWithFormat: @"“%@”", s];
}

@interface PVViewer ()
- (id) initWithPath: (NSString *)p;
- (BOOL) loadImage: (NSString *)p;
- (void) updateStatus;
- (void) updateZoom;
- (void) applyZoom: (double)z fit: (BOOL)f;
- (void) rebuildInfo;
@end

@implementation PVViewer

+ (PVViewer *) viewerWithPath: (NSString *)p
{
  return [[PVViewer alloc] initWithPath: p];
}

- (NSView *) makeViews: (NSRect)frame
{
  PVContentView *content = [[PVContentView alloc]
                             initWithFrame: frame viewer: self];

  sideScroll = [[NSScrollView alloc] initWithFrame:
                                       NSMakeRect (0, 0, PVSidebarWidth, 100)];
  [sideScroll setHasVerticalScroller: YES];
  [sideScroll setBorderType: NSNoBorder];
  [sideScroll setDrawsBackground: YES];
  [sideScroll setBackgroundColor: [PVStyle sidebar]];
  sidebar = [[PVSidebar alloc] initWithFrame:
                                 NSMakeRect (0, 0, PVSidebarWidth, 100)
                                       owner: self];
  [sideScroll setDocumentView: sidebar];
  [content addSubview: sideScroll];
  contents = [[PVContentsView alloc] initWithFrame:
                                       NSMakeRect (0, 0, PVSidebarWidth, 100)
                                             owner: self];
  results = [[PVResultsView alloc] initWithFrame:
                                     NSMakeRect (0, 0, PVSidebarWidth, 100)
                                           owner: self];
  contexts = [[NSMutableDictionary alloc] init];

  scroll = [[NSScrollView alloc] initWithFrame:
                                   NSMakeRect (PVSidebarWidth, 0, 100, 100)];
  [scroll setHasVerticalScroller: YES];
  [scroll setHasHorizontalScroller: YES];
  [scroll setAutohidesScrollers: YES];
  [scroll setBorderType: NSNoBorder];
  [scroll setDrawsBackground: YES];
  [scroll setBackgroundColor: [PVStyle backdrop]];
  if (isPDF)
    {
      pdfCanvas = [[PVPDFCanvas alloc] initWithFrame:
                                         NSMakeRect (0, 0, 100, 100)
                                               owner: self];
      [pdfCanvas setDocument: pdf];
      [scroll setDocumentView: pdfCanvas];
      [[scroll contentView] setPostsBoundsChangedNotifications: YES];
      [[NSNotificationCenter defaultCenter]
        addObserver: self selector: @selector(scrolled:)
               name: NSViewBoundsDidChangeNotification
             object: [scroll contentView]];
    }
  else
    {
      imageCanvas = [[PVImageCanvas alloc] initWithFrame:
                                             NSMakeRect (0, 0, 100, 100)
                                                   owner: self];
      [scroll setDocumentView: imageCanvas];
    }
  [content addSubview: scroll];

  status = [[PVStatusBar alloc] initWithFrame: NSMakeRect (0, 0, 100,
                                                           PVStatusHeight)];
  [content addSubview: status];
  return content;
}

/* Pictures in the folder, in the order File Viewer lists them. */
- (NSArray *) picturesBeside: (NSString *)p
{
  NSString *dir = [p stringByDeletingLastPathComponent];
  NSArray *names = [[NSFileManager defaultManager]
                     directoryContentsAtPath: dir];
  NSMutableArray *found = [NSMutableArray array];
  NSUInteger i;

  names = [names sortedArrayUsingFunction: PVCompareNames context: NULL];
  for (i = 0; i < [names count]; i++)
    {
      NSString *n = [names objectAtIndex: i];

      if ([n hasPrefix: @"."] || ![PVImage isImagePath: n])
        continue;
      [found addObject: [dir stringByAppendingPathComponent: n]];
    }
  if (![found containsObject: p])
    [found insertObject: p atIndex: 0];
  return found;
}

/* The password panel for an encrypted PDF: its name, a secure field,
   Cancel and Open. nil when cancelled. `wrong`: the last one didn't
   open it. */
static NSString *
PVAskPassword (NSString *name, BOOL wrong)
{
  /* Laid out as the theme lays out an alert: alert wide, the icon at the
     top left, the title and the note right of it, the field 8 under the
     note, the buttons at the lower right a group (20) below. */
  NSFont *titleFont = METRICS_FONT_SYSTEM_BOLD_13;
  NSFont *noteFont = METRICS_FONT_SYSTEM_REGULAR_11;
  const CGFloat width = METRICS_ALERT_MIN_WIDTH;
  const CGFloat textWidth = width - METRICS_TEXT_LEFT
    - METRICS_CONTENT_SIDE_MARGIN;
  NSString *titleText = [NSString stringWithFormat:
    @"\u201c%@\u201d is locked with a password.", name];
  NSString *noteText = wrong ? @"That password didn't open it. Try again:"
                             : @"Enter the password to open it:";
  NSAttributedString *measured = [[NSAttributedString alloc]
    initWithString: titleText
        attributes: @{NSFontAttributeName: titleFont}];
  CGFloat titleHeight = ceil ([measured boundingRectWithSize:
                                          NSMakeSize (textWidth, FLT_MAX)
                                                     options:
                                 NSStringDrawingUsesLineFragmentOrigin]
                                .size.height);
  CGFloat noteHeight = [PVStyle lineHeight: noteFont];
  CGFloat buttonRow = METRICS_SPACE_20 + METRICS_BUTTON_HEIGHT
    + METRICS_CONTENT_BOTTOM_MARGIN;
  const CGFloat height = MAX (METRICS_CONTENT_TOP_MARGIN + titleHeight
                              + METRICS_TITLE_MESSAGE_GAP + noteHeight
                              + METRICS_SPACE_8
                              + METRICS_TEXT_INPUT_FIELD_HEIGHT + buttonRow,
                              METRICS_ICON_TOP + METRICS_ICON_SIDE
                              + buttonRow);
  NSPanel *panel = [[NSPanel alloc]
    initWithContentRect: NSMakeRect (0, 0, width, height)
              styleMask: NSTitledWindowMask
                backing: NSBackingStoreBuffered
                  defer: NO];
  NSView *cv = [panel contentView];
  NSImageView *icon = [[NSImageView alloc]
    initWithFrame: NSMakeRect (METRICS_ICON_LEFT,
                               height - METRICS_ICON_TOP - METRICS_ICON_SIDE,
                               METRICS_ICON_SIDE, METRICS_ICON_SIDE)];
  CGFloat y = height - METRICS_CONTENT_TOP_MARGIN - titleHeight;
  NSTextField *title = [PVStyle label: titleText font: titleFont
                                color: [PVStyle text]
                            alignment: NSLeftTextAlignment];
  NSTextField *note = [PVStyle label: noteText font: noteFont
                               color: [PVStyle text]
                           alignment: NSLeftTextAlignment];
  NSSecureTextField *field;
  NSButton *open = [PVStyle pushButton: @"Open" target: NSApp
                                action: @selector (stopModal) key: @"\r"];
  NSButton *cancel = [PVStyle pushButton: @"Cancel" target: NSApp
                                  action: @selector (abortModal)
                                     key: @"\033"];
  NSString *result = nil;
  NSInteger answer;

  [title setFrame: NSMakeRect (METRICS_TEXT_LEFT, y, textWidth,
                               titleHeight)];
  y -= METRICS_TITLE_MESSAGE_GAP + noteHeight;
  [note setFrame: NSMakeRect (METRICS_TEXT_LEFT, y, textWidth, noteHeight)];
  y -= METRICS_SPACE_8 + METRICS_TEXT_INPUT_FIELD_HEIGHT;
  field = [[NSSecureTextField alloc]
            initWithFrame: NSMakeRect (METRICS_TEXT_LEFT, y, textWidth,
                                       METRICS_TEXT_INPUT_FIELD_HEIGHT)];
  [field setFont: METRICS_FONT_SYSTEM_REGULAR_13];
  [panel setTitle: @"Locked PDF"];
  [icon setImage: [NSApp applicationIconImage]];
  [icon setImageScaling: NSImageScaleProportionallyUpOrDown];
  [cv addSubview: icon];
  [cv addSubview: title];
  [cv addSubview: note];
  [cv addSubview: field];
  [PVStyle placeButtons: @[open, cancel] inView: cv];
  [panel center];
  [panel makeFirstResponder: field];
  answer = [NSApp runModalForWindow: panel];
  if (answer == NSModalResponseStop)
    result = [[field stringValue] copy];
  [field setStringValue: @""];
  [panel orderOut: nil];
  return result;
}

- (id) initWithPath: (NSString *)p
{
  NSRect visible = [[NSScreen mainScreen] visibleFrame], frame;
  NSUserDefaults *defs = [NSUserDefaults standardUserDefaults];
  NSSize content;

  if ((self = [super init]) == nil)
    return nil;
  path = [p copy];
  isPDF = [PVImage isPDFPath: p];
  thumbs = [[NSMutableDictionary alloc] init];
  thumbSizes = [[NSMutableDictionary alloc] init];
  thumbQueue = [[NSMutableArray alloc] init];
  pageThumbs = [[NSMutableDictionary alloc] init];
  undo = [[NSUndoManager alloc] init];
  matchIndex = -1;
  sidebarShown = [defs objectForKey: PVSidebarKey] == nil
    || [defs boolForKey: PVSidebarKey];

  if (isPDF)
    {
      BOOL locked = NO;

      pdf = [PVPDFDocument documentWithPath: p locked: &locked];
      /* Encrypted: ask for its password until it opens or the person
         cancels. The password only opens the file; it isn't kept. */
      {
        BOOL wrong = NO;

        while (pdf == nil && locked)
          {
            NSString *password = PVAskPassword ([p lastPathComponent], wrong);

            if (password == nil)
              {
                return nil;
              }
            pdf = [PVPDFDocument documentWithPath: p
                                         password: password
                                           locked: &locked];
            wrong = YES;
          }
      }
      if (pdf == nil)
        {
          if (locked)
            NSRunAlertPanel (@"This PDF is locked with a password.",
                             @"Preview can't open %@: it needs a password.",
                             @"OK", nil, nil, [p lastPathComponent]);
          else
            NSRunAlertPanel (@"The PDF couldn't be opened.",
                             @"%@ is damaged, or isn't a PDF.", @"OK", nil,
                             nil, [p lastPathComponent]);
          return nil;
        }
      {
        NSSize page = [pdf sizeOfPage: 0];
        double z = MIN (1.0, (visible.size.height * 0.85
                              - METRICS_TOOLBAR_HEIGHT
                              - PVStatusHeight - 2 * PVMargin) / page.height);

        content = NSMakeSize (page.width * z + 2 * PVMargin + 20
                              + (sidebarShown ? PVSidebarWidth : 0),
                              visible.size.height * 0.85);
      }
    }
  else
    {
      NSBitmapImageRep *rep = [PVImage readBitmapAtPath: p];
      double z;

      if (rep == nil)
        {
          NSRunAlertPanel (@"The picture couldn't be opened.",
                           @"%@ is damaged, or is in a format Preview "
                           @"can't read.", @"OK", nil, nil,
                           [p lastPathComponent]);
          return nil;
        }
      bitmap = rep;
      folder = [self picturesBeside: path];
      shown = folder;
      z = MIN (1.0, MIN ((visible.size.width * 0.8 - PVSidebarWidth
                          - 2 * PVMargin) / [rep pixelsWide],
                         (visible.size.height * 0.8 - METRICS_TOOLBAR_HEIGHT
                          - PVStatusHeight - 2 * PVMargin)
                         / [rep pixelsHigh]));
      content = NSMakeSize ([rep pixelsWide] * z + 2 * PVMargin
                            + (sidebarShown ? PVSidebarWidth : 0),
                            [rep pixelsHigh] * z + 2 * PVMargin
                            + METRICS_TOOLBAR_HEIGHT + PVStatusHeight);
    }
  content.width = MAX (content.width, 720);
  content.height = MAX (content.height, 480);
  frame = NSMakeRect (0, 0, content.width, content.height);

  window = [[NSWindow alloc]
             initWithContentRect: frame
                       styleMask: (NSTitledWindowMask | NSClosableWindowMask
                                   | NSMiniaturizableWindowMask
                                   | NSResizableWindowMask)
                         backing: NSBackingStoreBuffered
                           defer: NO];
  [window setReleasedWhenClosed: NO];
  [window setDelegate: (id) self];
  [window setContentView: [self makeViews: frame]];
  /* The size above allows for the toolbar, but adding one grows the
     window by its height to keep the content's; putting the frame back
     makes the toolbar take its room from the content instead. */
  frame = [window frame];
  toolbar = [[PVToolbar alloc] initWithOwner: self];
  [window setToolbar: [toolbar toolbar]];
  [window setFrame: frame display: NO];
  /* Set only now: adding the toolbar raises a minimum set before it by
     the toolbar's height, and the minimum is for the whole window. Wide
     enough for every item of the toolbar at its narrowest. */
  [window setMinSize: NSMakeSize (METRICS_VIEWER_MIN_WIDTH,
                                  METRICS_VIEWER_MIN_HEIGHT)];
  [toolbar setSidebarOn: sidebarShown];
  if (isPDF)
    {
      double s = 1;

      if ([window respondsToSelector: @selector(backingScaleFactor)])
        s = [(id) window backingScaleFactor];
      else if ([window respondsToSelector: @selector(userSpaceScaleFactor)])
        s = [window userSpaceScaleFactor];
      [pdfCanvas setDeviceScale: s];
    }
  else
    [self loadImage: path];
  [sidebar reload];
  [self layoutViews];
  [self applyZoom: 1 fit: YES];
  [window center];
  [window makeFirstResponder: isPDF ? (NSView *) pdfCanvas
                                    : (NSView *) imageCanvas];
  [self updateStatus];
  [[NSNotificationCenter defaultCenter]
    addObserver: self selector: @selector(slideshowEnded:)
           name: PVSlideshowEndedNotification object: nil];
  if (isPDF)
    {
      savedPages = [pdf pages];
      [[NSNotificationCenter defaultCenter]
        addObserver: self selector: @selector(pagesChanged:)
               name: PVPDFDocumentPagesChangedNotification object: pdf];
    }
  return self;
}

- (void) dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [NSObject cancelPreviousPerformRequestsWithTarget: self];
  [window setDelegate: nil];
  [undo removeAllActions];
}

- (NSString *) path
{
  return path;
}

- (NSWindow *) window
{
  return window;
}

- (void) show
{
  [window makeKeyAndOrderFront: nil];
}

/* ---- layout ---- */

- (void) layoutViews
{
  NSRect b = [[window contentView] bounds];
  CGFloat side = !sidebarShown ? 0
    : (contentsShown || [self searching]) ? PVContentsWidth : PVSidebarWidth;
  CGFloat mainHeight = b.size.height - PVStatusHeight;

  [sideScroll setHidden: !sidebarShown];
  [sideScroll setFrame: NSMakeRect (0, 0, side, b.size.height)];
  [scroll setFrame: NSMakeRect (side, 0, b.size.width - side, mainHeight)];
  [status setFrame: NSMakeRect (side, b.size.height - PVStatusHeight,
                                b.size.width - side, PVStatusHeight)];
  if (sidebarShown && [self searching])
    [results reload];
  else if (sidebarShown && contentsShown)
    [contents reload];
  else if (sidebarShown)
    [sidebar reload];
  if (fit)
    [self applyZoom: zoom fit: YES];
  else if (isPDF)
    [pdfCanvas fitToVisibleSize: [scroll contentSize]];
  else
    [imageCanvas fitToVisibleSize: [scroll contentSize]];
  [[window contentView] setNeedsDisplay: YES];
}

/* ---- zoom ---- */

static const double PVZooms[] = {
  0.1, 0.25, 0.33, 0.5, 0.67, 0.75, 1, 1.25, 1.5, 2, 3, 4, 6, 8
};
#define PVZoomCount (sizeof (PVZooms) / sizeof (PVZooms[0]))

- (double) maxZoom
{
  /* A PDF's page is rendered whole, so not past 400%. */
  return isPDF ? 4 : 8;
}

- (double) fitZoom
{
  NSSize v = [scroll contentSize];
  NSSize s;

  if (isPDF)
    return [pdfCanvas zoomFitting: v page: currentPage widthOnly: fitWidth];
  if (bitmap == nil)
    return 1;
  s = NSMakeSize ([bitmap pixelsWide], [bitmap pixelsHigh]);
  return MAX (0.01, MIN (1.0, MIN ((v.width - 2 * PVMargin) / s.width,
                                   (v.height - 2 * PVMargin) / s.height)));
}

- (void) updateZoom
{
  if (isPDF && fit)
    [toolbar setZoomText: fitWidth ? @"Width" : @"Fit"];
  else
    [toolbar setZoomText: [NSString stringWithFormat: @"%.0f%%",
                                    zoom * 100]];
}

- (void) applyZoom: (double)z fit: (BOOL)f
{
  NSClipView *clip = [scroll contentView];
  NSRect before = [clip documentVisibleRect];
  NSSize old = [[scroll documentView] frame].size;
  CGFloat fx, fy;
  int page = currentPage;

  fit = f;
  if (fit)
    z = [self fitZoom];
  z = MAX (0.01, MIN ([self maxZoom], z));
  /* Keep the middle of what's shown in the middle. */
  fx = old.width > 0 ? NSMidX (before) / old.width : 0.5;
  fy = old.height > 0 ? NSMidY (before) / old.height : 0.5;
  zoom = z;
  if (isPDF)
    {
      [pdfCanvas setZoom: z];
      [pdfCanvas fitToVisibleSize: [scroll contentSize]];
      /* Fit shows the page whole; as wide as the window, the place read
         stays where it was. */
      if (fit && !fitWidth)
        [pdfCanvas revealPage: page];
      else
        {
          NSSize now = [pdfCanvas frame].size;
          NSSize v = [scroll contentSize];
          NSPoint o = NSMakePoint (fx * now.width - v.width / 2,
                                   fy * now.height - v.height / 2);

          [clip scrollToPoint: [clip constrainScrollPoint: o]];
          [scroll reflectScrolledClipView: clip];
        }
    }
  else
    {
      NSSize now, v = [scroll contentSize];
      NSPoint o;

      [imageCanvas setZoom: z];
      [imageCanvas fitToVisibleSize: v];
      now = [imageCanvas frame].size;
      o = NSMakePoint (fx * now.width - v.width / 2,
                       fy * now.height - v.height / 2);
      [clip scrollToPoint: [clip constrainScrollPoint: o]];
      [scroll reflectScrolledClipView: clip];
    }
  [self updateZoom];
}

- (void) zoomIn: (id)sender
{
  unsigned i;

  for (i = 0; i < PVZoomCount; i++)
    if (PVZooms[i] > zoom + 0.001)
      {
        [self applyZoom: PVZooms[i] fit: NO];
        return;
      }
}

- (void) zoomOut: (id)sender
{
  int i;

  for (i = PVZoomCount - 1; i >= 0; i--)
    if (PVZooms[i] < zoom - 0.001)
      {
        [self applyZoom: PVZooms[i] fit: NO];
        return;
      }
}

- (void) showContinuous: (id)sender
{
  [pdfCanvas setTwoPages: NO];
  [self applyZoom: zoom fit: fit];
  [self goToPage: currentPage];
}

- (void) showTwoPages: (id)sender
{
  [pdfCanvas setTwoPages: YES];
  [self applyZoom: zoom fit: fit];
  [self goToPage: currentPage];
}

- (void) zoomToFit: (id)sender
{
  fitWidth = NO;
  [self applyZoom: zoom fit: YES];
}

/* Text pages read best as wide as the window allows, scrolling down
   through them; this stays as the window is resized, as Fit does. */
- (void) zoomToFitWidth: (id)sender
{
  fitWidth = isPDF;
  [self applyZoom: zoom fit: YES];
}

- (void) actualSize: (id)sender
{
  [self applyZoom: 1 fit: NO];
}

/* ---- the sidebar ---- */

- (void) toggleSidebar: (id)sender
{
  sidebarShown = !sidebarShown;
  [[NSUserDefaults standardUserDefaults] setBool: sidebarShown
                                          forKey: PVSidebarKey];
  [toolbar setSidebarOn: sidebarShown];
  [self layoutViews];
}

/* Thumbnails and the table of contents take turns in the sidebar;
   asking for either shows the sidebar if it was hidden. */
- (void) showContents: (BOOL)flag
{
  contentsShown = flag && isPDF;
  /* Choosing either ends a search, whose results had their place. */
  if ([self searching])
    {
      [toolbar setSearchText: @""];
      [self runSearch];
    }
  if (contentsShown)
    [self readOutline];
  [self placeSideView];
  if (!sidebarShown)
    [self toggleSidebar: nil];
  else
    [self layoutViews];
  [window makeFirstResponder: [sideScroll documentView]];
}

/* A PDF being searched shows its matches in the sidebar until the
   search is cleared, as the thumbnails or the contents did before. */
- (BOOL) searching
{
  return isPDF && [query length] > 0;
}

- (void) placeSideView
{
  NSView *v = [self searching] ? (NSView *) results
    : contentsShown ? (NSView *) contents : (NSView *) sidebar;

  if ([sideScroll documentView] == v)
    return;
  [sideScroll setDocumentView: v];
  [self layoutViews];
  /* The page shown may have changed while the thumbnails were away. */
  if (v == sidebar)
    [sidebar revealSelected];
  else if (v == contents)
    [contents setCurrentPage: currentPage];
}

- (NSUInteger) resultsCount
{
  return [matches count];
}

- (NSString *) resultsPageLabel: (NSUInteger)i
{
  return [NSString stringWithFormat: @"Page %d",
                   ((PVMatch *) [matches objectAtIndex: i])->page + 1];
}

/* About forty characters before the match and sixty after, on one line,
   from the page's text around the match's first glyph. */
- (NSString *) resultsContext: (NSUInteger)i match: (NSRange *)range
{
  NSNumber *key = [NSNumber numberWithUnsignedInteger: i];
  NSArray *known = [contexts objectForKey: key];
  PVMatch *m = [matches objectAtIndex: i];
  PVPageText *t;
  NSMutableString *s;
  NSRange found;
  int g, from;

  if (known != nil)
    {
      *range = [[known objectAtIndex: 1] rangeValue];
      return [known objectAtIndex: 0];
    }
  *range = NSMakeRange (0, [query length]);
  t = [pdf textOfPage: m->page];
  g = t == nil ? -1 : [t glyphNearest:
                           NSMakePoint (NSMinX (m->rect) + 0.5,
                                        NSMidY (m->rect))];
  if (g < 0)
    return query;
  from = MAX (0, g - 40);
  s = [NSMutableString string];
  if (g > from)
    {
      [s appendString: [t stringFrom: from to: g - 1]];
      if (t->text.flags[g - 1] & (PVGlyphSpace | PVGlyphLine))
        [s appendString: @" "];
    }
  found = NSMakeRange ([s length], 0);
  [s appendString: [t stringFrom: g
                               to: MIN (t->text.count - 1,
                                        g + (int) [query length] + 60)]];
  [s replaceOccurrencesOfString: @"\n" withString: @" "
                        options: 0 range: NSMakeRange (0, [s length])];
  /* The match where its glyph is, else wherever the text has it. */
  found = [s rangeOfString: query
                   options: NSCaseInsensitiveSearch | NSAnchoredSearch
                     range: NSMakeRange (found.location,
                                         [s length] - found.location)];
  if (found.location == NSNotFound)
    found = [s rangeOfString: query options: NSCaseInsensitiveSearch];
  *range = found;
  [contexts setObject: [NSArray arrayWithObjects:
                                  s, [NSValue valueWithRange: found], nil]
               forKey: key];
  return s;
}

- (void) resultsChose: (NSUInteger)i
{
  [self showMatch: (NSInteger) i];
}

- (void) showThumbnails: (id)sender
{
  [self showContents: NO];
}

- (void) showTableOfContents: (id)sender
{
  [self showContents: YES];
}

/* Where each page of the opened file is now, for the outline's entries:
   pages move, turn, go and come back with every edit. */
- (void) mapOutlinePages
{
  NSMutableDictionary *map = [NSMutableDictionary dictionary];
  NSArray *now = [pdf pages];
  NSUInteger i;

  for (i = 0; i < [now count]; i++)
    {
      PVPage *page = [now objectAtIndex: i];
      NSNumber *number;

      if ([page file] != outlineFile)
        continue;
      number = [NSNumber numberWithUnsignedInteger:
                           [[[[outlineFile pages] objectAtIndex: [page index]]
                              ref] number]];
      /* A page pasted twice: its first place. */
      if ([map objectForKey: number] == nil)
        [map setObject: [NSNumber numberWithUnsignedInteger: i]
                forKey: number];
    }
  outlinePages = map;
}

/* The outline is that of the file opened, read when first shown and
   again after a save, which reopens the document from what it wrote. */
- (void) readOutline
{
  PVPDFFile *f = [pdf primaryFile];

  if (f != outlineFile)
    {
      outlineFile = f;
      [self mapOutlinePages];
      [contents setItems: [PVPDFOutlineItem outlineOfFile: f]];
      return;
    }
  [self mapOutlinePages];
  [contents reload];
}

- (NSInteger) contentsPageOfItem: (PVPDFOutlineItem *)item
{
  NSNumber *i;

  if ([item pageObject] == 0)
    return -1;
  i = [outlinePages objectForKey:
                      [NSNumber numberWithUnsignedInteger: [item pageObject]]];
  return i != nil ? [i integerValue] : -1;
}

- (void) contentsChose: (PVPDFOutlineItem *)item
{
  NSInteger page = [self contentsPageOfItem: item];

  if (page >= 0)
    [self goToPage: (int) page];
}

- (NSUInteger) sidebarCount
{
  return isPDF ? (NSUInteger) [pdf pageCount] : [shown count];
}

- (void) queueThumbnail: (id)key
{
  if ([thumbQueue containsObject: key])
    return;
  [thumbQueue addObject: key];
  if ([thumbQueue count] == 1)
    [self performSelector: @selector(makeThumbnail) withObject: nil
               afterDelay: 0];
}

/* One thumbnail at a time, between events, so the window keeps up. */
- (void) makeThumbnail
{
  id key;

  if ([thumbQueue count] == 0)
    return;
  key = [thumbQueue objectAtIndex: 0];
  [thumbQueue removeObjectAtIndex: 0];
  if (isPDF)
    {
      /* Queued as the page itself: it may have moved since. */
      NSBitmapImageRep *rep = [pdf thumbnailOfPageObject: key];

      if (rep != nil)
        {
          NSImage *img = [[NSImage alloc]
                           initWithSize:
                             NSMakeSize ([rep pixelsWide],
                                         [rep pixelsHigh])];

          [img addRepresentation: rep];
          [pageThumbs setObject: img forKey: [pdf keyOfPageObject: key]];
        }
      [sidebar setNeedsDisplay: YES];
    }
  else
    {
      NSBitmapImageRep *rep = [key isEqual: path] && bitmap != nil
        ? bitmap : [PVImage readBitmapAtPath: key];
      NSImage *img = nil;
      NSSize size = NSMakeSize (96, 64);

      if (rep != nil)
        {
          rep = [PVImage thumbnailOf: rep side: 120];
          img = [[NSImage alloc]
                  initWithSize:
                    NSMakeSize ([rep pixelsWide],
                                [rep pixelsHigh])];
          [img addRepresentation: rep];
          size = NSMakeSize ([rep pixelsWide], [rep pixelsHigh]);
        }
      else
        img = [[NSImage alloc] initWithSize:
                                 NSMakeSize (1, 1)];
      [thumbs setObject: img forKey: key];
      [thumbSizes setObject: [NSValue valueWithSize: size] forKey: key];
      [sidebar reload];
    }
  if ([thumbQueue count] > 0)
    [self performSelector: @selector(makeThumbnail) withObject: nil
               afterDelay: 0.01];
}

- (NSImage *) sidebarThumbnail: (NSUInteger)i
{
  if (isPDF)
    {
      NSImage *img = [pageThumbs objectForKey: [pdf keyOfPage: (int) i]];

      if (img == nil && i < [[pdf pages] count])
        [self queueThumbnail: [[pdf pages] objectAtIndex: i]];
      return img;
    }
  else
    {
      NSString *p = [shown objectAtIndex: i];
      NSImage *img = [thumbs objectForKey: p];

      if (img == nil)
        [self queueThumbnail: p];
      return img;
    }
}

- (NSSize) sidebarThumbnailSize: (NSUInteger)i
{
  NSSize s;
  double f;

  if (isPDF)
    {
      s = [pdf sizeOfPage: (int) i];
      f = 84.0 / MAX (s.width, 1);
      if (s.height * f > 120)
        f = 120.0 / s.height;
      return NSMakeSize (floor (s.width * f), floor (s.height * f));
    }
  else
    {
      NSValue *v = [thumbSizes objectForKey: [shown objectAtIndex: i]];

      s = v != nil ? [v sizeValue] : NSMakeSize (96, 64);
      f = MIN (120.0 / MAX (s.width, 1), 80.0 / MAX (s.height, 1));
      f = MIN (f, 1.0);
      return NSMakeSize (MAX (8, floor (s.width * f)),
                         MAX (8, floor (s.height * f)));
    }
}

- (NSString *) sidebarLabel: (NSUInteger)i
{
  if (isPDF)
    return [NSString stringWithFormat: @"%lu", (unsigned long) i + 1];
  return [[shown objectAtIndex: i] lastPathComponent];
}

- (void) goToPage: (int)page
{
  if (page < 0 || page >= [pdf pageCount])
    return;
  currentPage = page;
  [pdfCanvas revealPage: page];
  [self updateStatus];
}

- (void) goToImage: (NSUInteger)i
{
  if (i >= [shown count])
    return;
  if ([[shown objectAtIndex: i] isEqual: path])
    return;
  if (![self canClose])
    {
      [sidebar setSelectedIndex: [shown indexOfObject: path]];
      return;
    }
  [self loadImage: [shown objectAtIndex: i]];
}

- (void) sidebarChose: (NSUInteger)i
{
  if (isPDF)
    [self goToPage: (int) i];
  else
    [self goToImage: i];
}

/* ---- a picture ---- */

- (BOOL) loadImage: (NSString *)p
{
  NSBitmapImageRep *rep = [p isEqual: path] && bitmap != nil
    ? bitmap : [PVImage readBitmapAtPath: p];
  NSDictionary *a;

  if (rep == nil)
    {
      NSBeep ();
      return NO;
    }
  bitmap = rep;
  path = p;
  turned = 0;
  a = [[NSFileManager defaultManager] fileAttributesAtPath: p
                                              traverseLink: YES];
  fileSize = [a fileSize];
  [imageCanvas setBitmap: bitmap];
  [window setTitle: [p lastPathComponent]];
  [window setRepresentedFilename: p];
  [sidebar setSelectedIndex: [shown indexOfObject: p] == NSNotFound
           ? -1 : (NSInteger) [shown indexOfObject: p]];
  [self applyZoom: 1 fit: YES];
  [self updateStatus];
  if (infoPanel != nil && [infoPanel isVisible])
    [self rebuildInfo];
  [[NSNotificationCenter defaultCenter]
    postNotificationName: @"PVViewerOpened" object: self];
  return YES;
}

- (void) step: (int)by
{
  NSUInteger i, n = isPDF ? (NSUInteger) [pdf pageCount] : [shown count];
  NSInteger now;

  if (n == 0)
    return;
  if (isPDF)
    {
      /* Two pages side by side turn together, as a book's do. */
      if ([pdfCanvas twoPages] && (by == 1 || by == -1))
        by = (currentPage / 2 + by) * 2 - currentPage;
      [self goToPage: MAX (0, MIN ((int) n - 1, currentPage + by))];
      return;
    }
  now = [shown indexOfObject: path] == NSNotFound
    ? -1 : (NSInteger) [shown indexOfObject: path];
  i = (NSUInteger) MAX (0, MIN ((NSInteger) n - 1, now + by));
  if ((NSInteger) i != now)
    [self goToImage: i];
}

- (void) goPrevious: (id)sender { [self step: -1]; }
- (void) goNext: (id)sender { [self step: 1]; }
- (void) goFirst: (id)sender { [self step: -100000]; }
- (void) goLast: (id)sender { [self step: 100000]; }

/* The Go to Page panel: "Page [ ] of N", Cancel and Go, laid out as the
   password panel is. The page number, or 0 when cancelled. */
static int
PVAskPage (int current, int count)
{
  /* "Page: [ ] of N" in the middle, 8 between label and field; the
     buttons a group (20) below at the lower right. */
  NSFont *font = METRICS_FONT_SYSTEM_REGULAR_13;
  CGFloat lineHeight = [PVStyle lineHeight: font];
  NSString *ofText = [NSString stringWithFormat: @"of %d", count];
  NSTextField *label = [PVStyle label: @"Page:" font: font
                                color: [PVStyle text]
                            alignment: NSRightTextAlignment];
  NSTextField *of = [PVStyle label: ofText font: font color: [PVStyle text]
                         alignment: NSLeftTextAlignment];
  CGFloat labelWidth = [PVStyle widthOfWidest: @[@"Page:"] font: font];
  CGFloat ofWidth = [PVStyle widthOfWidest: @[ofText] font: font];
  CGFloat rowWidth = labelWidth + METRICS_SPACE_8
    + METRICS_NUMBER_FIELD_WIDTH + METRICS_SPACE_8 + ofWidth;
  NSButton *go = [PVStyle pushButton: @"Go" target: NSApp
                              action: @selector (stopModal) key: @"\r"];
  NSButton *cancel = [PVStyle pushButton: @"Cancel" target: NSApp
                                  action: @selector (abortModal)
                                     key: @"\033"];
  NSArray *buttons = @[go, cancel];
  const CGFloat width = MAX (2 * METRICS_CONTENT_SIDE_MARGIN + rowWidth,
                             [PVStyle widthOfButtons: buttons]);
  const CGFloat height = METRICS_CONTENT_TOP_MARGIN
    + METRICS_TEXT_INPUT_FIELD_HEIGHT + METRICS_SPACE_20
    + METRICS_BUTTON_HEIGHT + METRICS_CONTENT_BOTTOM_MARGIN;
  NSPanel *panel = [[NSPanel alloc]
    initWithContentRect: NSMakeRect (0, 0, width, height)
              styleMask: NSTitledWindowMask
                backing: NSBackingStoreBuffered
                  defer: NO];
  NSView *cv = [panel contentView];
  CGFloat fieldY = height - METRICS_CONTENT_TOP_MARGIN
    - METRICS_TEXT_INPUT_FIELD_HEIGHT;
  CGFloat labelY = fieldY + floor ((METRICS_TEXT_INPUT_FIELD_HEIGHT
                                    - lineHeight) / 2);
  CGFloat x = floor ((width - rowWidth) / 2);
  NSTextField *field;
  int page = 0;

  [label setFrame: NSMakeRect (x, labelY, labelWidth, lineHeight)];
  x += labelWidth + METRICS_SPACE_8;
  field = [[NSTextField alloc]
            initWithFrame: NSMakeRect (x, fieldY, METRICS_NUMBER_FIELD_WIDTH,
                                       METRICS_TEXT_INPUT_FIELD_HEIGHT)];
  [field setFont: font];
  x += METRICS_NUMBER_FIELD_WIDTH + METRICS_SPACE_8;
  [of setFrame: NSMakeRect (x, labelY, ofWidth, lineHeight)];
  [panel setTitle: @"Go to Page"];
  [field setStringValue: [NSString stringWithFormat: @"%d", current]];
  [cv addSubview: label];
  [cv addSubview: field];
  [cv addSubview: of];
  [PVStyle placeButtons: buttons inView: cv];
  [panel center];
  [panel makeFirstResponder: field];
  [field selectText: nil];
  if ([NSApp runModalForWindow: panel] == NSModalResponseStop)
    page = [field intValue];
  [panel orderOut: nil];
  return page;
}

- (void) goToPageNumber: (id)sender
{
  int page;

  if (!isPDF)
    return;
  page = PVAskPage (currentPage + 1, [pdf pageCount]);
  if (page <= 0)
    return;
  /* A number past the end goes to the last page, as paging does. */
  [self goToPage: MIN (page, [pdf pageCount]) - 1];
  [window makeFirstResponder: pdfCanvas];
}

- (void) rotateBy: (int)q
{
  if (isPDF)
    {
      NSIndexSet *chosen = [self chosenPages];

      if (![self mayEditPages: [pdf pages]])
        return;
      [self changePages: [PVPageList pages: [pdf pages]
                             turningIndexes: chosen by: q]
             actionName: q < 0 ? @"Rotate Left" : @"Rotate Right"
              selecting: chosen];
      return;
    }
  bitmap = [PVImage bitmap: bitmap rotated: q];
  turned = ((turned + q) % 4 + 4) % 4;
  [imageCanvas setBitmap: bitmap];
  [thumbs removeObjectForKey: path];
  [thumbSizes removeObjectForKey: path];
  [sidebar reload];
  [self applyZoom: zoom fit: fit];
  [self updateStatus];
  [window setDocumentEdited: turned != 0];
}

- (void) rotateLeft: (id)sender { [self rotateBy: -1]; }
- (void) rotateRight: (id)sender { [self rotateBy: 1]; }

/* Writes the turned picture over the file, in its own format. */
- (BOOL) saveTurned
{
  PVFormat f = [PVImage formatForPath: path];
  NSData *data = nil;

  if (f != PVFormatOther)
    data = [PVImage dataForBitmap: bitmap format: f quality: 0.92];
  /* A photo keeps when and with what it was taken. */
  if (data != nil && f == PVFormatJPEG)
    data = [PVImage JPEG: data withExifOf: path];
  if (data == nil)
    {
      NSRunAlertPanel (@"The picture couldn't be saved.",
                       @"Preview can't write %@ pictures. Use Export to save "
                       @"a copy in another format.", @"OK", nil, nil,
                       [PVImage formatName: path]);
      return NO;
    }
  if (![data writeToFile: path atomically: YES])
    {
      NSRunAlertPanel (@"The picture couldn't be saved.",
                       @"%@ couldn't be written: you may not have "
                       @"permission to change it.", @"OK", nil, nil,
                       [path lastPathComponent]);
      return NO;
    }
  turned = 0;
  fileSize = [data length];
  [window setDocumentEdited: NO];
  [self updateStatus];
  return YES;
}

/* ---- the pages of a PDF ---- */

- (BOOL) pagesEdited
{
  return isPDF && ![[pdf pages] isEqualToArray: savedPages];
}

/* The pages Rotate, Cut, Copy and Delete act on: those chosen in the
   sidebar, else the one shown. */
- (NSIndexSet *) chosenPages
{
  NSIndexSet *chosen = [sidebar selectedIndexes];

  if ([chosen count] == 0 && [pdf pageCount] > 0)
    chosen = [NSIndexSet indexSetWithIndex: currentPage];
  return chosen;
}

/* NO, after saying why, when some of the pages can't be edited. */
- (BOOL) mayEditPages: (NSArray *)somePages
{
  NSString *why = [pdf whyPagesCannotBeEdited: somePages];

  if (why == nil)
    return YES;
  NSRunAlertPanel (@"Preview can't change these pages.", @"%@", @"OK", nil,
                   nil, why);
  return NO;
}

/* Every page edit goes through here: the old list is what undo puts
   back, with the pages that were chosen then. */
- (void) changePages: (NSArray *)newPages
          actionName: (NSString *)name
           selecting: (NSIndexSet *)chosen
{
  NSArray *old = [pdf pages];
  NSIndexSet *oldChosen = [sidebar selectedIndexes];

  [[undo prepareWithInvocationTarget: self] changePages: old
                                             actionName: name
                                              selecting: oldChosen];
  [undo setActionName: name];
  [pdf setPages: newPages];
  if ([chosen count] > 0)
    {
      [sidebar setSelectedIndexes: chosen];
      [self goToPage: (int) [chosen firstIndex]];
    }
}

- (NSUndoManager *) windowWillReturnUndoManager: (NSWindow *)w
{
  return undo;
}

/* ---- the sidebar's Edit menu ---- */

- (BOOL) sidebarEditsPages
{
  return isPDF;
}

- (void) deleteChosenPages
{
  NSIndexSet *chosen = [self chosenPages];
  NSUInteger next;

  if ([chosen count] == 0 || ![self mayEditPages: [pdf pages]])
    return;
  if ([chosen count] >= [[pdf pages] count])
    {
      NSRunAlertPanel (@"Preview can't delete every page.",
                       @"A PDF needs at least one page.", @"OK", nil, nil);
      return;
    }
  /* The page after the deleted ones takes their place. */
  next = [chosen firstIndex];
  if (next >= [[pdf pages] count] - [chosen count])
    next = [[pdf pages] count] - [chosen count] - 1;
  [self changePages: [PVPageList pages: [pdf pages] removingIndexes: chosen]
         actionName: [chosen count] == 1 ? @"Delete Page" : @"Delete Pages"
          selecting: [NSIndexSet indexSetWithIndex: next]];
}

/* The chosen pages go on the pasteboard as a PDF of their own, which is
   what any window, of Preview or another program, can paste. */
- (BOOL) copyChosenPages
{
  NSIndexSet *chosen = [self chosenPages];
  NSArray *some = [PVPageList pages: [pdf pages] atIndexes: chosen];
  NSPasteboard *pb = [NSPasteboard generalPasteboard];
  NSError *error = nil;
  NSData *data;

  if ([some count] == 0 || ![self mayEditPages: some])
    return NO;
  data = [pdf PDFDataWithPages: some error: &error];
  if (data == nil)
    {
      NSRunAlertPanel (@"The pages couldn't be copied.", @"%@", @"OK", nil,
                       nil, [error localizedDescription]);
      return NO;
    }
  [pb declareTypes: [NSArray arrayWithObject: NSPDFPboardType] owner: nil];
  [pb setData: data forType: NSPDFPboardType];
  return YES;
}

- (void) cutChosenPages
{
  NSIndexSet *chosen = [self chosenPages];
  NSUInteger next;

  if ([chosen count] >= [[pdf pages] count])
    {
      NSRunAlertPanel (@"Preview can't cut every page.",
                       @"A PDF needs at least one page. Use Copy instead.",
                       @"OK", nil, nil);
      return;
    }
  if (![self mayEditPages: [pdf pages]] || ![self copyChosenPages])
    return;
  next = [chosen firstIndex];
  if (next >= [[pdf pages] count] - [chosen count])
    next = [[pdf pages] count] - [chosen count] - 1;
  [self changePages: [PVPageList pages: [pdf pages] removingIndexes: chosen]
         actionName: [chosen count] == 1 ? @"Cut Page" : @"Cut Pages"
          selecting: [NSIndexSet indexSetWithIndex: next]];
}

/* Inserts pages from elsewhere before index, chosen, as one step. */
- (BOOL) insertPages: (NSArray *)more
             atIndex: (NSUInteger)at
          actionName: (NSString *)name
{
  NSIndexSet *added = nil;
  NSArray *now;

  if ([more count] == 0 || ![self mayEditPages: [pdf pages]])
    return NO;
  now = [PVPageList pages: [pdf pages] inserting: more atIndex: at
               newIndexes: &added];
  [self changePages: now actionName: name selecting: added];
  return YES;
}

/* Pasted pages go after the last chosen page. */
- (void) pastePages
{
  NSPasteboard *pb = [NSPasteboard generalPasteboard];
  NSArray *pasted = [PVPDFDocument pagesOfPDFData:
                                     [pb dataForType: NSPDFPboardType]];
  NSIndexSet *chosen = [sidebar selectedIndexes];

  if ([pasted count] == 0)
    {
      NSRunAlertPanel (@"The pages couldn't be pasted.",
                       @"What was copied isn't a PDF Preview can read.",
                       @"OK", nil, nil);
      return;
    }
  [self insertPages: pasted
            atIndex: [chosen count] > 0 ? [chosen lastIndex] + 1
                                        : [[pdf pages] count]
         actionName: [pasted count] == 1 ? @"Paste Page" : @"Paste Pages"];
}

/* Every page of the PDFs chosen goes after the last chosen page, as a
   paste does, so a document can be put together from several files. */
- (void) insertPagesFromFile: (id)sender
{
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  NSIndexSet *chosen = [sidebar selectedIndexes];

  if (!isPDF || ![self mayEditPages: [pdf pages]])
    return;
  [panel setAllowsMultipleSelection: YES];
  [panel setTitle: @"Insert Pages"];
  if ([panel runModalForDirectory: [path stringByDeletingLastPathComponent]
                             file: nil
                            types: [NSArray arrayWithObject: @"pdf"]]
      != NSOKButton)
    return;
  (void) [self sidebarInsertFiles: [panel filenames]
                           before: [chosen count] > 0 ? [chosen lastIndex] + 1
                                                      : [[pdf pages] count]];
}

/* ---- dragging thumbnails ---- */

- (void) sidebarMovePages: (NSIndexSet *)indexes before: (NSUInteger)index
{
  NSIndexSet *moved = nil;
  NSArray *now;

  if ([indexes count] == 0 || ![self mayEditPages: [pdf pages]])
    return;
  now = [PVPageList pages: [pdf pages] movingIndexes: indexes before: index
               newIndexes: &moved];
  /* Dropped where they were: nothing to undo. */
  if ([now isEqualToArray: [pdf pages]])
    return;
  [self changePages: now
         actionName: [indexes count] == 1 ? @"Move Page" : @"Move Pages"
          selecting: moved];
}

- (NSData *) sidebarPDFDataOfPages: (NSIndexSet *)indexes
{
  return [pdf PDFDataWithPages: [PVPageList pages: [pdf pages]
                                        atIndexes: indexes]
                         error: NULL];
}

- (BOOL) sidebarInsertPDFData: (NSData *)data before: (NSUInteger)index
{
  NSArray *more = [PVPDFDocument pagesOfPDFData: data];

  return [self insertPages: more atIndex: index
                actionName: [more count] == 1 ? @"Insert Page"
                                              : @"Insert Pages"];
}

/* PDF files dropped from the file viewer: all their pages. */
- (BOOL) sidebarInsertFiles: (NSArray *)paths before: (NSUInteger)index
{
  NSMutableArray *more = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [paths count]; i++)
    {
      NSString *p = [paths objectAtIndex: i];
      BOOL locked = NO;
      NSArray *some;

      if (![PVImage isPDFPath: p])
        continue;
      some = [PVPDFDocument pagesOfPDFAtPath: p locked: &locked];
      if (some == nil)
        {
          NSRunAlertPanel (@"The pages couldn't be inserted.",
                           locked ? @"%@ is locked with a password."
                                  : @"%@ is damaged, or isn't a PDF.",
                           @"OK", nil, nil, [p lastPathComponent]);
          return NO;
        }
      [more addObjectsFromArray: some];
    }
  return [self insertPages: more atIndex: index
                actionName: [more count] == 1 ? @"Insert Page"
                                              : @"Insert Pages"];
}

- (void) sidebarPerform: (SEL)action
{
  if (!isPDF)
    return;
  if (action == @selector(delete:))
    [self deleteChosenPages];
  else if (action == @selector(copy:))
    (void) [self copyChosenPages];
  else if (action == @selector(cut:))
    [self cutChosenPages];
  else if (action == @selector(paste:))
    [self pastePages];
}

- (BOOL) sidebarValidates: (SEL)action
{
  NSUInteger chosen = [[self chosenPages] count];

  if (!isPDF)
    return NO;
  if (action == @selector(delete:) || action == @selector(cut:))
    return chosen > 0 && chosen < [[pdf pages] count];
  if (action == @selector(copy:))
    return chosen > 0;
  if (action == @selector(paste:))
    return [[NSPasteboard generalPasteboard]
             availableTypeFromArray:
               [NSArray arrayWithObject: NSPDFPboardType]] != nil;
  return NO;
}

/* After every edit, undo, redo and save: the pages are a new list. */
- (void) pagesChanged: (NSNotification *)n
{
  int page = MIN (currentPage, [pdf pageCount] - 1);

  [pdfCanvas clearSelection];
  [sidebar reload];
  if (contentsShown)
    [self readOutline];
  /* Matches name pages by position, which has changed. */
  if ([query length] > 0)
    {
      query = nil;
      [self runSearch];
    }
  [self applyZoom: zoom fit: fit];
  [self goToPage: MAX (0, page)];
  [window setDocumentEdited: [self pagesEdited]];
  if (infoPanel != nil && [infoPanel isVisible])
    [self rebuildInfo];
}

- (BOOL) savePDFTo: (NSString *)to
{
  NSError *error = nil;

  if (![pdf saveToPath: to error: &error])
    {
      NSRunAlertPanel (@"The PDF couldn't be saved.", @"%@", @"OK", nil, nil,
                       [error localizedDescription]);
      return NO;
    }
  path = [pdf path];
  savedPages = [pdf pages];
  [window setDocumentEdited: NO];
  [self updateStatus];
  return YES;
}

- (void) saveDocument: (id)sender
{
  if (isPDF)
    {
      if ([self pagesEdited])
        [self savePDFTo: path];
      return;
    }
  if (turned != 0)
    [self saveTurned];
}

- (void) saveDocumentAs: (id)sender
{
  NSSavePanel *panel = [NSSavePanel savePanel];

  if (!isPDF)
    return;
  [panel setTitle: @"Save As"];
  [panel setAllowedFileTypes: [NSArray arrayWithObject: @"pdf"]];
  if ([panel runModalForDirectory: [path stringByDeletingLastPathComponent]
                             file: [path lastPathComponent]] != NSOKButton)
    return;
  [self savePDFTo: [[panel filename] stringByStandardizingPath]];
}

/* The chosen pages become a PDF of their own; the open document stays
   as it is, so taking a chapter out of a long file needs no undo. */
- (void) saveChosenPagesAs: (id)sender
{
  NSArray *some = [PVPageList pages: [pdf pages]
                          atIndexes: [self chosenPages]];
  NSSavePanel *panel = [NSSavePanel savePanel];
  NSString *name = [[[path lastPathComponent] stringByDeletingPathExtension]
                     stringByAppendingString: @" (pages).pdf"];
  NSError *error = nil;
  NSData *data;

  if (!isPDF || [some count] == 0 || ![self mayEditPages: some])
    return;
  [panel setTitle: @"Save Selected Pages"];
  [panel setAllowedFileTypes: [NSArray arrayWithObject: @"pdf"]];
  if ([panel runModalForDirectory: [path stringByDeletingLastPathComponent]
                             file: name] != NSOKButton)
    return;
  data = [pdf PDFDataWithPages: some error: &error];
  if (data == nil
      || ![data writeToFile: [[panel filename] stringByStandardizingPath]
                    options: NSDataWritingAtomic error: &error])
    {
      NSRunAlertPanel (@"The pages couldn't be saved.", @"%@", @"OK", nil,
                       nil, [error localizedDescription]);
    }
}

- (BOOL) canClose
{
  int answer;

  if (isPDF)
    {
      if (![self pagesEdited])
        return YES;
      /* The theme puts the default button at the right, the alternate
         left of it and the other one leftmost; the order wanted is
         Don't Save, Cancel, Save, so Cancel goes in as the alternate. */
      answer = NSRunAlertPanel ([NSString stringWithFormat:
                                            @"Do you want to save the changes "
                                          @"you made to %@?",
                                          PVQuoted ([path lastPathComponent])],
                                @"Your changes will be lost if you don't "
                                @"save them.",
                                @"Save", @"Cancel", @"Don't Save");
      if (answer == NSAlertDefaultReturn)
        return [self savePDFTo: path];
      if (answer == NSAlertOtherReturn)
        {
          [window setDocumentEdited: NO];
          savedPages = [pdf pages];
          return YES;
        }
      return NO;
    }
  if (turned == 0)
    return YES;
  answer = NSRunAlertPanel ([NSString stringWithFormat:
                                        @"Do you want to keep %@ turned?",
                                      PVQuoted ([path lastPathComponent])],
                            @"Preview saves it turned. If you don't save it, "
                            @"it stays as it was.",
                            @"Save", @"Cancel", @"Don't Save");
  if (answer == NSAlertDefaultReturn)
    return [self saveTurned];
  if (answer == NSAlertOtherReturn)
    {
      turned = 0;
      [window setDocumentEdited: NO];
      return YES;
    }
  return NO;
}

- (BOOL) windowShouldClose: (id)sender
{
  return [self canClose];
}

- (void) windowWillClose: (NSNotification *)n
{
  if ([n object] != window)
    return;
  [NSObject cancelPreviousPerformRequestsWithTarget: self];
  [infoPanel close];
  /* The toolbar may live on a little after the window (the gui library
     keeps every toolbar in a list until its last release), so its
     controls are cut off from this viewer now. */
  [toolbar invalidate];
  [window setToolbar: nil];
  [[NSNotificationCenter defaultCenter]
    postNotificationName: PVViewerClosedNotification object: self];
}

- (void) copy: (id)sender
{
  NSPasteboard *pb = [NSPasteboard generalPasteboard];

  if (isPDF || bitmap == nil)
    return;
  [pb declareTypes: [NSArray arrayWithObject: NSTIFFPboardType] owner: nil];
  [pb setData: [bitmap TIFFRepresentation] forType: NSTIFFPboardType];
}

/* ---- the status bar and the title ---- */

- (void) updateStatus
{
  if (isPDF)
    {
      NSString *right = nil;
      int n = [pdf pageCount];

      if ([query length] > 0)
        right = [matches count] == 0
          ? [NSString stringWithFormat: @"No matches for %@",
                      PVQuoted (query)]
          : [NSString stringWithFormat: @"%lu %@ for %@",
                      (unsigned long) [matches count],
                      [matches count] == 1 ? @"match" : @"matches",
                      PVQuoted (query)];
      [status setLeft: [NSArray arrayWithObjects:
                                  [NSString stringWithFormat:
                                              @"Page %d of %d",
                                            currentPage + 1, n],
                                PVPaperDescription ([pdf unturnedSizeOfPage:
                                                           currentPage]),
                                nil]
                right: right];
      [window setTitle: [NSString stringWithFormat: @"%@ - page %d of %d",
                                  [path lastPathComponent],
                                  currentPage + 1, n]];
      [window setRepresentedFilename: path];
      [sidebar setSelectedIndex: currentPage];
      [contents setCurrentPage: currentPage];
      return;
    }
  {
    NSUInteger i = [shown indexOfObject: path];
    NSString *where = [[path stringByDeletingLastPathComponent]
                        lastPathComponent];
    NSString *right;

    if (i == NSNotFound)
      right = [NSString stringWithFormat: @"%lu in %@",
                        (unsigned long) [shown count], where];
    else
      right = [NSString stringWithFormat: @"%lu of %lu in %@",
                        (unsigned long) i + 1, (unsigned long) [shown count],
                        where];
    [status setLeft: [NSArray arrayWithObjects:
                                [NSString stringWithFormat:
                                            @"%ld × %ld pixels",
                                          (long) [bitmap pixelsWide],
                                          (long) [bitmap pixelsHigh]],
                              [NSString stringWithFormat: @"%@ · %@",
                                        [PVImage formatName: path],
                                        [PVStyle sizeString: fileSize]],
                              nil]
              right: right];
  }
}

- (void) scrolled: (NSNotification *)n
{
  [self pagesScrolled];
}

- (void) pagesScrolled
{
  int page;

  if (!isPDF)
    return;
  page = [pdfCanvas pageAt: [pdfCanvas visibleRect]];
  /* Of two pages side by side, the one gone to stays the current one. */
  if ([pdfCanvas twoPages] && page / 2 == currentPage / 2)
    return;
  if (page != currentPage)
    {
      currentPage = page;
      [self updateStatus];
    }
}

/* ---- searching ---- */

- (void) searchFor: (NSString *)text
{
  [toolbar setSearchText: text];
  [NSObject cancelPreviousPerformRequestsWithTarget: self
                                           selector: @selector(runSearch)
                                             object: nil];
  [self performSelector: @selector(runSearch) withObject: nil
             afterDelay: 0.3];
}

- (void) showMatch: (NSInteger)i
{
  if ([matches count] == 0)
    {
      matchIndex = -1;
      [pdfCanvas setMatches: matches current: -1];
      [toolbar setMatchText: [query length] > 0 ? @"0 of 0" : nil];
      return;
    }
  matchIndex = (i % (NSInteger) [matches count] + [matches count])
    % [matches count];
  [pdfCanvas setMatches: matches current: matchIndex];
  [pdfCanvas revealMatch: [matches objectAtIndex: matchIndex]];
  [results setCurrent: matchIndex];
  [toolbar setMatchText: [NSString stringWithFormat: @"%ld of %lu",
                                   (long) matchIndex + 1,
                                   (unsigned long) [matches count]]];
}

- (void) runSearch
{
  NSString *q = [[toolbar searchText]
                  stringByTrimmingCharactersInSet:
                    [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  NSUInteger i;

  if (!isPDF)
    {
      /* Pictures: the sidebar keeps those whose names match. */
      NSMutableArray *keep = [NSMutableArray array];

      filter = q;
      for (i = 0; i < [folder count]; i++)
        {
          NSString *p = [folder objectAtIndex: i];

          if ([q length] == 0
              || [[p lastPathComponent] rangeOfString: q
                                              options: NSCaseInsensitiveSearch]
                   .location != NSNotFound)
            [keep addObject: p];
        }
      shown = keep;
      [sidebar reload];
      [sidebar setSelectedIndex: [shown indexOfObject: path] == NSNotFound
               ? -1 : (NSInteger) [shown indexOfObject: path]];
      [self updateStatus];
      return;
    }
  if ([q isEqual: query])
    return;
  query = q;
  matches = [pdf search: q];
  [contexts removeAllObjects];
  [results setCurrent: -1];
  [self placeSideView];
  [results reload];
  if ([q length] == 0)
    {
      matches = nil;
      [pdfCanvas setMatches: nil current: -1];
      [toolbar setMatchText: nil];
      [self updateStatus];
      return;
    }
  /* The first match from the page shown on. */
  for (i = 0; i < [matches count]; i++)
    if (((PVMatch *) [matches objectAtIndex: i])->page >= currentPage)
      break;
  [self showMatch: i < [matches count] ? (NSInteger) i : 0];
  [self updateStatus];
}

- (void) findNext: (id)sender
{
  if ([matches count] > 0)
    [self showMatch: matchIndex + 1];
}

- (void) findPrevious: (id)sender
{
  if ([matches count] > 0)
    [self showMatch: matchIndex - 1];
}

- (void) find: (id)sender
{
  /* Nowhere to type when the person took the field out of the toolbar. */
  if (![toolbar focusSearchField])
    NSBeep ();
}

/* ---- keys ---- */

- (BOOL) viewKeyDown: (NSEvent *)event
{
  NSString *c = [event charactersIgnoringModifiers];
  unichar k = [c length] > 0 ? [c characterAtIndex: 0] : 0;

  if (isPDF)
    {
      switch (k)
        {
        case NSLeftArrowFunctionKey: [self step: -1]; return YES;
        case NSRightArrowFunctionKey: [self step: 1]; return YES;
        case NSHomeFunctionKey: [self goFirst: nil]; return YES;
        case NSEndFunctionKey: [self goLast: nil]; return YES;
        default: return NO;
        }
    }
  switch (k)
    {
    case NSUpArrowFunctionKey:
    case NSLeftArrowFunctionKey:
      [self step: -1];
      return YES;
    case NSDownArrowFunctionKey:
    case NSRightArrowFunctionKey:
    case ' ':
      [self step: 1];
      return YES;
    case NSHomeFunctionKey: [self goFirst: nil]; return YES;
    case NSEndFunctionKey: [self goLast: nil]; return YES;
    default: return NO;
    }
}

/* ---- the toolbar ---- */

- (void) toolClicked: (PVTool)tool
{
  switch (tool)
    {
    case PVToolSidebar: [self toggleSidebar: nil]; break;
    case PVToolZoomOut: [self zoomOut: nil]; break;
    case PVToolZoomIn: [self zoomIn: nil]; break;
    case PVToolRotate: [self rotateLeft: nil]; break;
    case PVToolInfo: [self showInfo: nil]; break;
    case PVToolSlides: [self startSlideshow: nil]; break;
    case PVToolShare: [self exportDocument: nil]; break;
    case PVToolPreviousMatch: [self findPrevious: nil]; break;
    case PVToolNextMatch: [self findNext: nil]; break;
    default: break;
    }
}

/* ---- Info ---- */

static NSString *
PVDateString (NSDate *d)
{
  NSCalendarDate *c = [NSCalendarDate dateWithTimeIntervalSinceReferenceDate:
                                        [d timeIntervalSinceReferenceDate]];

  return [NSString stringWithFormat: @"%@ %d %@",
                   [c descriptionWithCalendarFormat: @"%A"],
                   (int) [c dayOfMonth],
                   [c descriptionWithCalendarFormat: @"%B %Y, %H:%M"]];
}

- (NSArray *) infoRows
{
  NSMutableArray *rows = [NSMutableArray array];
  NSDictionary *a = [[NSFileManager defaultManager]
                      fileAttributesAtPath: path traverseLink: YES];
  NSString *where = [[path stringByDeletingLastPathComponent]
                      stringByAbbreviatingWithTildeInPath];

  {
    NSMutableArray *parts = [NSMutableArray array];
    NSEnumerator *e = [[where pathComponents] objectEnumerator];
    NSString *c;

    /* "Home › Pictures › Holiday" */
    while ((c = [e nextObject]) != nil)
      {
        if ([c isEqual: @"/"] || [c length] == 0)
          continue;
        [parts addObject: [c hasPrefix: @"~"] ? @"Home" : c];
      }
    where = [parts count] > 0 ? [parts componentsJoinedByString: @" › "]
      : @"/";
  }
#define ROW(k, v) do { if ((v) != nil) [rows addObject: [NSArray arrayWithObjects: (k), (v), nil]]; } while (0)
  if (isPDF)
    {
      NSSize s = [pdf unturnedSizeOfPage: currentPage];
      NSDate *made = [pdf creationDate];
      NSDate *changed = [pdf modificationDate];
      PVPDFFile *file = [pdf primaryFile];

      ROW (@"Pages", ([NSString stringWithFormat: @"%d", [pdf pageCount]]));
      ROW (@"Page size", PVPaperDescription (s));
      ROW (@"Title", [pdf infoForKey: @"Title"]);
      ROW (@"Subject", [pdf infoForKey: @"Subject"]);
      ROW (@"Author", [pdf infoForKey: @"Author"]);
      ROW (@"Keywords", [pdf infoForKey: @"Keywords"]);
      ROW (@"Producer", [pdf infoForKey: @"Producer"]);
      ROW (@"Created with", [pdf infoForKey: @"Creator"]);
      if (made != nil)
        ROW (@"Created", PVDateString (made));
      /* Most files are never changed after they are made: the same
         date twice says nothing. */
      if (changed != nil && (made == nil
                             || fabs ([changed timeIntervalSinceDate: made])
                                  >= 60))
        ROW (@"Modified", PVDateString (changed));
      ROW (@"File size", [PVStyle sizeString: [a fileSize]]);
      ROW (@"Format", ([[file version] length] > 0
                       ? [NSString stringWithFormat: @"PDF %@", [file version]]
                       : @"PDF"));
      /* Why the pages can't be rotated, moved or deleted, before the
         person tries. */
      if ([file encrypted])
        ROW (@"Security", @"Encrypted, can't be edited");
    }
  else
    {
      NSDictionary *exif = [PVImage exifAtPath: path];
      NSString *camera = [exif objectForKey: @"Model"];
      double dpi = [PVImage resolution: bitmap];

      /* The model says which camera ("Pixel 9", "Canon EOS R6"); the
         maker only when there's no model. */
      if (camera == nil)
        camera = [exif objectForKey: @"Make"];
      ROW (@"Dimensions", ([NSString stringWithFormat: @"%ld × %ld pixels",
                                     (long) [bitmap pixelsWide],
                                     (long) [bitmap pixelsHigh]]));
      ROW (@"File size", [PVStyle sizeString: [a fileSize]]);
      ROW (@"Format", [PVImage formatName: path]);
      ROW (@"Color", [PVImage colorDescription: bitmap]);
      ROW (@"Resolution", ([NSString stringWithFormat:
                                       @"%.0f pixels per inch", dpi]));
      if ([exif objectForKey: @"Taken"] != nil)
        ROW (@"Taken", PVDateString ([exif objectForKey: @"Taken"]));
      ROW (@"Camera", camera);
    }
  ROW (@"Where", where);
#undef ROW
  return rows;
}

- (void) rebuildInfo
{
  /* Label and value pairs on 20 px baselines with no lines between
     them, the labels right-aligned 8 from the values, and the margins of
     any dialog. A long value is cut rather than making the panel wider
     than the share of the screen a window may take. */
  NSArray *rows = [self infoRows];
  NSView *content;
  NSFont *font = METRICS_FONT_SYSTEM_REGULAR_13;
  CGFloat lineHeight = [PVStyle lineHeight: font];
  NSMutableArray *keys = [NSMutableArray array];
  NSMutableArray *values = [NSMutableArray array];
  CGFloat labelWidth, valueWidth, y, width, height, widest;
  NSRect frame;
  NSUInteger i;

  for (i = 0; i < [rows count]; i++)
    {
      [keys addObject: [[rows objectAtIndex: i] objectAtIndex: 0]];
      [values addObject: [[rows objectAtIndex: i] objectAtIndex: 1]];
    }
  labelWidth = [PVStyle widthOfWidest: keys font: font];
  valueWidth = [PVStyle widthOfWidest: values font: font];
  widest = floor ([[window screen] visibleFrame].size.width
                  * METRICS_SIZE_SCALE)
    - 2 * METRICS_CONTENT_SIDE_MARGIN - labelWidth - METRICS_SPACE_8;
  valueWidth = MAX (0, MIN (valueWidth, widest));
  width = 2 * METRICS_CONTENT_SIDE_MARGIN + labelWidth + METRICS_SPACE_8
    + valueWidth;
  height = METRICS_CONTENT_TOP_MARGIN + lineHeight
    + ([rows count] > 0 ? ([rows count] - 1) * METRICS_INFO_ROW_SPACING : 0)
    + METRICS_CONTENT_BOTTOM_MARGIN;
  if (infoPanel == nil)
    {
      infoPanel = [[NSPanel alloc]
                    initWithContentRect: NSMakeRect (0, 0, width, height)
                              styleMask: NSTitledWindowMask
                                         | NSClosableWindowMask
                                backing: NSBackingStoreBuffered
                                  defer: NO];
      [infoPanel setReleasedWhenClosed: NO];
      [infoPanel setFloatingPanel: YES];
      [infoPanel setHidesOnDeactivate: YES];
      [infoPanel setBecomesKeyOnlyIfNeeded: YES];
      /* Beside the window, 12 from it, as far right as the screen lets
         it be. */
      frame = [window frame];
      [infoPanel setFrameTopLeftPoint:
                   NSMakePoint (MIN (NSMaxX (frame) + METRICS_SPACE_12,
                                     NSMaxX ([[window screen] visibleFrame])
                                     - width),
                                NSMaxY (frame))];
    }
  else
    {
      frame = [infoPanel frame];
      [infoPanel setContentSize: NSMakeSize (width, height)];
      [infoPanel setFrameTopLeftPoint: NSMakePoint (NSMinX (frame),
                                                    NSMaxY (frame))];
    }
  [infoPanel setTitle: [NSString stringWithFormat: @"Info: %@",
                                 [path lastPathComponent]]];
  content = [[NSView alloc]
              initWithFrame: NSMakeRect (0, 0, width, height)];
  y = height - METRICS_CONTENT_TOP_MARGIN - lineHeight;
  for (i = 0; i < [rows count]; i++)
    {
      NSTextField *key = [PVStyle label: [keys objectAtIndex: i] font: font
                                  color: [PVStyle dim]
                              alignment: NSRightTextAlignment];
      NSTextField *value = [PVStyle label: [values objectAtIndex: i]
                                     font: font color: [PVStyle text]
                                alignment: NSLeftTextAlignment];

      [key setFrame: NSMakeRect (METRICS_CONTENT_SIDE_MARGIN, y,
                                 labelWidth, lineHeight)];
      [value setFrame: NSMakeRect (METRICS_CONTENT_SIDE_MARGIN + labelWidth
                                   + METRICS_SPACE_8, y, valueWidth,
                                   lineHeight)];
      /* Values can be copied, as before. */
      [value setSelectable: YES];
      [[value cell] setLineBreakMode: NSLineBreakByTruncatingTail];
      [content addSubview: key];
      [content addSubview: value];
      y -= METRICS_INFO_ROW_SPACING;
    }
  [infoPanel setContentView: content];
}

- (void) showInfo: (id)sender
{
  if (infoPanel != nil && [infoPanel isVisible])
    {
      [infoPanel orderOut: nil];
      return;
    }
  [self rebuildInfo];
  [infoPanel orderFront: nil];
}

/* ---- Export ---- */

- (void) exportDocument: (id)sender
{
  NSBitmapImageRep *rep = bitmap;
  NSString *label = nil;

  if (isPDF)
    {
      /* A page as a picture: at twice 72 dpi, so 1224 × 1584 for a
         letter page. */
      rep = [pdf renderPage: currentPage dpi: 144];
      if ([pdf pageCount] > 1)
        label = [NSString stringWithFormat: @"Page %d", currentPage + 1];
    }
  if (rep == nil)
    {
      NSBeep ();
      return;
    }
  [PVExport runForWindow: window bitmap: rep path: path pageLabel: label
                 pdfData: [self pagesEdited]
                   ? [pdf PDFDataWithPages: [pdf pages] error: NULL] : nil];
}

/* File > Print…: every page of a PDF (the panel's range picks some), or
   the picture as shown, turned and fitted to the sheet. */
- (void) printDocument: (id)sender
{
  [PVPrint printPDF: isPDF ? pdf : nil
             bitmap: isPDF ? nil : bitmap
           quarters: turned
               name: [path lastPathComponent]
             window: window];
}

/* ---- the slideshow ---- */

- (void) startSlideshow: (id)sender
{
  if (slideshow != nil)
    return;
  if (isPDF)
    slideshow = [[PVSlideshow alloc] initWithPDF: pdf start: currentPage];
  else
    {
      NSUInteger i = [shown indexOfObject: path];

      slideshow = [[PVSlideshow alloc]
                    initWithPaths: shown
                            start: i == NSNotFound ? 0 : i
                          current: bitmap];
    }
  [slideshow start];
}

/* Nothing to do: being the argument kept the object until now. */
- (void) letGo: (id)object
{
}

- (void) slideshowEnded: (NSNotification *)n
{
  if ([n object] != slideshow)
    return;
  /* It is still in the middle of ending, which posted this: it goes
     only once the run loop is back here. */
  [self performSelector: @selector(letGo:) withObject: slideshow
             afterDelay: 0];
  slideshow = nil;
  [window makeKeyAndOrderFront: nil];
  [window makeFirstResponder: [scroll documentView]];
}

/* ---- menus ---- */

- (BOOL) validateMenuItem: (id<NSMenuItem>)item
{
  SEL a = [item action];

  if (a == @selector(toggleSidebar:))
    [item setTitle: sidebarShown ? @"Hide Sidebar" : @"Show Sidebar"];
  if (a == @selector(showThumbnails:))
    [item setState: sidebarShown && !contentsShown
                      ? NSOnState : NSOffState];
  if (a == @selector(showTableOfContents:))
    {
      [item setState: sidebarShown && contentsShown
                        ? NSOnState : NSOffState];
      return isPDF;
    }
  if (a == @selector(saveDocument:))
    return isPDF ? [self pagesEdited] : turned != 0;
  if (a == @selector(showContinuous:) || a == @selector(showTwoPages:))
    {
      [item setState: isPDF && [pdfCanvas twoPages]
                         == (a == @selector(showTwoPages:))
                      ? NSOnState : NSOffState];
      return isPDF;
    }
  if (a == @selector(zoomToFit:))
    [item setState: fit && !fitWidth ? NSOnState : NSOffState];
  if (a == @selector(zoomToFitWidth:))
    {
      [item setState: fit && fitWidth ? NSOnState : NSOffState];
      return isPDF;
    }
  if (a == @selector(saveDocumentAs:) || a == @selector(goToPageNumber:)
      || a == @selector(insertPagesFromFile:)
      || a == @selector(saveChosenPagesAs:))
    return isPDF;
  if (a == @selector(findNext:) || a == @selector(findPrevious:))
    return [matches count] > 0;
  if (a == @selector(copy:))
    return !isPDF;
  return YES;
}

@end
