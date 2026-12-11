/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PVViews.h"
#import "PVStyle.h"
#import "PVPDFDocument.h"
#import <objc/runtime.h>

static void
PVRound (NSRect r, CGFloat radius, NSColor *color)
{
  [color set];
  [[NSBezierPath bezierPathWithRoundedRect: r xRadius: radius
                                   yRadius: radius] fill];
}

/* A soft shadow under a picture or a page, then the rectangle filled
   with what is behind it, so a transparent picture shows that. */
static void
PVShadow (NSRect r, NSColor *behind)
{
  int i;

  for (i = 1; i <= 4; i++)
    PVRound (NSOffsetRect (NSInsetRect (r, -i, -i), 0, i), i + 1,
             [NSColor colorWithCalibratedWhite: 0 alpha: 0.07]);
  [behind set];
  NSRectFill (r);
}

/* ======================================================================== */

/* Every toolbar control is as high as a text field. */
#define PVControlHeight METRICS_TEXT_INPUT_FIELD_HEIGHT

NSString *const PVToolbarIdentifier = @"PreviewToolbar";
NSString *const PVToolbarSidebarItemIdentifier = @"PVToolbarSidebar";
NSString *const PVToolbarZoomItemIdentifier = @"PVToolbarZoom";
NSString *const PVToolbarRotateItemIdentifier = @"PVToolbarRotate";
NSString *const PVToolbarInfoItemIdentifier = @"PVToolbarInfo";
NSString *const PVToolbarSlideshowItemIdentifier = @"PVToolbarSlideshow";
NSString *const PVToolbarExportItemIdentifier = @"PVToolbarExport";
NSString *const PVToolbarMatchesItemIdentifier = @"PVToolbarMatches";
NSString *const PVToolbarSearchItemIdentifier = @"PVToolbarSearch";

/* Where the control and the text of a two-part item are, in its view,
   and where the control of a one-part item is. */
enum { PVItemControlTag = 1, PVItemTextTag = 2 };

/* What the toolbar keeps its delegate under. */
static char PVToolbarDelegateKey;

/* The system's image, small enough for a segment. */
static NSImage *
PVSegmentImage (NSString *name)
{
  NSImage *image = [[PVStyle systemImage: name] copy];
  NSSize s = [image size];

  if (image != nil && (s.width > 16 || s.height > 16))
    {
      [image setScalesWhenResized: YES];
      [image setSize: NSMakeSize (16, 16)];
    }
  return image;
}

static NSSegmentedControl *
PVSegments (NSArray *images, NSArray *tips, NSSegmentSwitchTracking mode,
            id target, SEL action)
{
  NSSegmentedControl *c = [[NSSegmentedControl alloc]
                            initWithFrame:
                              NSMakeRect (0, 0, METRICS_TOOLBAR_SEGMENT_WIDTH,
                                          PVControlHeight)];
  NSUInteger i;

  [c setSegmentCount: [images count]];
  for (i = 0; i < [images count]; i++)
    {
      [c setImage: [images objectAtIndex: i] forSegment: i];
      [c setWidth: METRICS_TOOLBAR_SEGMENT_WIDTH forSegment: i];
      [[c cell] setToolTip: [tips objectAtIndex: i] forSegment: i];
    }
  [[c cell] setTrackingMode: mode];
  [c setTarget: target];
  [c setAction: action];
  /* Fitted to the segments, so each image sits in the middle of an equal
     part (a wider frame gives the rest to the last segment). */
  [c sizeToFit];
  [c setFrameSize: NSMakeSize ([c frame].size.width, PVControlHeight)];
  return c;
}

static NSTextField *
PVToolbarLabel (NSTextAlignment alignment)
{
  return [PVStyle label: @"" font: METRICS_FONT_SYSTEM_REGULAR_11
                  color: [PVStyle text] alignment: alignment];
}

/* A control alone in a plain view of its size. The toolbar sizes a
   control it holds directly to fit each time it lays out, and drops it
   when that makes it taller than the bar, as showing a hidden toolbar
   does; a plain view is left as it is. */
static NSView *
PVHolder (NSControl *control)
{
  NSSize size = [control frame].size;
  NSView *holder = [[NSView alloc]
                     initWithFrame: NSMakeRect (0, 0, size.width,
                                                size.height)];

  [control setTag: PVItemControlTag];
  [control setFrameOrigin: NSZeroPoint];
  [control setAutoresizingMask: NSViewWidthSizable];
  [holder addSubview: control];
  [holder setAutoresizesSubviews: YES];
  return holder;
}

/* A control and its text side by side in one item, 8 apart, so the text
   stays with its control wherever the item goes; the text on the side
   textFirst says, and as wide as the item leaves it. */
static NSView *
PVControlWithText (NSControl *control, NSTextField *text, CGFloat textWidth,
                   BOOL textFirst)
{
  NSFont *font = METRICS_FONT_SYSTEM_REGULAR_11;
  CGFloat lineHeight = [PVStyle lineHeight: font];
  CGFloat controlWidth = [control frame].size.width;
  NSView *pair = [[NSView alloc]
                   initWithFrame: NSMakeRect (0, 0, controlWidth
                                              + METRICS_SPACE_8 + textWidth,
                                              PVControlHeight)];
  CGFloat textY = floor ((PVControlHeight - lineHeight) / 2);

  [control setTag: PVItemControlTag];
  [text setTag: PVItemTextTag];
  [text setAutoresizingMask: NSViewWidthSizable];
  if (textFirst)
    {
      [text setFrame: NSMakeRect (0, textY, textWidth, lineHeight)];
      [control setFrameOrigin: NSMakePoint (textWidth + METRICS_SPACE_8, 0)];
      [control setAutoresizingMask: NSViewMinXMargin];
    }
  else
    {
      [control setFrameOrigin: NSZeroPoint];
      [control setAutoresizingMask: NSViewMaxXMargin];
      [text setFrame: NSMakeRect (controlWidth + METRICS_SPACE_8, textY,
                                  textWidth, lineHeight)];
    }
  [pair addSubview: control];
  [pair addSubview: text];
  [pair setAutoresizesSubviews: YES];
  return pair;
}

/* What a field shows: while it is being typed in, the control itself
   has the text only from the end of the typing on. */
static NSString *
PVFieldText (NSControl *field)
{
  NSText *editor = [field currentEditor];

  return editor != nil ? [editor string] : [field stringValue];
}

/* The segment clicked. The gui library leaves a momentary segment
   selected after the click, so it would stay lit as if it were a switch. */
static NSInteger
PVTakeSegment (NSSegmentedControl *control)
{
  NSInteger i = [control selectedSegment];

  if (i >= 0)
    {
      [control setSelected: NO forSegment: i];
    }
  return i;
}

@implementation PVToolbar

