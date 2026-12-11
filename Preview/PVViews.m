/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PVViews.h"
#import "PVStyle.h"
#import "PVPDFDocument.h"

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

#define PVToolbarHeight 40
#define PVButtonWidth 30
#define PVButtonHeight 26
#define PVSearchWidth 210

@implementation PVToolbar

- (id) initWithFrame: (NSRect)frame owner: (id<PVViewsOwner>)o
{
  if ((self = [super initWithFrame: frame]) != nil)
    {
      owner = o;
      pressed = -1;
      zoomText = @"100%";
      search = [[NSSearchField alloc]
                 initWithFrame: NSMakeRect (frame.size.width - 10
                                            - PVSearchWidth, 7,
                                            PVSearchWidth, PVButtonHeight)];
      [search setAutoresizingMask: NSViewMinXMargin];
      [[search cell] setPlaceholderString: @"Search"];
      [search setTarget: self];
      [search setAction: @selector(searchAction:)];
      [search setDelegate: (id) self];
      [self addSubview: search];
      [self setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
    }
  return self;
}

- (void) dealloc
{
  RELEASE (search);
  RELEASE (zoomText);
  RELEASE (matchText);
  [super dealloc];
}

- (BOOL) isFlipped
{
  return YES;
}

- (BOOL) acceptsFirstMouse: (NSEvent *)event
{
  return YES;
}

- (NSSearchField *) searchField
{
  return search;
}

- (void) searchAction: (id)sender
{
  [owner searchFor: [search stringValue]];
}

- (void) controlTextDidChange: (NSNotification *)n
{
  [owner searchFor: [search stringValue]];
}

- (void) setZoomText: (NSString *)s
{
  ASSIGN (zoomText, s);
  [self setNeedsDisplay: YES];
}

- (void) setMatchText: (NSString *)s
{
  ASSIGN (matchText, s);
  [self setNeedsDisplay: YES];
}

- (void) setSidebarOn: (BOOL)flag
{
  sidebarOn = flag;
  [self setNeedsDisplay: YES];
}

- (NSFont *) font
{
  return [PVStyle fontOfSize: 12 bold: NO];
}

- (void) layoutRects
{
  CGFloat x = 10, y = (PVToolbarHeight - PVButtonHeight) / 2;
  int i;

#define PVNEXT(tool) do { rects[tool] = NSMakeRect (x, y, PVButtonWidth, \
                                                   PVButtonHeight); \
                          x += PVButtonWidth + 4; } while (0)
  PVNEXT (PVToolSidebar);
  x += 9;
  PVNEXT (PVToolZoomOut);
  x += 44;
  PVNEXT (PVToolZoomIn);
  x += 9;
  PVNEXT (PVToolRotate);
  PVNEXT (PVToolInfo);
  PVNEXT (PVToolSlides);
  PVNEXT (PVToolShare);
#undef PVNEXT
  x = NSMinX ([search frame]) - 6 - 2 * PVButtonWidth;
  rects[PVToolPreviousMatch] = NSMakeRect (x, y, PVButtonWidth,
                                           PVButtonHeight);
  rects[PVToolNextMatch] = NSMakeRect (x + PVButtonWidth, y, PVButtonWidth,
                                       PVButtonHeight);
  if (matchText == nil)
    for (i = PVToolPreviousMatch; i <= PVToolNextMatch; i++)
      rects[i] = NSZeroRect;
}

