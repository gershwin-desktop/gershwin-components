/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SPController.h"
#import "SPWindow.h"
#import "SPPane.h"
#import "SPBarView.h"
#import "SPExtent.h"
#import "AppearanceMetrics.h"

NSString *const kSystemPreferencesServiceName
  = @"io.github.gershwin-desktop.SystemPreferencesService";

/* Panes are written for 640 points; the window is a little wider, as the
 * overview needs seven icons in a row. */
static const CGFloat kWindowWidth = 668.0;
static const CGFloat kBarHeight = 40.0;

/* Coordinates from the top, so nothing has to follow the sliding bottom
 * edge: autoresizing loses the place of a view taller than the window. */
@interface SPContentView : NSView
@end

@implementation SPContentView
- (BOOL)isFlipped
{
  return YES;
}
@end

@interface SystemPreferences (Search)
- (void)focusSearch;
@end

static NSString *const kFrameName = @"SystemPreferences";

@implementation SystemPreferences

- (id)initWithTarget:(NSString *)target
{
  self = [super init];
  if (self != nil)
    {
      _launchTarget = [target copy];
      _history = [[NSMutableArray alloc] initWithObjects: [NSNull null], nil];
    }
  return self;
}

- (void)registerService
{
  _connection = [[NSConnection alloc] init];
  [_connection setRootObject: self];
  if (![_connection registerName: kSystemPreferencesServiceName])
    {
      NSLog(@"Cannot register %@; another launch cannot reach this one.",
        kSystemPreferencesServiceName);
    }
}

#pragma mark - Window

- (void)makeWindow
{
  NSRect content = NSMakeRect(0, 0, kWindowWidth, kBarHeight);
  NSBox *line;
  CGFloat y = floor((kBarHeight - METRICS_BUTTON_HEIGHT) / 2);

  _window = [[SPWindow alloc]
    initWithContentRect: content
              styleMask: NSTitledWindowMask | NSClosableWindowMask
                          | NSMiniaturizableWindowMask
                backing: NSBackingStoreBuffered
                  defer: NO];
  [_window setReleasedWhenClosed: NO];
  [_window setDelegate: (id)self];

  [_window setContentView: [[[SPContentView alloc] initWithFrame: content]
    autorelease]];
  _bar = [[[SPBarView alloc] initWithFrame: content] autorelease];
  _arrows = [SPBarView arrowsWithOrigin: NSMakePoint(METRICS_SPACE_12, y)
                                 target: self
                                 action: @selector(arrowClicked:)];
  [_bar addSubview: _arrows];
  _searchField = [[[NSSearchField alloc] initWithFrame:
    NSMakeRect(kWindowWidth - 180 - METRICS_SPACE_12, y, 180,
      METRICS_TEXT_INPUT_FIELD_HEIGHT)] autorelease];
  [_searchField setTarget: self];
  [_searchField setAction: @selector(searchChanged:)];
  /* Enter arrives here; the action comes with every change of the text. */
  [_searchField setDelegate: self];
  [_bar addSubview: _searchField];
  line = [[[NSBox alloc] initWithFrame: NSMakeRect(0, 0, kWindowWidth, 1)]
    autorelease];
  [line setBoxType: NSBoxSeparator];
  [_bar addSubview: line];
  [[_window contentView] addSubview: _bar];
}

/* Puts a view under the bar and slides the window to fit it. */
- (void)install:(NSView *)view title:(NSString *)title
{
  NSSize size = [view frame].size;

  /* Panes that can stretch get the whole width of the window.  Some stretch
   * themselves to their superview, so each gets one of its own size, inside
   * the box that shows only its used part. */
  if ([view autoresizingMask] & NSViewWidthSizable)
    {
      size.width = kWindowWidth;
    }
  _holder = [[[NSView alloc] initWithFrame:
    NSMakeRect(0, 0, kWindowWidth, size.height)] autorelease];
  _box = [[[NSView alloc] initWithFrame: NSMakeRect(
    0, kBarHeight, kWindowWidth, size.height)] autorelease];
  [view setFrame: NSMakeRect(floor((kWindowWidth - size.width) / 2), 0,
    size.width, size.height)];
  [_holder addSubview: view];
  [_box addSubview: _holder];
  _currentView = view;
  [_window setTitle: title];
  [[_window contentView] addSubview: _box];
  [view setPostsFrameChangedNotifications: YES];
  [[NSNotificationCenter defaultCenter]
    addObserver: self
       selector: @selector(viewResized:)
           name: NSViewFrameDidChangeNotification
         object: view];
}