- (id) initWithOwner: (id<PVViewsOwner>)o
{
  if ((self = [super init]) != nil)
    {
      NSString *configKey = [@"NSToolbar Config "
                              stringByAppendingString: PVToolbarIdentifier];

      owner = o;
      zoomText = @"100%";
      searchText = @"";
      toolbar = [[NSToolbar alloc] initWithIdentifier: PVToolbarIdentifier];
      [toolbar setAllowsUserCustomization: YES];
      [toolbar setAutosavesConfiguration: YES];
      /* The controls only, as the strip showed them, until the person
         picks another mode, which the saved configuration then keeps. */
      if ([[NSUserDefaults standardUserDefaults] objectForKey: configKey]
          == nil)
        {
          [toolbar setDisplayMode: NSToolbarDisplayModeIconOnly];
        }
      [toolbar setDelegate: (id) self];
      /* NSToolbar keeps its delegate unretained, but may outlive the
         window: the gui library keeps every toolbar in a list until its
         last release, and a new toolbar with the same identifier takes
         its items from the first one there. So the toolbar keeps this
         delegate, which can still answer it after the window is gone,
         rather than losing its items to a nil delegate. */
      objc_setAssociatedObject (toolbar, &PVToolbarDelegateKey, self,
                                OBJC_ASSOCIATION_RETAIN);
    }
  return self;
}

- (void) invalidate
{
  /* The controls go on with the toolbar, which may live a little longer
     than the window; they must not reach the closed viewer. The toolbar
     keeps this object, so letting go of it here breaks the cycle. */
  owner = nil;
  toolbar = nil;
}

- (NSToolbar *) toolbar
{
  return toolbar;
}

+ (NSArray *) defaultItemIdentifiers
{
  return @[PVToolbarSidebarItemIdentifier, PVToolbarZoomItemIdentifier,
           PVToolbarRotateItemIdentifier, PVToolbarInfoItemIdentifier,
           PVToolbarSlideshowItemIdentifier, PVToolbarExportItemIdentifier,
           NSToolbarFlexibleSpaceItemIdentifier,
           PVToolbarMatchesItemIdentifier, PVToolbarSearchItemIdentifier];
}

+ (NSArray *) allowedItemIdentifiers
{
  return @[PVToolbarSidebarItemIdentifier, PVToolbarZoomItemIdentifier,
           PVToolbarRotateItemIdentifier, PVToolbarInfoItemIdentifier,
           PVToolbarSlideshowItemIdentifier, PVToolbarExportItemIdentifier,
           PVToolbarMatchesItemIdentifier,
           PVToolbarSearchItemIdentifier,
           NSToolbarFlexibleSpaceItemIdentifier, NSToolbarSpaceItemIdentifier,
           NSToolbarSeparatorItemIdentifier];
}

/* The view of the toolbar's item with this identifier; nil when the
   person took the item out. */
- (id) viewOfItem: (NSString *)identifier
{
  NSEnumerator *e = [[toolbar items] objectEnumerator];
  NSToolbarItem *item;

  while ((item = [e nextObject]) != nil)
    {
      if ([[item itemIdentifier] isEqual: identifier])
        {
          return [item view];
        }
    }
  return nil;
}

/* The control of the toolbar's one-control item with this identifier,
   inside the plain view that holds it. */
- (id) controlOfItem: (NSString *)identifier
{
  return [[self viewOfItem: identifier] viewWithTag: PVItemControlTag];
}

/* ---- the items ---- */

- (NSToolbarItem *) item: (NSString *)identifier label: (NSString *)label
                    view: (NSView *)view
{
  NSToolbarItem *item = [[NSToolbarItem alloc]
                          initWithItemIdentifier: identifier];
  NSSize size = [view frame].size;

  [item setLabel: label];
  [item setPaletteLabel: label];
  [item setView: [view isKindOfClass: [NSControl class]]
                  ? PVHolder ((NSControl *) view) : view];
  [item setMinSize: size];
  [item setMaxSize: size];
  return item;
}

- (NSToolbarItem *) sidebarItem
{
  NSString *tip = @"Show or hide the sidebar";
  NSSegmentedControl *c = PVSegments (@[[PVStyle icon: PVIconSidebar]],
                                      @[tip],
                                      NSSegmentSwitchTrackingSelectAny,
                                      self, @selector(sidebarClicked:));
  NSToolbarItem *item;

  [c setSelected: sidebarOn forSegment: 0];
  item = [self item: PVToolbarSidebarItemIdentifier label: @"Sidebar"
               view: c];
  /* One segment, so its tip is the whole item's. */
  [item setToolTip: tip];
  return item;
}

- (NSToolbarItem *) zoomItem
{
  NSSegmentedControl *c = PVSegments (@[PVSegmentImage (@"NSRemoveTemplate"),
                                        PVSegmentImage (@"NSAddTemplate")],
                                      @[@"Zoom Out", @"Zoom In"],
                                      NSSegmentSwitchTrackingMomentary,
                                      self, @selector(zoomClicked:));
  NSTextField *text = PVToolbarLabel (NSLeftTextAlignment);
  /* Room for the widest zoom the text shows. */
  CGFloat width = ceil ([PVStyle widthOfWidest: @[@"Width", @"6400%"]
                                          font: METRICS_FONT_SYSTEM_REGULAR_11]);

  [text setStringValue: zoomText];
  return [self item: PVToolbarZoomItemIdentifier label: @"Zoom"
               view: PVControlWithText (c, text, width, NO)];
}

/* A button of its own for a command that has no partner. Joined
   segments say the buttons belong together as alternatives (zoom out and
   in, previous and next match); rotating, the info, the slideshow and
   exporting are unrelated, so each is a separate item, which the person
   can also place or remove on its own. The tag is the tool it sends. */
- (NSToolbarItem *) commandItem: (NSString *)identifier
                          label: (NSString *)label
                            tip: (NSString *)tip
                          image: (NSImage *)image
                           tool: (PVTool)tool
{
  NSSegmentedControl *c = PVSegments (@[image], @[tip],
                                      NSSegmentSwitchTrackingMomentary,
                                      self, @selector(commandClicked:));
  NSToolbarItem *item;

  [[c cell] setTag: tool forSegment: 0];
  item = [self item: identifier label: label view: c];
  /* One segment, so its tip is the whole item's. */
  [item setToolTip: tip];
  return item;
}

- (NSToolbarItem *) matchesItem
{
  NSSegmentedControl *c = PVSegments (@[PVSegmentImage (@"common_ArrowUp"),
                                        PVSegmentImage (@"common_ArrowDown")],
                                      @[@"Find Previous", @"Find Next"],
                                      NSSegmentSwitchTrackingMomentary,
                                      self, @selector(matchClicked:));
  NSTextField *text = PVToolbarLabel (NSRightTextAlignment);
  /* As wide as a long count, so the item keeps one width: the toolbar
     hands out spare width in one pass, which works for one item that
     grows (the search field) but not two. */
  CGFloat width = ceil ([PVStyle widthOfWidest: @[@"8888 of 8888"]
                                          font: METRICS_FONT_SYSTEM_REGULAR_11]);
  NSView *pair = PVControlWithText (c, text,
                                    MAX (width, METRICS_TOOLBAR_COUNT_MIN_WIDTH),
                                    YES);
  NSToolbarItem *item = [self item: PVToolbarMatchesItemIdentifier
                             label: @"Matches" view: pair];

  /* Only while searching, as before: "3 of 12" and the arrows. */
  [text setStringValue: matchText != nil ? matchText : @""];
  [text setHidden: matchText == nil];
  [c setHidden: matchText == nil];
  return item;
}

