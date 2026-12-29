#import <AppKit/AppKit.h>

#import "ScoreEngine.h"
#import "ScorePage.h"
#import "ScoreView.h"

@interface AppController : NSObject
{
  ScoreEngine *_engine;
  NSWindow *_window;
  ScoreView *_view;
  NSString *_title;
  NSUInteger _page;
  NSUInteger _pages;
}
- (BOOL) openPath: (NSString *)path;
@end

@implementation AppController

- (void) fail: (NSString *)error
{
  NSLog(@"Scores: %@", error);
  NSRunAlertPanel(NSLocalizedString(@"Scores", nil), @"%@",
                  NSLocalizedString(@"OK", nil), nil, nil, error);
}

- (void) makeWindow
{
  NSScrollView *scroll;

  if (_window != nil)
    return;
  _window = [[NSWindow alloc]
    initWithContentRect: NSMakeRect(80, 80, 900, 660)
              styleMask: NSTitledWindowMask | NSClosableWindowMask
                         | NSMiniaturizableWindowMask | NSResizableWindowMask
                backing: NSBackingStoreBuffered
                  defer: NO];
  [_window setReleasedWhenClosed: NO];
  [_window setTitle: NSLocalizedString(@"Scores", nil)];
  scroll = [[NSScrollView alloc]
    initWithFrame: [[_window contentView] bounds]];
  [scroll setHasVerticalScroller: YES];
  [scroll setHasHorizontalScroller: YES];
  [scroll setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
  _view = [[ScoreView alloc] initWithFrame: [scroll bounds]];
  [scroll setDocumentView: _view];
  [[_window contentView] addSubview: scroll];
  [_window makeFirstResponder: _view];
  [_window makeKeyAndOrderFront: nil];
}

- (void) showPage: (NSUInteger)number
{
  NSString *error = nil;
  ScorePage *page = [_engine page: number error: &error];

  if (page == nil)
    {
      [self fail: error];
      return;
    }
  _page = number;
  [_view setPage: page];
  [_view scrollPoint: NSZeroPoint];
  [_window setTitle: [NSString stringWithFormat: @"%@ (%lu/%lu)", _title,
    (unsigned long)(_page + 1), (unsigned long)_pages]];
}

- (BOOL) openPath: (NSString *)path
{
  NSString *error = nil;
  NSUInteger pages;

  [self makeWindow];
  pages = [_engine openScore: path error: &error];
  if (pages == 0)
    {
      [self fail: error];
      return NO;
    }
  _pages = pages;
  _title = [path lastPathComponent];
  [self showPage: 0];
  return YES;
}

- (BOOL) application: (NSApplication *)app openFile: (NSString *)path
{
  return [self openPath: path];
}

- (void) openDocument: (id)sender
{
  NSOpenPanel *panel = [NSOpenPanel openPanel];

  if ([panel runModalForTypes:
        [NSArray arrayWithObjects: @"mscz", @"mscx", nil]] == NSOKButton)
    [self openPath: [panel filename]];
}

- (void) nextPage: (id)sender
{
  if (_page + 1 < _pages)
    [self showPage: _page + 1];
}

- (void) previousPage: (id)sender
{
  if (_page > 0)
    [self showPage: _page - 1];
}

- (void) zoomIn: (id)sender
{
  [_view setZoom: [_view zoom] * 1.25];
}

- (void) zoomOut: (id)sender
{
  [_view setZoom: [_view zoom] / 1.25];
}

- (void) applicationWillFinishLaunching: (NSNotification *)note
{
  NSString *path, *error = nil;
  NSMenu *menu = [NSMenu new];
  NSMenu *file = [NSMenu new];
  NSMenu *view = [NSMenu new];
  NSMenuItem *item;

  item = (NSMenuItem *)[menu addItemWithTitle: NSLocalizedString(@"File", nil)
                                       action: NULL keyEquivalent: @""];
  [file addItemWithTitle: NSLocalizedString(@"Open…", nil)
                  action: @selector(openDocument:) keyEquivalent: @"o"];
  [menu setSubmenu: file forItem: item];
  item = (NSMenuItem *)[menu addItemWithTitle: NSLocalizedString(@"View", nil)
                                       action: NULL keyEquivalent: @""];
  [view addItemWithTitle: NSLocalizedString(@"Next Page", nil)
                  action: @selector(nextPage:) keyEquivalent: @"]"];
  [view addItemWithTitle: NSLocalizedString(@"Previous Page", nil)
                  action: @selector(previousPage:) keyEquivalent: @"["];
  [view addItemWithTitle: NSLocalizedString(@"Zoom In", nil)
                  action: @selector(zoomIn:) keyEquivalent: @"+"];
  [view addItemWithTitle: NSLocalizedString(@"Zoom Out", nil)
                  action: @selector(zoomOut:) keyEquivalent: @"-"];
  [menu setSubmenu: view forItem: item];
  [menu addItemWithTitle: NSLocalizedString(@"Quit", nil)
                  action: @selector(terminate:) keyEquivalent: @"q"];
  [NSApp setMainMenu: menu];

  path = [[NSUserDefaults standardUserDefaults] stringForKey: @"ScoreEngine"];
  if (path == nil)
    path = @"/System/Library/Tools/score-engine";
  _engine = [ScoreEngine new];
  if (![_engine startAtPath: path error: &error])
    [self fail: error];
}

- (void) applicationDidFinishLaunching: (NSNotification *)note
{
  [self makeWindow];
}

- (void) applicationWillTerminate: (NSNotification *)note
{
  [_engine stop];
}

@end

int
main(int argc, const char **argv)
{
  /* NSApplication does not retain its delegate. */
  static AppController *controller;

  controller = [AppController new];
  [[NSApplication sharedApplication] setDelegate: (id)controller];
  return NSApplicationMain(argc, argv);
}