- (void) drawRect: (NSRect)r
{
  static NSString *glyphs[PVToolCount];
  NSRect b = [self bounds];
  NSFont *font = [self font];
  NSSize s;
  int i;

  if (glyphs[0] == nil)
    {
      glyphs[PVToolSidebar] = PVGlyphSidebar;
      glyphs[PVToolZoomOut] = PVGlyphZoomOut;
      glyphs[PVToolZoomIn] = PVGlyphZoomIn;
      glyphs[PVToolRotate] = PVGlyphRotate;
      glyphs[PVToolInfo] = PVGlyphInfo;
      glyphs[PVToolSlides] = PVGlyphSlides;
      glyphs[PVToolShare] = PVGlyphShare;
      glyphs[PVToolPreviousMatch] = PVGlyphUp;
      glyphs[PVToolNextMatch] = PVGlyphDown;
    }
  [self layoutRects];
  [[PVStyle bar] set];
  NSRectFill (b);
  [[PVStyle line] set];
  NSRectFillUsingOperation (NSMakeRect (0, NSMaxY (b) - 1, b.size.width, 1),
                            NSCompositeSourceOver);

  /* separators */
  NSRectFillUsingOperation (NSMakeRect (NSMaxX (rects[PVToolSidebar]) + 4,
                                        11, 1, 18), NSCompositeSourceOver);
  NSRectFillUsingOperation (NSMakeRect (NSMaxX (rects[PVToolZoomIn]) + 4,
                                        11, 1, 18), NSCompositeSourceOver);

  for (i = 0; i < PVToolCount; i++)
    {
      BOOL on = (i == PVToolSidebar && sidebarOn);
      NSRect g;

      if (NSIsEmptyRect (rects[i]))
        continue;
      if (on || i == pressed)
        PVRound (rects[i], 6, [PVStyle selection]);
      g = NSMakeRect (NSMidX (rects[i]) - 8.5, NSMidY (rects[i]) - 8.5,
                      17, 17);
      [PVStyle strokeGlyph: glyphs[i] inRect: g
                     color: on ? [PVStyle accent] : [PVStyle text]
                     width: 1.7];
    }

  s = [PVStyle sizeOfText: zoomText font: font];
  [PVStyle drawText: zoomText
                 at: NSMakePoint (NSMaxX (rects[PVToolZoomOut]) + 4
                                  + (44 - s.width) / 2,
                                  (PVToolbarHeight - s.height) / 2)
               font: font color: [PVStyle dim]];

  if (matchText != nil)
    {
      s = [PVStyle sizeOfText: matchText font: font];
      [PVStyle drawText: matchText
                     at: NSMakePoint (NSMinX (rects[PVToolPreviousMatch])
                                      - 2 - s.width,
                                      (PVToolbarHeight - s.height) / 2)
                   font: font color: [PVStyle dim]];
    }
}

- (int) toolAt: (NSPoint)p
{
  int i;

  [self layoutRects];
  for (i = 0; i < PVToolCount; i++)
    if (NSPointInRect (p, rects[i]))
      return i;
  return -1;
}