- (NSToolbarItem *) searchItem
{
  NSSearchField *field = [[NSSearchField alloc]
                           initWithFrame:
                             NSMakeRect (0, 0, METRICS_TOOLBAR_SEARCH_WIDTH,
                                         PVControlHeight)];
  NSToolbarItem *item;

  [[field cell] setPlaceholderString: @"Search"];
  [field setStringValue: searchText];
  [field setTarget: self];
  [field setAction: @selector(searchAction:)];
  [field setDelegate: (id) self];
  item = [self item: PVToolbarSearchItemIdentifier label: @"Search"
               view: field];
  /* Narrower only when the window is. */
  [item setMinSize: NSMakeSize (METRICS_TOOLBAR_SEARCH_MIN_WIDTH,
                                PVControlHeight)];
  return item;
}

/* ---- NSToolbar delegate ---- */

- (NSToolbarItem *) toolbar: (NSToolbar *)tb
      itemForItemIdentifier: (NSString *)identifier
  willBeInsertedIntoToolbar: (BOOL)flag
{
  if ([identifier isEqual: PVToolbarSidebarItemIdentifier])
    return [self sidebarItem];
  if ([identifier isEqual: PVToolbarZoomItemIdentifier])
    return [self zoomItem];
  if ([identifier isEqual: PVToolbarRotateItemIdentifier])
    return [self commandItem: identifier label: @"Rotate"
                         tip: @"Rotate Left" image: [PVStyle icon: PVIconRotate]
                        tool: PVToolRotate];
  if ([identifier isEqual: PVToolbarInfoItemIdentifier])
    return [self commandItem: identifier label: @"Info"
                         tip: @"Get Info" image: PVSegmentImage (@"NSInfo")
                        tool: PVToolInfo];
  if ([identifier isEqual: PVToolbarSlideshowItemIdentifier])
    return [self commandItem: identifier label: @"Slideshow"
                         tip: @"Slideshow"
                       image: [PVStyle icon: PVIconSlideshow]
                        tool: PVToolSlides];
  if ([identifier isEqual: PVToolbarExportItemIdentifier])
    return [self commandItem: identifier label: @"Export"
                         tip: @"Export" image: [PVStyle icon: PVIconExport]
                        tool: PVToolShare];
  if ([identifier isEqual: PVToolbarMatchesItemIdentifier])
    return [self matchesItem];
  if ([identifier isEqual: PVToolbarSearchItemIdentifier])
    return [self searchItem];
  return nil;
}

- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *)tb
{
  return [PVToolbar defaultItemIdentifiers];
}

- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *)tb
{
  return [PVToolbar allowedItemIdentifiers];
}

/* ---- actions ---- */

- (void) sidebarClicked: (id)sender
{
  [owner toolClicked: PVToolSidebar];
}

- (void) zoomClicked: (id)sender
{
  NSInteger i = PVTakeSegment (sender);

  if (i >= 0)
    {
      [owner toolClicked: i == 0 ? PVToolZoomOut : PVToolZoomIn];
    }
}

- (void) commandClicked: (id)sender
{
  if (PVTakeSegment (sender) == 0)
    {
      [owner toolClicked: (PVTool) [[sender cell] tagForSegment: 0]];
    }
}

- (void) matchClicked: (id)sender
{
  NSInteger i = PVTakeSegment (sender);

  if (i >= 0)
    {
      [owner toolClicked: i == 0 ? PVToolPreviousMatch : PVToolNextMatch];
    }
}

- (void) searchAction: (id)sender
{
  /* The field's cell sends the action as the person types with no
     sender, so the field is the one in the toolbar. */
  NSSearchField *field = [self controlOfItem: PVToolbarSearchItemIdentifier];

  if (field == nil)
    {
      return;
    }
  searchText = [PVFieldText (field) copy];
  [owner searchFor: searchText];
}

- (void) controlTextDidChange: (NSNotification *)n
{
  searchText = [PVFieldText ([n object]) copy];
  [owner searchFor: searchText];
}

/* ---- what the controls show ---- */

- (NSString *) searchText
{
  return searchText;
}

- (void) setSearchText: (NSString *)s
{
  NSSearchField *field = [self controlOfItem: PVToolbarSearchItemIdentifier];

  searchText = s != nil ? [s copy] : @"";
  /* Setting the text ends the editing, so only when it differs from
     what is being typed. */
  if (field != nil && ![PVFieldText (field) isEqual: searchText])
    {
      [field setStringValue: searchText];
    }
}

- (BOOL) focusSearchField
{
  NSSearchField *field;

  if (![toolbar isVisible])
    {
      [toolbar setVisible: YES];
    }
  field = [self controlOfItem: PVToolbarSearchItemIdentifier];
  if (field == nil)
    {
      return NO;
    }
  return [[field window] makeFirstResponder: field];
}

- (void) setZoomText: (NSString *)s
{
  zoomText = s != nil ? [s copy] : @"";
  [[[self viewOfItem: PVToolbarZoomItemIdentifier] viewWithTag: PVItemTextTag]
    setStringValue: zoomText];
}

- (void) setMatchText: (NSString *)s
{
  NSView *pair = [self viewOfItem: PVToolbarMatchesItemIdentifier];
  NSTextField *text = [pair viewWithTag: PVItemTextTag];

  matchText = [s copy];
  [text setStringValue: s != nil ? s : @""];
  [text setHidden: s == nil];
  [[pair viewWithTag: PVItemControlTag] setHidden: s == nil];
}

- (void) setSidebarOn: (BOOL)flag
{
  sidebarOn = flag;
  [[self controlOfItem: PVToolbarSidebarItemIdentifier]
    setSelected: flag forSegment: 0];
}

@end

/* ======================================================================== */

#define PVSidebarPad 8
#define PVSidebarLabel 14
/* What a drag of thumbnails carries besides the PDF of the pages: that
   they come from a sidebar, so the one they came from moves them. */
#define PVPagesPboardType @"PreviewPagesPboardType"

@implementation PVSidebar

- (id) initWithFrame: (NSRect)frame owner: (id<PVViewsOwner>)o
{
  if ((self = [super initWithFrame: frame]) != nil)
    {
      owner = o;
      selected = -1;
      anchor = -1;
      dropIndex = -1;
      selection = [[NSMutableIndexSet alloc] init];
      tops = [[NSMutableArray alloc] init];
    }
  return self;
}

- (void) dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
}

/* The ring on the chosen pages shows where the keyboard is, so it goes
   and comes back with the window's key status. */
- (void) keyChanged: (NSNotification *)n
{
  [self setNeedsDisplay: YES];
}

- (void) viewDidMoveToWindow
{
  NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];

  [super viewDidMoveToWindow];
  [nc removeObserver: self];
  if ([self window] == nil)
    return;
  [nc addObserver: self selector: @selector(keyChanged:)
             name: NSWindowDidBecomeKeyNotification object: [self window]];
  [nc addObserver: self selector: @selector(keyChanged:)
             name: NSWindowDidResignKeyNotification object: [self window]];
}

- (BOOL) isFlipped
{
  return YES;
}

- (BOOL) isOpaque
{
  return YES;
}

/* The sidebar takes the keyboard when a thumbnail is clicked, so that
   the Edit menu and the arrow keys work on the pages. */
- (BOOL) acceptsFirstResponder
{
  return [owner sidebarCount] > 0;
}

- (BOOL) becomeFirstResponder
{
  [self setNeedsDisplay: YES];
  return YES;
}

- (BOOL) resignFirstResponder
{
  [self setNeedsDisplay: YES];
  return YES;
}

- (BOOL) hasKeyboard
{
  return [[self window] firstResponder] == self
    && [[self window] isKeyWindow];
}