/* Gives every pane the same margin above and below what it draws, centers
 * it, and slides to that height.  The overview keeps its own. */
- (void)fit
{
  NSRect used = [_currentView bounds];
  CGFloat margin = 0;
  CGFloat height;
  CGFloat x = 0;

  if (_currentView != (NSView *)_grid)
    {
      used = SPUsedRect(_currentView);
      margin = METRICS_CONTENT_BOTTOM_MARGIN;
      x = floor((kWindowWidth - NSWidth(used)) / 2)
        - NSMinX([_currentView frame]) - NSMinX(used);
    }
  height = NSHeight(used) + 2 * margin;
  [_box setAutoresizesSubviews: NO];
  [_box setFrameSize: NSMakeSize(kWindowWidth, height)];
  [_holder setFrameOrigin: NSMakePoint(x, margin - NSMinY(used))];
  [_window slideToContentHeight: kBarHeight + height animate: YES];
  /* Moving the pane does not repaint all of where it was before. */
  [[_window contentView] setNeedsDisplay: YES];
  [_window recalculateKeyViewLoop];
}

- (void)removeCurrentView
{
  [[NSNotificationCenter defaultCenter]
    removeObserver: self
              name: NSViewFrameDidChangeNotification
            object: _currentView];
  [_window makeFirstResponder: _window];
  [_currentView removeFromSuperview];
  [_box removeFromSuperview];
  _currentView = nil;
  _holder = nil;
  _box = nil;
}

/* A pane that changes its size, for example with its tabs. */
- (void)viewResized:(NSNotification *)notification
{
  [_holder setAutoresizesSubviews: NO];
  [_holder setFrameSize:
    NSMakeSize(kWindowWidth, NSHeight([_currentView frame]))];
  [_holder setAutoresizesSubviews: YES];
  [self fit];
}

- (void)updateButtons
{
  [_arrows setEnabled: _position > 0 forSegment: 0];
  [_arrows setEnabled: _position + 1 < [_history count] forSegment: 1];
  [_arrows setNeedsDisplay: YES];
}

- (void)arrowClicked:(NSSegmentedControl *)sender
{
  if ([sender selectedSegment] == 0)
    {
      [self goBack: sender];
    }
  else
    {
      [self goForward: sender];
    }
}

#pragma mark - Selection

- (void)remember:(id)entry
{
  if ([_history objectAtIndex: _position] != entry)
    {
      [_history removeObjectsInRange: NSMakeRange(_position + 1,
        [_history count] - _position - 1)];
      [_history addObject: entry];
      _position++;
    }
  [self updateButtons];
}

/* Asks the current pane to leave.  NO if it refuses, or answers later and
 * what was wanted is kept until then. */
- (BOOL)mayLeaveFor:(SPPending)pending pane:(SPPane *)pane
{
  NSPreferencePaneUnselectReply reply;

  if (_current == nil)
    {
      return YES;
    }
  if (_pending != SPPendingNothing)
    {
      _pending = pending;
      ASSIGN(_pendingPane, pane);
      return NO;
    }
  reply = [[_current instance] shouldUnselect];
  if (reply == NSUnselectLater)
    {
      _pending = pending;
      ASSIGN(_pendingPane, pane);
    }
  return reply == NSUnselectNow;
}

- (void)leaveCurrent
{
  NSPreferencePane *instance = [_current instance];

  [instance willUnselect];
  [self removeCurrentView];
  [instance didUnselect];
  DESTROY(_current);
}