- (void) mouseDown: (NSEvent *)event
{
  NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
  int tool = [self toolAt: p];
  NSEvent *e;

  if (tool < 0)
    return;
  pressed = tool;
  [self setNeedsDisplay: YES];
  for (;;)
    {
      e = [[self window] nextEventMatchingMask: NSLeftMouseUpMask
                                                | NSLeftMouseDraggedMask];
      p = [self convertPoint: [e locationInWindow] fromView: nil];
      pressed = NSPointInRect (p, rects[tool]) ? tool : -1;
      [self setNeedsDisplay: YES];
      if ([e type] == NSLeftMouseUp)
        break;
    }
  pressed = -1;
  [self setNeedsDisplay: YES];
  if (NSPointInRect (p, rects[tool]))
    [owner toolClicked: tool];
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
  RELEASE (tops);
  RELEASE (selection);
  RELEASE (dragged);
  [super dealloc];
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
  NSFont *font = [PVStyle fontOfSize: 11 bold: NO];
  NSRect b = [self bounds];
  BOOL keyboard = [self hasKeyboard];

  [[PVStyle sidebar] set];
  NSRectFill (r);
  [[PVStyle line] set];
  NSRectFillUsingOperation (NSMakeRect (NSMaxX (b) - 1, NSMinY (r), 1,
                                        r.size.height),
                            NSCompositeSourceOver);
  for (i = 0; i < n; i++)
    {
      NSRect row = [self rowRect: i], t;
      NSImage *thumb;
      NSString *label;
      NSSize ls;
      BOOL on = [selection containsIndex: i];

      if (!NSIntersectsRect (row, r))
        continue;
      if (on)
        PVRound (row, 8, [PVStyle selection]);
      t = [self thumbnailRect: i];
      PVShadow (t, [PVStyle sidebar]);
      thumb = [owner sidebarThumbnail: i];
      if (thumb != nil)
        [PVStyle drawImage: thumb inRect: t];
      else
        PVRound (t, 2, [PVStyle line]);
      /* With the keyboard here, the chosen pages are what Cut, Copy,
         Delete and Rotate act on: show it on the pages themselves. */
      if (on && keyboard)
        {
          NSBezierPath *ring = [NSBezierPath bezierPathWithRect:
                                               NSInsetRect (t, -2, -2)];

          [ring setLineWidth: 2];
          [[PVStyle accent] set];
          [ring stroke];
        }
      label = [PVStyle text: [owner sidebarLabel: i]
                    fitting: row.size.width - 12 font: font];
      ls = [PVStyle sizeOfText: label font: font];
      [PVStyle drawText: label
                     at: NSMakePoint (floor (NSMidX (row) - ls.width / 2),
                                      NSMaxY (t) + 5)
                   font: font
                  color: on ? [PVStyle text] : [PVStyle dim]];
    }
  if (dropIndex >= 0)
    {
      CGFloat y = dropIndex < (NSInteger) n
        ? NSMinY ([self rowRect: dropIndex]) - 2
        : (n > 0 ? NSMaxY ([self rowRect: n - 1]) + 2 : PVSidebarPad);

      PVRound (NSMakeRect (PVSidebarPad, y - 1.5, b.size.width
                           - 2 * PVSidebarPad, 3), 1.5, [PVStyle accent]);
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
  return AUTORELEASE ([selection copy]);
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
  NSImage *image = AUTORELEASE ([[NSImage alloc] initWithSize: t.size]);

  ASSIGN (dragged, AUTORELEASE ([selection copy]));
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
  DESTROY (dragged);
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
  menu = AUTORELEASE ([[NSMenu alloc] initWithTitle: @""]);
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

- (void) dealloc
{
  RELEASE (left);
  RELEASE (right);
  [super dealloc];
}

- (BOOL) isFlipped
{
  return YES;
}

- (void) setLeft: (NSArray *)strings right: (NSString *)string
{
  ASSIGN (left, strings);
  ASSIGN (right, string);
  [self setNeedsDisplay: YES];
}

- (void) drawRect: (NSRect)r
{
  NSRect b = [self bounds];
  NSFont *font = [PVStyle fontOfSize: 11.5 bold: NO];
  CGFloat x = 14, y;
  NSUInteger i;
  NSSize s;

  [[PVStyle bar] set];
  NSRectFill (b);
  [[PVStyle line] set];
  NSRectFillUsingOperation (NSMakeRect (0, 0, b.size.width, 1),
                            NSCompositeSourceOver);
  s = [PVStyle sizeOfText: @"Hg" font: font];
  y = floor ((b.size.height - s.height) / 2) + 1;
  for (i = 0; i < [left count]; i++)
    {
      NSString *t = [left objectAtIndex: i];

      [PVStyle drawText: t at: NSMakePoint (x, y) font: font
                  color: [PVStyle dim]];
      x += [PVStyle sizeOfText: t font: font].width + 14;
    }
  if (right != nil)
    {
      s = [PVStyle sizeOfText: right font: font];
      if (NSMaxX (b) - 14 - s.width > x)
        [PVStyle drawText: right
                       at: NSMakePoint (NSMaxX (b) - 14 - s.width, y)
                     font: font color: [PVStyle dim]];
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

- (void) dealloc
{
  RELEASE (image);
  [super dealloc];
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
      i = AUTORELEASE ([[NSImage alloc] initWithSize: pixels]);
      [i addRepresentation: rep];
    }
  ASSIGN (image, i);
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
  RELEASE (doc);
  RELEASE (matches);
  [super dealloc];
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
  ASSIGN (doc, d);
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
          img = AUTORELEASE ([[NSImage alloc]
                               initWithSize: NSMakeSize ([rep pixelsWide],
                                                         [rep pixelsHigh])]);
          [img addRepresentation: rep];
          [PVStyle drawImage: img inRect: p];
        }

      /* search matches: the current one stronger */
      for (m = 0; m < [matches count]; m++)
        {
          PVMatch *match = [matches objectAtIndex: m];

          if (match->page != i)
            continue;
          [[PVStyle rgb: (NSInteger) m == currentMatch ? 0xff9f1a : 0xffd84d
                  alpha: (NSInteger) m == currentMatch ? 0.55 : 0.45] set];
          NSRectFillUsingOperation (NSInsetRect ([self viewRect: match->rect
                                                         onPage: i], -1, -1),
                                    NSCompositeSourceOver);
        }

      /* the selection */
      if (selPage == i && selFrom >= 0)
        {
          PVPageText *t = [doc textOfPage: i];
          int a = MIN (selFrom, selTo), b = MAX (selFrom, selTo), g;

          [[PVStyle rgb: 0x2f7fff alpha: 0.35] set];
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
  ASSIGN (matches, m);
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
  menu = AUTORELEASE ([[NSMenu alloc] initWithTitle: @""]);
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
  if ([self respondsToSelector: sel])
    [self performSelector: sel withObject: nil];
}

@end