- (void) reload
{
  NSUInteger i, n = [owner sidebarCount];
  CGFloat y = PVSidebarPad;
  NSScrollView *scroll = [self enclosingScrollView];
  NSSize visible = scroll != nil ? [scroll contentSize] : [self frame].size;

  if ([owner sidebarEditsPages] && [[self registeredDraggedTypes] count] == 0)
    [self registerForDraggedTypes:
            [NSArray arrayWithObjects: PVPagesPboardType, NSPDFPboardType,
                     NSFilenamesPboardType, nil]];
  [tops removeAllObjects];
  for (i = 0; i < n; i++)
    {
      [tops addObject: [NSNumber numberWithDouble: y]];
      y += PVSidebarPad + [owner sidebarThumbnailSize: i].height + 5
        + PVSidebarLabel + PVSidebarPad + 2;
    }
  height = y + PVSidebarPad;
  if (n < NSNotFound)
    [selection removeIndexesInRange: NSMakeRange (n, NSNotFound - n)];
  if (selected >= (NSInteger) n)
    selected = -1;
  [self setFrameSize: NSMakeSize (visible.width, MAX (height,
                                                      visible.height))];
  [self setNeedsDisplay: YES];
}

- (NSRect) rowRect: (NSUInteger)i
{
  CGFloat top = [[tops objectAtIndex: i] doubleValue];
  CGFloat h = PVSidebarPad + [owner sidebarThumbnailSize: i].height + 5
    + PVSidebarLabel + PVSidebarPad;

  return NSMakeRect (PVSidebarPad, top, [self bounds].size.width
                     - 2 * PVSidebarPad, h);
}

- (NSRect) thumbnailRect: (NSUInteger)i
{
  NSRect row = [self rowRect: i];
  NSSize ts = [owner sidebarThumbnailSize: i];

  return NSMakeRect (floor (NSMidX (row) - ts.width / 2),
                     NSMinY (row) + PVSidebarPad, ts.width, ts.height);
}

- (void) drawRect: (NSRect)r
{
  NSUInteger i, n = [tops count];
  NSFont *font = METRICS_FONT_SYSTEM_REGULAR_11;
  NSRect b = [self bounds];
  BOOL active = [self hasKeyboard];

  [[PVStyle sidebar] set];
  NSRectFill (r);
  /* The edge toward the pages. */
  [[PVStyle line] set];
  NSRectFill (NSMakeRect (NSMaxX (b) - 1, NSMinY (r), 1, r.size.height));
  for (i = 0; i < n; i++)
    {
      NSRect row = [self rowRect: i], t;
      NSImage *thumb;
      NSString *label;
      NSSize ls;
      BOOL on = [selection containsIndex: i];

      if (!NSIntersectsRect (row, r))
        {
          continue;
        }
      /* A chosen page as a chosen row in any list: the theme's color
         while Cut, Copy, Delete and Rotate would act on it, gray
         otherwise. */
      if (on)
        {
          PVRound (row, 4, [PVStyle selectionActive: active]);
        }
      t = [self thumbnailRect: i];
      PVShadow (t, [NSColor whiteColor]);
      thumb = [owner sidebarThumbnail: i];
      if (thumb != nil)
        {
          [PVStyle drawImage: thumb inRect: t];
        }
      [[PVStyle line] set];
      NSFrameRect (NSInsetRect (t, -1, -1));
      label = [PVStyle text: [owner sidebarLabel: i]
                    fitting: row.size.width - 12 font: font];
      ls = [PVStyle sizeOfText: label font: font];
      [PVStyle drawText: label
                     at: NSMakePoint (floor (NSMidX (row) - ls.width / 2),
                                      NSMaxY (t) + 5)
                   font: font
                  color: on ? [PVStyle selectedTextActive: active]
                            : [PVStyle text]];
    }
  if (dropIndex >= 0)
    {
      CGFloat y = dropIndex < (NSInteger) n
        ? NSMinY ([self rowRect: dropIndex]) - 2
        : (n > 0 ? NSMaxY ([self rowRect: n - 1]) + 2 : PVSidebarPad);

      PVRound (NSMakeRect (PVSidebarPad, y - 1.5, b.size.width
                           - 2 * PVSidebarPad, 3), 1.5,
               [PVStyle selectionActive: YES]);
    }
}

- (NSInteger) selectedIndex
{
  return selected;
}

- (void) reveal: (NSInteger)index
{
  if (index >= 0 && index < (NSInteger) [tops count])
    [self scrollRectToVisible: NSInsetRect ([self rowRect: index], 0, -4)];
}

- (void) revealSelected
{
  [self reveal: selected];
}

- (void) setSelectedIndex: (NSInteger)index
{
  if (index == selected && (index < 0 || [selection containsIndex: index]))
    return;
  if (index < 0)
    [selection removeAllIndexes];
  else if (![selection containsIndex: index])
    {
      [selection removeAllIndexes];
      [selection addIndex: index];
      anchor = index;
    }
  selected = index;
  [self reveal: index];
  [self setNeedsDisplay: YES];
}

- (NSIndexSet *) selectedIndexes
{
  return [selection copy];
}

- (void) setSelectedIndexes: (NSIndexSet *)indexes
{
  [selection removeAllIndexes];
  [selection addIndexes: indexes];
  if ([tops count] < NSNotFound)
    [selection removeIndexesInRange:
                 NSMakeRange ([tops count], NSNotFound - [tops count])];
  selected = [selection count] > 0 ? (NSInteger) [selection firstIndex] : -1;
  anchor = selected;
  [self reveal: selected];
  [self setNeedsDisplay: YES];
}

- (NSInteger) rowAt: (NSPoint)p
{
  NSUInteger i;

  for (i = 0; i < [tops count]; i++)
    if (NSPointInRect (p, [self rowRect: i]))
      return (NSInteger) i;
  return -1;
}

/* Click chooses one page, Shift-click a run of them, Command-click adds
   or takes away one, as in every list of the time. Pressing on chosen
   pages and moving starts dragging them all. */
- (void) mouseDown: (NSEvent *)event
{
  NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
  NSInteger row = [self rowAt: p];
  unsigned int mods = [event modifierFlags];
  BOOL keepUntilUp = NO;

  if ([self acceptsFirstResponder])
    [[self window] makeFirstResponder: self];
  if (row < 0)
    return;
  if ((mods & NSShiftKeyMask) && anchor >= 0)
    {
      [selection removeAllIndexes];
      [selection addIndexesInRange:
                   NSMakeRange (MIN (anchor, row), labs (row - anchor) + 1)];
    }
  else if (mods & NSCommandKeyMask)
    {
      if ([selection containsIndex: row] && [selection count] > 1)
        {
          [selection removeIndex: row];
          if (row == selected)
            selected = (NSInteger) [selection firstIndex];
          [self setNeedsDisplay: YES];
          return;
        }
      [selection addIndex: row];
      anchor = row;
    }
  else if ([selection containsIndex: row] && [selection count] > 1)
    {
      /* Several chosen: they may be about to be dragged together, so
         choosing just this one waits for the button to come up. */
      keepUntilUp = YES;
    }
  else
    {
      [selection removeAllIndexes];
      [selection addIndex: row];
      anchor = row;
    }
  selected = row;
  [self setNeedsDisplay: YES];
  [owner sidebarChose: row];
  if (![owner sidebarEditsPages])
    return;
  for (;;)
    {
      NSEvent *e = [[self window]
                     nextEventMatchingMask: NSLeftMouseUpMask
                                            | NSLeftMouseDraggedMask];
      NSPoint q = [self convertPoint: [e locationInWindow] fromView: nil];

      if ([e type] == NSLeftMouseUp)
        {
          if (keepUntilUp)
            {
              [selection removeAllIndexes];
              [selection addIndex: row];
              anchor = row;
              [self setNeedsDisplay: YES];
            }
          return;
        }
      if (fabs (q.x - p.x) + fabs (q.y - p.y) > 4)
        {
          [self dragChosenFrom: row event: e];
          return;
        }
    }
}