/* The pane, or nil for the overview.  YES once it shows. */
- (BOOL)show:(SPPane *)pane
{
  NSPreferencePane *instance;
  NSView *view = nil;

  if (pane == _current && _currentView != nil)
    {
      return YES;
    }
  if ([pane disabledReason] != nil)
    {
      NSRunAlertPanel(NSLocalizedString(@"Not Compatible", @""),
        @"%@", nil, nil, nil, [pane disabledReason]);
      return NO;
    }
  if (![self mayLeaveFor: SPPendingShow pane: pane])
    {
      return NO;
    }
  if (_current != nil)
    {
      [self leaveCurrent];
    }
  else if (_currentView != nil)
    {
      [self removeCurrentView];
    }

  if (pane != nil)
    {
      instance = [pane instance];
      NS_DURING
        {
          view = [instance loadMainView];
        }
      NS_HANDLER
        {
          NSLog(@"%@: %@", [pane path], localException);
        }
      NS_ENDHANDLER
      if (view != nil)
        {
          _current = [pane retain];
          [instance willSelect];
          [self install: view title: [pane label]];
          if ([instance initialKeyView] != view)
            {
              [_window makeFirstResponder: [instance initialKeyView]];
            }
          [instance didSelect];
          [self fit];
          return YES;
        }
      NSRunAlertPanel([pane label], @"%@", nil, nil, nil,
        NSLocalizedString(@"The pane could not be loaded.", @""));
    }
  [self install: _grid title: NSLocalizedString(@"System Preferences", @"")];
  [self fit];
  [self focusSearch];
  return pane == nil;
}

- (void)choose:(SPPane *)pane
{
  if ([self show: pane])
    {
      [self remember: pane ? (id)pane : (id)[NSNull null]];
    }
}

- (void)goTo:(NSUInteger)position
{
  id entry = [_history objectAtIndex: position];

  if ([self show: entry == [NSNull null] ? nil : entry])
    {
      _position = position;
      [self updateButtons];
    }
}

- (void)goBack:(id)sender
{
  if (_position > 0)
    {
      [self goTo: _position - 1];
    }
}

- (void)goForward:(id)sender
{
  if (_position + 1 < [_history count])
    {
      [self goTo: _position + 1];
    }
}

- (void)showAll:(id)sender
{
  [_searchField setStringValue: @""];
  DESTROY(_searched);
  [_grid setSearch: @""];
  [self choose: nil];
}

- (void)gridChosePane:(SPPane *)pane
{
  [self choose: pane];
}

- (void)unselectReplied:(NSNotification *)notification
{
  SPPending pending = _pending;
  SPPane *pane = [[_pendingPane retain] autorelease];

  if (_current == nil || [notification object] != [_current instance]
    || pending == SPPendingNothing)
    {
      return;
    }
  _pending = SPPendingNothing;
  DESTROY(_pendingPane);
  if ([[notification name]
    isEqualToString: @"NSPreferencePaneCancelUnselectNotification"])
    {
      if (pending == SPPendingQuit)
        {
          [NSApp replyToApplicationShouldTerminate: NO];
        }
      return;
    }
  [self leaveCurrent];
  if (pending == SPPendingQuit)
    {
      [NSApp replyToApplicationShouldTerminate: YES];
    }
  else if (pending == SPPendingClose)
    {
      [_window close];
    }
  else
    {
      [self choose: pane];
    }
}

#pragma mark - Search

/* Typing on the overview searches. */
- (void)focusSearch
{
  [_window makeFirstResponder: _searchField];
  /* Focusing selects the text, which the next key would then replace. */
  [[_searchField currentEditor] setSelectedRange:
    NSMakeRange([[_searchField stringValue] length], 0)];
}

- (void)searchChanged:(id)sender
{
  NSString *text = [[[_searchField stringValue] copy] autorelease];

  /* The field also sends its action when editing ends, for instance as a
     pane opens; only a changed text may move away from what is shown. */
  if ([text isEqualToString: _searched ? _searched : @""])
    {
      return;
    }
  ASSIGN(_searched, text);
  /* Searching looks through the overview. */
  if (_current != nil && [text length])
    {
      [self choose: nil];
    }
  [_grid setSearch: text];
}