/* ---- dragging pages ---- */

- (void) dragChosenFrom: (NSInteger)row event: (NSEvent *)event
{
  NSPasteboard *pb = [NSPasteboard pasteboardWithName: NSDragPboard];
  NSRect t = [self thumbnailRect: row];
  NSImage *thumb = [owner sidebarThumbnail: row];
  NSImage *image = [[NSImage alloc] initWithSize: t.size];

  dragged = [selection copy];
  [image lockFocus];
  [[NSColor whiteColor] set];
  NSRectFill (NSMakeRect (0, 0, t.size.width, t.size.height));
  if (thumb != nil)
    [thumb drawInRect: NSMakeRect (0, 0, t.size.width, t.size.height)
             fromRect: NSZeroRect operation: NSCompositeSourceOver
             fraction: 0.8];
  [image unlockFocus];
  /* The pages' own type says "from this sidebar"; the PDF, made only if
     another window or program asks, is what they get. */
  [pb declareTypes: [NSArray arrayWithObjects: PVPagesPboardType,
                             NSPDFPboardType, nil]
             owner: self];
  [pb setString: [NSString stringWithFormat: @"%p", (void *) self]
        forType: PVPagesPboardType];
  [self dragImage: image
               at: NSMakePoint (NSMinX (t), NSMaxY (t))
           offset: NSZeroSize
            event: event
       pasteboard: pb
           source: self
        slideBack: YES];
  dragged = nil;
}

- (void) pasteboard: (NSPasteboard *)pb provideDataForType: (NSString *)type
{
  if ([type isEqual: NSPDFPboardType] && dragged != nil)
    {
      NSData *data = [owner sidebarPDFDataOfPages: dragged];

      [pb setData: data != nil ? data : [NSData data] forType: type];
    }
}

- (NSDragOperation) draggingSourceOperationMaskForLocal: (BOOL)isLocal
{
  return isLocal ? NSDragOperationMove | NSDragOperationCopy
    : NSDragOperationCopy;
}

- (void) setDropIndex: (NSInteger)i
{
  if (i == dropIndex)
    return;
  dropIndex = i;
  [self setNeedsDisplay: YES];
}

/* Before the row whose middle is below the point, else at the end. */
- (NSInteger) insertionIndexAt: (NSPoint)p
{
  NSUInteger i;

  for (i = 0; i < [tops count]; i++)
    if (p.y < NSMidY ([self rowRect: i]))
      return (NSInteger) i;
  return (NSInteger) [tops count];
}

- (BOOL) fromHere: (id<NSDraggingInfo>)info
{
  return [info draggingSource] == self && dragged != nil;
}

- (NSDragOperation) dropOperation: (id<NSDraggingInfo>)info
{
  NSPasteboard *pb = [info draggingPasteboard];
  NSArray *types = [NSArray arrayWithObjects: NSPDFPboardType,
                            NSFilenamesPboardType, nil];

  if (![owner sidebarEditsPages])
    return NSDragOperationNone;
  if ([self fromHere: info])
    return NSDragOperationMove;
  if ([pb availableTypeFromArray: types] != nil)
    return NSDragOperationCopy;
  return NSDragOperationNone;
}

- (NSDragOperation) draggingUpdated: (id<NSDraggingInfo>)info
{
  NSPoint p = [self convertPoint: [info draggingLocation] fromView: nil];
  NSDragOperation op = [self dropOperation: info];
  NSRect visible = [self visibleRect];

  [self setDropIndex: op == NSDragOperationNone ? -1
        : [self insertionIndexAt: p]];
  /* Near the top or the bottom, the list scrolls to where the pages
     are going. */
  if (p.y < NSMinY (visible) + 24 || p.y > NSMaxY (visible) - 24)
    {
      NSRect r = NSMakeRect (p.x, p.y - 24, 1, 48);

      [self scrollRectToVisible: r];
    }
  return op;
}

- (NSDragOperation) draggingEntered: (id<NSDraggingInfo>)info
{
  return [self draggingUpdated: info];
}

- (void) draggingExited: (id<NSDraggingInfo>)info
{
  [self setDropIndex: -1];
}

- (BOOL) prepareForDragOperation: (id<NSDraggingInfo>)info
{
  return [self dropOperation: info] != NSDragOperationNone;
}

- (BOOL) performDragOperation: (id<NSDraggingInfo>)info
{
  NSPoint p = [self convertPoint: [info draggingLocation] fromView: nil];
  NSUInteger at = (NSUInteger) [self insertionIndexAt: p];
  NSPasteboard *pb = [info draggingPasteboard];
  NSString *type;

  [self setDropIndex: -1];
  if ([self fromHere: info])
    {
      [owner sidebarMovePages: dragged before: at];
      return YES;
    }
  type = [pb availableTypeFromArray:
               [NSArray arrayWithObjects: NSPDFPboardType,
                        NSFilenamesPboardType, nil]];
  if ([type isEqual: NSPDFPboardType])
    return [owner sidebarInsertPDFData: [pb dataForType: type] before: at];
  if ([type isEqual: NSFilenamesPboardType])
    return [owner sidebarInsertFiles: [pb propertyListForType: type]
                              before: at];
  return NO;
}

- (void) concludeDragOperation: (id<NSDraggingInfo>)info
{
  [self setDropIndex: -1];
}

- (void) keyDown: (NSEvent *)event
{
  NSString *c = [event charactersIgnoringModifiers];
  unichar k = [c length] > 0 ? [c characterAtIndex: 0] : 0;
  NSInteger n = (NSInteger) [tops count], to;

  if ((k == NSDeleteCharacter || k == NSBackspaceCharacter
       || k == NSDeleteFunctionKey) && [owner sidebarEditsPages])
    {
      [owner sidebarPerform: @selector(delete:)];
      return;
    }
  if (k == NSUpArrowFunctionKey || k == NSDownArrowFunctionKey)
    {
      if (n == 0)
        return;
      to = selected + (k == NSUpArrowFunctionKey ? -1 : 1);
      to = MAX (0, MIN (n - 1, to));
      if ([event modifierFlags] & NSShiftKeyMask)
        {
          /* Shift-arrow grows or shrinks the run from the anchor. */
          NSInteger from = anchor >= 0 ? anchor : selected;

          [selection removeAllIndexes];
          [selection addIndexesInRange:
                       NSMakeRange (MIN (from, to), labs (to - from) + 1)];
          selected = to;
          [self reveal: to];
          [self setNeedsDisplay: YES];
          [owner sidebarChose: to];
          return;
        }
      [self setSelectedIndex: -1];
      [self setSelectedIndex: to];
      [owner sidebarChose: to];
      return;
    }
  if (![owner viewKeyDown: event])
    [super keyDown: event];
}

/* ---- the Edit menu, on the chosen pages ---- */

- (void) cut: (id)sender
{
  [owner sidebarPerform: _cmd];
}

- (void) copy: (id)sender
{
  [owner sidebarPerform: _cmd];
}

- (void) paste: (id)sender
{
  [owner sidebarPerform: _cmd];
}

- (void) delete: (id)sender
{
  [owner sidebarPerform: _cmd];
}

- (void) selectAll: (id)sender
{
  if ([tops count] == 0)
    return;
  [selection addIndexesInRange: NSMakeRange (0, [tops count])];
  if (selected < 0)
    selected = 0;
  [self setNeedsDisplay: YES];
}

- (BOOL) validateMenuItem: (id<NSMenuItem>)item
{
  SEL a = [item action];

  if (a == @selector(selectAll:))
    return [tops count] > 0;
  if (a == @selector(cut:) || a == @selector(copy:) || a == @selector(paste:)
      || a == @selector(delete:))
    return [owner sidebarValidates: a];
  return YES;
}

- (NSMenu *) menuForEvent: (NSEvent *)event
{
  NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
  NSInteger row = [self rowAt: p];
  NSMenu *menu;
  id<NSMenuItem> item;
  NSString *titles[] = { @"Rotate Left", @"Rotate Right", nil, @"Cut",
                         @"Copy", @"Paste", @"Delete" };
  SEL actions[] = { @selector(rotateLeft:), @selector(rotateRight:), NULL,
                    @selector(cut:), @selector(copy:), @selector(paste:),
                    @selector(delete:) };
  unsigned i;

  if (![owner sidebarEditsPages])
    return nil;
  [[self window] makeFirstResponder: self];
  /* A right click on a page not chosen chooses it, as a click would. */
  if (row >= 0 && ![selection containsIndex: row])
    {
      [self setSelectedIndex: row];
      [owner sidebarChose: row];
    }
  menu = [[NSMenu alloc] initWithTitle: @""];
  for (i = 0; i < sizeof (actions) / sizeof (actions[0]); i++)
    {
      if (actions[i] == NULL)
        {
          [menu addItem: [NSMenuItem separatorItem]];
          continue;
        }
      item = [menu addItemWithTitle: titles[i] action: actions[i]
                      keyEquivalent: @""];
      /* Rotate goes to the window's viewer, the rest to the sidebar;
         both are on the responder chain from here. */
      [item setTarget: nil];
    }
  return menu;
}

@end

/* ======================================================================== */

@implementation PVStatusBar


- (BOOL) isFlipped
{
  return YES;
}

- (void) setLeft: (NSArray *)strings right: (NSString *)string
{
  left = strings;
  right = string;
  [self setNeedsDisplay: YES];
}

- (void) drawRect: (NSRect)r
{
  NSRect b = [self bounds];
  NSFont *font = METRICS_FONT_SYSTEM_REGULAR_11;
  CGFloat x = 14, y;
  NSUInteger i;
  NSSize s;

  [[PVStyle bar] set];
  NSRectFill (b);
  /* One line along the top of the status bar, where the document ends. */
  [[PVStyle line] set];
  NSRectFill (NSMakeRect (0, 0, b.size.width, 1));
  s = [PVStyle sizeOfText: @"Hg" font: font];
  y = floor ((b.size.height - s.height) / 2) + 1;
  for (i = 0; i < [left count]; i++)
    {
      NSString *t = [left objectAtIndex: i];

      [PVStyle drawText: t at: NSMakePoint (x, y) font: font
                  color: [PVStyle text]];
      x += [PVStyle sizeOfText: t font: font].width + 14;
    }
  if (right != nil)
    {
      s = [PVStyle sizeOfText: right font: font];
      if (NSMaxX (b) - 14 - s.width > x)
        [PVStyle drawText: right
                       at: NSMakePoint (NSMaxX (b) - 14 - s.width, y)
                     font: font color: [PVStyle text]];
    }
}

@end

/* ======================================================================== */

/* Room around a picture or the pages. */
#define PVMargin 22

/* Scrolls the clip view by the mouse's drag, as a hand. */
static void
PVDragScroll (NSView *view, NSEvent *event)
{
  NSClipView *clip = (NSClipView *) [view superview];
  NSPoint last = [event locationInWindow];
  NSEvent *e;

  if (![clip isKindOfClass: [NSClipView class]])
    return;
  for (;;)
    {
      NSPoint now, origin;

      e = [[view window] nextEventMatchingMask: NSLeftMouseUpMask
                                                | NSLeftMouseDraggedMask];
      if ([e type] == NSLeftMouseUp)
        break;
      now = [e locationInWindow];
      origin = [clip bounds].origin;
      origin.x -= now.x - last.x;
      origin.y += ([view isFlipped] ? 1 : -1) * (now.y - last.y);
      last = now;
      [clip scrollToPoint: [clip constrainScrollPoint: origin]];
      [[clip superview] reflectScrolledClipView: clip];
    }
}

@implementation PVImageCanvas

- (id) initWithFrame: (NSRect)frame owner: (id<PVViewsOwner>)o
{
  if ((self = [super initWithFrame: frame]) != nil)
    {
      owner = o;
      zoom = 1;
    }
  return self;
}


- (BOOL) isFlipped
{
  return YES;
}

- (BOOL) isOpaque
{
  return YES;
}

- (BOOL) acceptsFirstResponder
{
  return YES;
}

- (void) setBitmap: (NSBitmapImageRep *)rep
{
  NSImage *i = nil;

  if (rep != nil)
    {
      pixels = NSMakeSize ([rep pixelsWide], [rep pixelsHigh]);
      i = [[NSImage alloc] initWithSize: pixels];
      [i addRepresentation: rep];
    }
  image = i;
  [self setNeedsDisplay: YES];
}

- (void) setZoom: (double)z
{
  zoom = z;
}

- (void) fitToVisibleSize: (NSSize)visible
{
  NSSize s = NSMakeSize (ceil (pixels.width * zoom) + 2 * PVMargin,
                         ceil (pixels.height * zoom) + 2 * PVMargin);

  [self setFrameSize: NSMakeSize (MAX (s.width, visible.width),
                                  MAX (s.height, visible.height))];
  [self setNeedsDisplay: YES];
}

- (NSRect) imageRect
{
  NSRect b = [self bounds];
  NSSize s = NSMakeSize (floor (pixels.width * zoom),
                         floor (pixels.height * zoom));

  return NSMakeRect (floor (NSMidX (b) - s.width / 2),
                     floor (NSMidY (b) - s.height / 2), s.width, s.height);
}

- (void) drawRect: (NSRect)r
{
  NSRect i = [self imageRect];

  [[PVStyle backdrop] set];
  NSRectFill (r);
  if (image == nil)
    return;
  PVShadow (i, [PVStyle backdrop]);
  [PVStyle drawImage: image inRect: i];
}

- (void) keyDown: (NSEvent *)event
{
  if (![owner viewKeyDown: event])
    [super keyDown: event];
}

- (void) mouseDown: (NSEvent *)event
{
  [[self window] makeFirstResponder: self];
  PVDragScroll (self, event);
}

- (BOOL) performKeyEquivalent: (NSEvent *)event
{
  if (([event modifierFlags] & NSCommandKeyMask)
      && [[event charactersIgnoringModifiers] isEqual: @"="])
    {
      [owner toolClicked: PVToolZoomIn];
      return YES;
    }
  return [super performKeyEquivalent: event];
}

@end

/* ======================================================================== */