- (BOOL)control:(NSControl *)control
       textView:(NSTextView *)textView
doCommandBySelector:(SEL)command
{
  NSArray *visible = [_grid visiblePanes];

  if (sel_isEqual(command, @selector(insertNewline:))
    && [[textView string] length] && [visible count] == 1)
    {
      [self choose: [visible objectAtIndex: 0]];
      return YES;
    }
  return NO;
}

- (void)cancelOperation:(id)sender
{
  [self showAll: sender];
}

#pragma mark - Opening from outside

- (void)openTarget:(NSString *)target
{
  SPPane *pane;

  if ([target length] == 0)
    {
      [self showAll: nil];
      return;
    }
  for (pane in _panes)
    {
      if ([pane matchesTarget: target])
        {
          [self choose: pane];
          return;
        }
    }
  NSLog(@"No preference pane matches %@", target);
}

- (oneway void)openPane:(NSString *)target
{
  if (_panes == nil)
    {
      ASSIGNCOPY(_launchTarget, target);
      return;
    }
  [NSApp activateIgnoringOtherApps: YES];
  [_window makeKeyAndOrderFront: nil];
  [self openTarget: target];
}

/* Workspace opens a pane by the path of its bundle. */
- (BOOL)application:(NSApplication *)application openFile:(NSString *)file
{
  if (![[file pathExtension] isEqualToString: @"prefPane"])
    {
      return NO;
    }
  [self openPane: file];
  return YES;
}

#pragma mark - Application

/* Placed once; from then on only the user moves the top edge.  It starts
 * high up, as taller panes grow downwards only. */
- (void)placeWindow
{
  NSRect screen = [[NSScreen mainScreen] visibleFrame];
  NSRect frame = [_window frame];
  CGFloat height = MIN(NSHeight(frame), NSHeight(screen));
  CGFloat top = NSMaxY(screen) - floor((NSHeight(screen) - height) / 4);

  [_window setFrame: NSMakeRect(
    floor(NSMidX(screen) - NSWidth(frame) / 2), top - height,
    NSWidth(frame), height)
            display: NO];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];

  [center addObserver: self selector: @selector(unselectReplied:)
    name: @"NSPreferencePaneDoUnselectNotification" object: nil];
  [center addObserver: self selector: @selector(unselectReplied:)
    name: @"NSPreferencePaneCancelUnselectNotification" object: nil];
  [self makeWindow];
  _panes = [[SPPane installedPanes] retain];
  _grid = [[SPGridView alloc] initWithWidth: kWindowWidth
                                      panes: _panes
                                     target: self];
  [self install: _grid title: NSLocalizedString(@"System Preferences", @"")];
  [self fit];
  [self updateButtons];
  if (![_window setFrameUsingName: kFrameName])
    {
      [self placeWindow];
    }
  /* From here on every move and change of height is saved. */
  [_window setFrameAutosaveName: kFrameName];
  [_window makeKeyAndOrderFront: nil];
  [self focusSearch];
  if (_launchTarget != nil)
    {
      [self openTarget: _launchTarget];
    }
}

- (void)changeFont:(id)sender
{
  id instance = [_current instance];

  if ([instance respondsToSelector: @selector(changeFont:)])
    {
      [instance changeFont: sender];
    }
}

- (BOOL)windowShouldClose:(id)sender
{
  if (![self mayLeaveFor: SPPendingClose pane: nil])
    {
      return NO;
    }
  if (_current != nil)
    {
      [self leaveCurrent];
    }
  return YES;
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)app
{
  if (![self mayLeaveFor: SPPendingQuit pane: nil])
    {
      return _pending == SPPendingQuit ? NSTerminateLater : NSTerminateCancel;
    }
  if (_current != nil)
    {
      [self leaveCurrent];
    }
  return NSTerminateNow;
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app
{
  return YES;
}

@end