#define PVPageGap 18

@implementation PVPDFCanvas

- (id) initWithFrame: (NSRect)frame owner: (id<PVViewsOwner>)o
{
  if ((self = [super initWithFrame: frame]) != nil)
    {
      owner = o;
      zoom = 1;
      scale = 1;
      selPage = -1;
      currentMatch = -1;
    }
  return self;
}

- (void) dealloc
{
  free (places);
}

- (BOOL) isFlipped
{
  return YES;
}

- (BOOL) isOpaque
{
  return YES;
}

- (BOOL) acceptsFirstResponder
{
  return YES;
}

- (void) setDocument: (PVPDFDocument *)d
{
  doc = d;
  selPage = -1;
  [self placePages];
}

- (double) zoom
{
  return zoom;
}

- (void) setZoom: (double)z
{
  zoom = z;
  [self placePages];
}

- (void) setDeviceScale: (double)s
{
  scale = s > 0 ? s : 1;
}

/* Where every page goes at the zoom, worked out once for each layout
   rather than for every page drawn: with hundreds of pages, summing the
   heights above each one made drawing slow. */
- (void) placePages
{
  int i, n = [doc pageCount];
  CGFloat y = PVMargin, widest = 0;

  places = realloc (places, MAX (1, n) * sizeof (NSRect));
  placeCount = n;
  for (i = 0; i < n; i += twoPages ? 2 : 1)
    {
      NSSize a = [doc sizeOfPage: i], b = NSZeroSize;
      CGFloat rowWidth, rowHeight, x;

      a = NSMakeSize (floor (a.width * zoom), floor (a.height * zoom));
      if (twoPages && i + 1 < n)
        {
          b = [doc sizeOfPage: i + 1];
          b = NSMakeSize (floor (b.width * zoom), floor (b.height * zoom));
        }
      rowWidth = a.width + (b.width > 0 ? PVPageGap + b.width : 0);
      rowHeight = MAX (a.height, b.height);
      x = -floor (rowWidth / 2);
      /* Pages of a pair that differ in height meet at their middles. */
      places[i] = NSMakeRect (x, y + floor ((rowHeight - a.height) / 2),
                              a.width, a.height);
      if (b.width > 0)
        places[i + 1] = NSMakeRect (x + a.width + PVPageGap,
                                    y + floor ((rowHeight - b.height) / 2),
                                    b.width, b.height);
      widest = MAX (widest, rowWidth);
      y += rowHeight + PVPageGap;
    }
  extent = NSMakeSize (ceil (widest) + 2 * PVMargin,
                       y - PVPageGap + PVMargin);
}

- (void) setTwoPages: (BOOL)flag
{
  twoPages = flag;
  [self layout];
}

- (BOOL) twoPages
{
  return twoPages;
}

- (double) zoomFitting: (NSSize)v page: (int)page widthOnly: (BOOL)w
{
  NSSize s = [doc sizeOfPage: page];
  CGFloat gap = 0;
  int other = page ^ 1;

  if (twoPages && other < [doc pageCount])
    {
      NSSize o = [doc sizeOfPage: other];

      s = NSMakeSize (s.width + o.width, MAX (s.height, o.height));
      gap = PVPageGap;
    }
  if (w)
    return MAX (0.1, (v.width - 2 * PVMargin - gap) / s.width);
  return MAX (0.1, MIN ((v.width - 2 * PVMargin - gap) / s.width,
                        (v.height - 2 * PVMargin) / s.height));
}

- (void) fitToVisibleSize: (NSSize)visible
{
  [self placePages];
  [self setFrameSize: NSMakeSize (MAX (visible.width, extent.width),
                                  MAX (visible.height, extent.height))];
  [[self window] invalidateCursorRectsForView: self];
  [self setNeedsDisplay: YES];
}

- (void) layout
{
  NSScrollView *scroll = [self enclosingScrollView];

  if (scroll != nil)
    [self fitToVisibleSize: [scroll contentSize]];
}

- (NSRect) rectOfPage: (int)page
{
  NSRect r;

  /* The pages changed since the last layout: place them again. */
  if (placeCount != [doc pageCount])
    [self placePages];
  if (page < 0 || page >= placeCount)
    return NSZeroRect;
  r = places[page];
  r.origin.x += floor (NSMidX ([self bounds]));
  return r;
}

- (int) pageAt: (NSRect)visible
{
  int i, n = [doc pageCount], best = 0;
  CGFloat most = -1;

  /* The page that fills most of the window. */
  for (i = 0; i < n; i++)
    {
      NSRect r = NSIntersectionRect ([self rectOfPage: i], visible);
      CGFloat area = r.size.height;

      if ([self rectOfPage: i].origin.y > NSMaxY (visible))
        break;
      if (area > most)
        {
          most = area;
          best = i;
        }
    }
  return best;
}

/* Turned page points to the view, and back. */
- (NSRect) viewRect: (NSRect)r onPage: (int)page
{
  NSRect p = [self rectOfPage: page];

  r = [doc turnRect: r onPage: page];
  return NSMakeRect (NSMinX (p) + r.origin.x * zoom,
                     NSMinY (p) + r.origin.y * zoom,
                     r.size.width * zoom, r.size.height * zoom);
}

- (NSPoint) pagePoint: (NSPoint)v onPage: (int)page
{
  NSRect p = [self rectOfPage: page];

  return [doc unturnPoint: NSMakePoint ((v.x - NSMinX (p)) / zoom,
                                        (v.y - NSMinY (p)) / zoom)
                   onPage: page];
}

- (void) drawRect: (NSRect)r
{
  int i, n = [doc pageCount];
  NSUInteger m;
  double dpi = 72.0 * zoom * scale;

  [[PVStyle backdrop] set];
  NSRectFill (r);
  for (i = 0; i < n; i++)
    {
      NSRect p = [self rectOfPage: i];
      NSBitmapImageRep *rep;
      NSImage *img;

      if (NSMinY (p) > NSMaxY (r))
        break;
      if (!NSIntersectsRect (NSInsetRect (p, -6, -6), r))
        continue;
      PVShadow (p, [NSColor whiteColor]);
      rep = [doc renderPage: i dpi: dpi];
      if (rep != nil)
        {
          img = [[NSImage alloc]
                  initWithSize: NSMakeSize ([rep pixelsWide],
                                            [rep pixelsHigh])];
          [img addRepresentation: rep];
          [PVStyle drawImage: img inRect: p];
        }

      /* search matches: the current one stronger */
      for (m = 0; m < [matches count]; m++)
        {
          PVMatch *match = [matches objectAtIndex: m];

          if (match->page != i)
            continue;
          [[PVStyle match: (NSInteger) m == currentMatch] set];
          NSRectFillUsingOperation (NSInsetRect ([self viewRect: match->rect
                                                         onPage: i], -1, -1),
                                    NSCompositeSourceOver);
        }

      /* the selection */
      if (selPage == i && selFrom >= 0)
        {
          PVPageText *t = [doc textOfPage: i];
          int a = MIN (selFrom, selTo), b = MAX (selFrom, selTo), g;

          [[PVStyle textSelection] set];
          for (g = a; g <= b && g < t->text.count; g++)
            {
              PVRect gr = t->text.rects[g];
              NSRect vr = [self viewRect: NSMakeRect (gr.x, gr.y, gr.w, gr.h)
                                  onPage: i];

              /* Through the space after the glyph, to the next. */
              if (g < b && !(t->text.flags[g] & PVGlyphLine))
                {
                  PVRect nr = t->text.rects[g + 1];
                  NSRect nv = [self viewRect: NSMakeRect (nr.x, nr.y, nr.w,
                                                          nr.h)
                                      onPage: i];

                  if (NSMinX (nv) > NSMaxX (vr))
                    vr.size.width = NSMinX (nv) - NSMinX (vr);
                }
              NSRectFillUsingOperation (vr, NSCompositeSourceOver);
            }
        }
    }
}

- (void) resetCursorRects
{
  int i, n = [doc pageCount];
  NSRect visible = [self visibleRect];

  for (i = 0; i < n; i++)
    {
      NSRect p = NSIntersectionRect ([self rectOfPage: i], visible);

      if (!NSIsEmptyRect (p))
        [self addCursorRect: p cursor: [NSCursor IBeamCursor]];
    }
}

- (void) revealMatch: (PVMatch *)m
{
  NSRect r = [self viewRect: m->rect onPage: m->page];

  [self scrollRectToVisible: NSInsetRect (r, -80, -80)];
}

- (void) revealPage: (int)page
{
  NSRect r = [self rectOfPage: page];
  NSRect v = [self visibleRect];
  NSClipView *clip = (NSClipView *) [self superview];
  NSPoint o = NSMakePoint (v.origin.x, NSMinY (r) - 10);

  [clip scrollToPoint: [clip constrainScrollPoint: o]];
  [[clip superview] reflectScrolledClipView: clip];
}

- (BOOL) performKeyEquivalent: (NSEvent *)event
{
  /* Command-= zooms in as Command-+ does. */
  if (([event modifierFlags] & NSCommandKeyMask)
      && [[event charactersIgnoringModifiers] isEqual: @"="])
    {
      [owner toolClicked: PVToolZoomIn];
      return YES;
    }
  return [super performKeyEquivalent: event];
}

- (void) setMatches: (NSArray *)m current: (NSInteger)i
{
  matches = m;
  currentMatch = i;
  [self setNeedsDisplay: YES];
}

- (void) clearSelection
{
  if (selPage >= 0)
    [self setNeedsDisplay: YES];
  selPage = -1;
}

- (NSString *) selectedText
{
  if (selPage < 0 || selFrom < 0)
    return nil;
  return [[doc textOfPage: selPage] stringFrom: selFrom to: selTo];
}

- (int) pageAtPoint: (NSPoint)v
{
  int i, n = [doc pageCount];

  for (i = 0; i < n; i++)
    if (NSPointInRect (v, NSInsetRect ([self rectOfPage: i], 0, -PVPageGap / 2)))
      return i;
  return -1;
}

- (void) mouseDown: (NSEvent *)event
{
  NSPoint v = [self convertPoint: [event locationInWindow] fromView: nil];
  int page = [self pageAtPoint: v];
  PVPageText *t;
  NSEvent *e;

  [[self window] makeFirstResponder: self];
  [self clearSelection];
  if (page < 0)
    {
      PVDragScroll (self, event);
      return;
    }
  t = [doc textOfPage: page];
  if (t->text.count == 0)
    {
      PVDragScroll (self, event);
      return;
    }
  selPage = page;
  selFrom = selTo = -1;
  {
    int g = [t glyphNearest: [self pagePoint: v onPage: page]];
    int anchor = g;
    BOOL moved = NO;

    for (;;)
      {
        e = [[self window] nextEventMatchingMask: NSLeftMouseUpMask
                                                  | NSLeftMouseDraggedMask];
        if ([e type] == NSLeftMouseUp)
          break;
        [self autoscroll: e];
        v = [self convertPoint: [e locationInWindow] fromView: nil];
        g = [t glyphNearest: [self pagePoint: v onPage: page]];
        moved = YES;
        selFrom = anchor;
        selTo = g;
        [self setNeedsDisplay: YES];
      }
    if (!moved)
      selPage = -1;
  }
  [self setNeedsDisplay: YES];
}

- (void) copy: (id)sender
{
  NSString *s = [self selectedText];
  NSPasteboard *pb = [NSPasteboard generalPasteboard];

  if (s == nil)
    return;
  [pb declareTypes: [NSArray arrayWithObject: NSStringPboardType]
             owner: nil];
  [pb setString: s forType: NSStringPboardType];
}

- (void) selectAll: (id)sender
{
  NSRect visible = [self visibleRect];
  int page = [self pageAt: visible];
  PVPageText *t = [doc textOfPage: page];

  if (t->text.count == 0)
    return;
  selPage = page;
  selFrom = 0;
  selTo = t->text.count - 1;
  [self setNeedsDisplay: YES];
}

- (void) searchForSelection: (id)sender
{
  NSString *s = [self selectedText];

  if (s != nil)
    [owner searchFor: s];
}

- (BOOL) validateMenuItem: (id<NSMenuItem>)item
{
  if ([item action] == @selector(copy:)
      || [item action] == @selector(searchForSelection:))
    return [self selectedText] != nil;
  return YES;
}

- (NSMenu *) menuForEvent: (NSEvent *)event
{
  NSString *s = [self selectedText];
  NSMenu *menu;
  id<NSMenuItem> item;

  if (s == nil)
    return nil;
  menu = [[NSMenu alloc] initWithTitle: @""];
  item = [menu addItemWithTitle: @"Copy" action: @selector(copy:)
                  keyEquivalent: @"c"];
  [item setTarget: self];
  s = [[s componentsSeparatedByCharactersInSet:
             [NSCharacterSet whitespaceAndNewlineCharacterSet]]
        componentsJoinedByString: @" "];
  if ([s length] > 24)
    s = [[s substringToIndex: 23] stringByAppendingString: @"…"];
  item = [menu addItemWithTitle: [NSString stringWithFormat:
                                             @"Search for “%@”", s]
                         action: @selector(searchForSelection:)
                  keyEquivalent: @""];
  [item setTarget: self];
  return menu;
}

- (void) keyDown: (NSEvent *)event
{
  if (![owner viewKeyDown: event])
    [self interpretKeyEvents: [NSArray arrayWithObject: event]];
}

/* Arrows and paging, from interpretKeyEvents. */
- (void) scrollBy: (CGFloat)dy
{
  NSClipView *clip = (NSClipView *) [self superview];
  NSPoint o = [clip bounds].origin;

  o.y += dy;
  [clip scrollToPoint: [clip constrainScrollPoint: o]];
  [[clip superview] reflectScrolledClipView: clip];
}

- (void) moveUp: (id)sender { [self scrollBy: -40]; }
- (void) moveDown: (id)sender { [self scrollBy: 40]; }
- (void) scrollPageUp: (id)sender { [self scrollBy: -[self visibleRect].size.height + 40]; }
- (void) scrollPageDown: (id)sender { [self scrollBy: [self visibleRect].size.height - 40]; }
- (void) pageUp: (id)sender { [self scrollPageUp: sender]; }
- (void) pageDown: (id)sender { [self scrollPageDown: sender]; }
- (void) insertText: (id)s { }
- (void) doCommandBySelector: (SEL)sel
{
  /* Every command method returns void, so nothing comes back to leak;
     ARC can't know that from the selector alone. */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
  if ([self respondsToSelector: sel])
    [self performSelector: sel withObject: nil];
#pragma clang diagnostic pop
}

@end
