/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "CrashReporterController.h"
#import <AppKit/AppKit.h>
#import <GSCrashReport.h>
#import <GSCrashConstants.h>
#import <GSCrashPlatform.h>
#import "AppearanceMetrics.h"
#import "GSCrashReportText.h"

@class GSCrashDetailsWindowController;

@interface GSCrashDetailsWindowController : NSWindowController
{
  GSCrashReport *_report;
}
- (instancetype)initWithReport:(GSCrashReport *)report;
@end

/* ------------------------------------------------------------------ */
/* Small helpers                                                       */
/* ------------------------------------------------------------------ */

static NSString *
gscr_path_for_tool (NSString *tool)
{
  NSArray *searchPaths = @[
    [[[NSProcessInfo processInfo] environment][@"PATH"]
      componentsSeparatedByString:@":"],
    @[@"/System/Library/CoreServices",
      @"/System/bin", @"/usr/local/bin", @"/usr/bin"]
  ];
  NSMutableArray *dirs = [NSMutableArray array];
  for (NSArray *a in searchPaths)
    for (NSString *d in a)
      if ([d length] > 0)
        [dirs addObject:d];
  for (NSString *dir in dirs)
    {
      NSString *p = [dir stringByAppendingPathComponent:tool];
      if ([[NSFileManager defaultManager] isExecutableFileAtPath:p])
        return p;
    }
  return nil;
}

static void
gscr_launch_tool (NSString *tool, NSArray *args)
{
  NSString *path = gscr_path_for_tool (tool);
  if (path == nil)
    return;
  NSTask *task = [[NSTask alloc] init];
  [task setLaunchPath:path];
  if (args != nil)
    [task setArguments:args];
  @try
    {
      [task launch];
    }
  @catch (id ex)
    {
      /* best-effort; ignore launch failures */
    }
}

static BOOL
gscr_tool_available (NSString *tool)
{
  return gscr_path_for_tool (tool) != nil;
}

/* ------------------------------------------------------------------ */
/* Crash report alert (SPEC 19, 21, 22)                                */
/* ------------------------------------------------------------------ */

enum
{
  GSCrashAlertClose = NSAlertFirstButtonReturn,
  GSCrashAlertShowDetails = NSAlertSecondButtonReturn,
  GSCrashAlertOpenFolder = NSAlertThirdButtonReturn
};

static BOOL
gscr_can_open_folder (void)
{
  return gscr_tool_available (@"xdg-open") || gscr_tool_available (@"gio");
}

static void
gscr_open_folder (NSString *dir)
{
  if (dir == nil)
    return;
  if (gscr_tool_available (@"xdg-open"))
    gscr_launch_tool (@"xdg-open", @[dir]);
  else
    gscr_launch_tool (@"gio", @[@"open", dir]);
}

/* NSAlert only builds its panel while it runs, so the alert is run modally
   rather than shown as a free-standing window. */
static NSAlert *
gscr_alert_for_report (GSCrashReport *report)
{
  NSAlert *alert = [[NSAlert alloc] init];
  [alert setAlertStyle:NSWarningAlertStyle];

  NSString *appName = report.applicationName ?: NSLocalizedString(@"The application", nil);
  [alert setMessageText:[NSString stringWithFormat:NSLocalizedString(@"%@ quit unexpectedly.", nil),
                            appName]];

  /* The signal, the analyzer's diagnosis and the missing core dump mean
     something to a developer, not to the person whose work just vanished;
     they stay in the details window. */
  [alert setInformativeText:
      NSLocalizedString(@"Click Show Details to see the report. It describes what the "
      @"application was doing when it quit and can help its developers "
      @"find the cause.", nil)];

  [alert addButtonWithTitle:NSLocalizedString(@"Close", nil)];
  [alert addButtonWithTitle:NSLocalizedString(@"Show Details", nil)];
  if (gscr_can_open_folder ())
    [alert addButtonWithTitle:NSLocalizedString(@"Show in Folder", nil)];
  return alert;
}

/* ------------------------------------------------------------------ */
/* Details panel (SPEC 20)                                             */
/* ------------------------------------------------------------------ */

@implementation GSCrashDetailsWindowController

- (instancetype)initWithReport:(GSCrashReport *)report
{
  _report = report;
  NSRect r = NSMakeRect (0, 0, 640, 520);
  NSWindow *win = [[NSWindow alloc] initWithContentRect:r
                                              styleMask:(NSTitledWindowMask
                                                         | NSClosableWindowMask
                                                         | NSResizableWindowMask
                                                         | NSMiniaturizableWindowMask)
                                                backing:NSBackingStoreBuffered
                                                  defer:YES];
  [win setTitle:[NSString stringWithFormat:NSLocalizedString(@"Crash Details - %@", nil),
                  (_report.applicationName ?: NSLocalizedString(@"Application", nil))]];
  [win center];
  self = [super initWithWindow:win];
  if (self == nil)
    return nil;

  NSScrollView *scroll = [[NSScrollView alloc]
    initWithFrame:[[win contentView] bounds]];
  [scroll setHasVerticalScroller:YES];
  [scroll setHasHorizontalScroller:YES];
  [scroll setAutoresizingMask:(NSViewWidthSizable | NSViewHeightSizable)];

  NSTextView *tv = [[NSTextView alloc]
    initWithFrame:[[win contentView] bounds]];
  [tv setEditable:NO];
  [tv setSelectable:YES];
  [tv setTextContainerInset:NSMakeSize (METRICS_SPACE_8, METRICS_SPACE_8)];
  /* Long paths and frames scroll sideways instead of wrapping into the
     label column */
  [tv setHorizontallyResizable:YES];
  [tv setMaxSize:NSMakeSize (FLT_MAX, FLT_MAX)];
  [[tv textContainer] setWidthTracksTextView:NO];
  [[tv textContainer] setContainerSize:NSMakeSize (FLT_MAX, FLT_MAX)];
  [tv setString:[GSCrashReportText detailsForReport:_report]];
  /* The labels and backtraces line up in columns only in a monospaced
     face. The user's fixed-pitch font is Courier, which the system does
     not ship, so GNUstep substitutes a proportional face; Source Code Pro
     is the monospaced face installed with the system fonts. */
  [tv setFont:[[NSFontManager sharedFontManager]
                fontWithFamily:@"Source Code Pro"
                        traits:0
                        weight:5
                          size:11]];
  [scroll setDocumentView:tv];
  [[win contentView] addSubview:scroll];
  return self;
}

@end

/* ------------------------------------------------------------------ */
/* Main controller / app delegate                                      */
/* ------------------------------------------------------------------ */

@implementation CrashReporterController

{
  NSWindow *_mainWindow;
  NSTableView *_tableView;
  NSButton *_showReportButton;
  NSTextField *_emptyHint;
  NSMutableArray *_reports;
  NSMutableDictionary *_detailsControllers;
  BOOL _configAlertShown;
}

- (void)applicationWillFinishLaunching:(NSNotification *)notification
{
  [self buildMainMenu];
}

- (NSMenu *)addSubmenuWithTitle:(NSString *)title toMenu:(NSMenu *)mainMenu
{
  NSMenu *menu = [[NSMenu alloc] initWithTitle:title];
  NSMenuItem *item = (NSMenuItem *)[mainMenu addItemWithTitle:title
                                                       action:NULL
                                                keyEquivalent:@""];
  [mainMenu setSubmenu:menu forItem:item];
  return menu;
}

- (void)buildMainMenu
{
  NSString *appName = NSLocalizedString(@"Crash Reporter", nil);
  NSMenu *mainMenu = [[NSMenu alloc] initWithTitle:appName];

  NSMenu *appMenu = [self addSubmenuWithTitle:appName toMenu:mainMenu];
  [appMenu addItemWithTitle:NSLocalizedString(@"About Crash Reporter", nil)
                     action:@selector (orderFrontStandardAboutPanel:)
              keyEquivalent:@""];
  [appMenu addItem:[NSMenuItem separatorItem]];
  [appMenu addItemWithTitle:NSLocalizedString(@"Hide Crash Reporter", nil)
                     action:@selector (hide:)
              keyEquivalent:@"h"];
  [appMenu addItemWithTitle:NSLocalizedString(@"Hide Others", nil)
                     action:@selector (hideOtherApplications:)
              keyEquivalent:@""];
  [appMenu addItemWithTitle:NSLocalizedString(@"Show All", nil)
                     action:@selector (unhideAllApplications:)
              keyEquivalent:@""];
  [appMenu addItem:[NSMenuItem separatorItem]];
  [appMenu addItemWithTitle:NSLocalizedString(@"Quit Crash Reporter", nil)
                     action:@selector (terminate:)
              keyEquivalent:@"q"];

  /* Untargeted, so the report text views handle them */
  NSMenu *editMenu = [self addSubmenuWithTitle:NSLocalizedString(@"Edit", nil) toMenu:mainMenu];
  [editMenu addItemWithTitle:NSLocalizedString(@"Copy", nil)
                      action:@selector (copy:)
               keyEquivalent:@"c"];
  [editMenu addItemWithTitle:NSLocalizedString(@"Select All", nil)
                      action:@selector (selectAll:)
               keyEquivalent:@"a"];

  NSMenu *windowMenu = [self addSubmenuWithTitle:NSLocalizedString(@"Window", nil) toMenu:mainMenu];
  [windowMenu addItemWithTitle:NSLocalizedString(@"Minimize", nil)
                        action:@selector (performMiniaturize:)
                 keyEquivalent:@"m"];
  [windowMenu addItemWithTitle:NSLocalizedString(@"Zoom", nil)
                        action:@selector (performZoom:)
                 keyEquivalent:@""];
  [windowMenu addItemWithTitle:NSLocalizedString(@"Close", nil)
                        action:@selector (performClose:)
                 keyEquivalent:@"w"];
  [windowMenu addItem:[NSMenuItem separatorItem]];
  [windowMenu addItemWithTitle:NSLocalizedString(@"Bring All to Front", nil)
                        action:@selector (arrangeInFront:)
                 keyEquivalent:@""];
  [NSApp setWindowsMenu:windowMenu];

  [NSApp setMainMenu:mainMenu];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
  _reports = [[NSMutableArray alloc] init];
  _detailsControllers = [[NSMutableDictionary alloc] init];

  [self ensureDaemonRunning];
  [self buildMainWindow];
  [self refreshReports];
  [self checkConfiguration];

  [[NSDistributedNotificationCenter defaultCenter]
          addObserver:self
             selector:@selector (crashDetected:)
                 name:GSCrashNotificationName
               object:nil];
}

- (void)dealloc
{
  [[NSDistributedNotificationCenter defaultCenter] removeObserver:self];
}

/* SPEC 4: partial configuration alert */
- (void)checkConfiguration
{
  id<GSCrashPlatform> platform = GSCrashPlatformForCurrentOS ();
  if (platform == nil)
    return;

  BOOL coreOK = [platform isCoreDumpingEnabled];
  NSString *collector = [platform existingCrashCollector];
  BOOL unsupported = (collector != nil
                      && ![collector isEqualToString:@"none"]
                      && ![collector isEqualToString:@"kernel"]);

  if (coreOK && !unsupported)
    return;

  /* Show at most once; never block the run loop (a nested modal session in
     -applicationDidFinishLaunching: is what made the Eau alert re-present). */
  if (_configAlertShown)
    return;
  _configAlertShown = YES;

  NSAlert *alert = [[NSAlert alloc] init];
  [alert setAlertStyle:NSInformationalAlertStyle];
  [alert setMessageText:NSLocalizedString(@"Crash reports may be incomplete.", nil)];
  [alert setInformativeText:
      NSLocalizedString(@"The system is not set up to save what an application was doing when "
      @"it quit unexpectedly, so reports may lack the detail needed to find "
      @"the cause. Crash Reporter can try to set this up now.", nil)];
  [alert addButtonWithTitle:NSLocalizedString(@"Set Up", nil)];
  [alert addButtonWithTitle:NSLocalizedString(@"Not Now", nil)];

  if (_mainWindow != nil)
    {
      [alert beginSheetModalForWindow:_mainWindow
                    modalDelegate:self
                   didEndSelector:@selector
                       (configAlertDidEnd:returnCode:contextInfo:)
                      contextInfo:NULL];
    }
  else
    {
      NSModalResponse resp = [alert runModal];
      if (resp == NSAlertFirstButtonReturn)
        gscr_launch_tool (@"gs-crashctl", @[@"enable"]);
    }
}

- (void)configAlertDidEnd:(NSAlert *)alert
               returnCode:(NSInteger)returnCode
              contextInfo:(void *)contextInfo
{
  if (returnCode == NSAlertFirstButtonReturn)
    gscr_launch_tool (@"gs-crashctl", @[@"enable"]);
}

/* SPEC 4: ensure gs-crashd is started */
- (void)ensureDaemonRunning
{
  gscr_launch_tool (@"gs-crashd", nil);
}

/* Main window listing recent crashes */
- (void)buildMainWindow
{
  NSRect r = NSMakeRect (0, 0, 560, 380);
  _mainWindow = [[NSWindow alloc]
    initWithContentRect:r
              styleMask:(NSTitledWindowMask | NSClosableWindowMask
                         | NSMiniaturizableWindowMask | NSResizableWindowMask)
                backing:NSBackingStoreBuffered
                  defer:YES];
  [_mainWindow setTitle:NSLocalizedString(@"Crash Reporter", nil)];
  [_mainWindow setReleasedWhenClosed:NO];
  [_mainWindow setMinSize:NSMakeSize (METRICS_WIN_MIN_WIDTH, 240)];

  NSView *cv = [_mainWindow contentView];
  NSRect bounds = [cv bounds];

  _showReportButton = [[NSButton alloc] initWithFrame:
    NSMakeRect (NSWidth (bounds) - METRICS_CONTENT_SIDE_MARGIN
                  - METRICS_BUTTON_MIN_WIDTH,
                METRICS_CONTENT_BOTTOM_MARGIN,
                METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT)];
  [_showReportButton setTitle:NSLocalizedString(@"Show Report", nil)];
  [_showReportButton setBezelStyle:NSRoundedBezelStyle];
  [_showReportButton setKeyEquivalent:@"\r"];
  [_showReportButton setTarget:self];
  [_showReportButton setAction:@selector (showSelectedReport:)];
  [_showReportButton setEnabled:NO];
  [_showReportButton setAutoresizingMask:(NSViewMinXMargin | NSViewMaxYMargin)];
  [cv addSubview:_showReportButton];

  CGFloat listY = METRICS_CONTENT_BOTTOM_MARGIN + METRICS_BUTTON_HEIGHT
                  + METRICS_SPACE_12;
  NSRect listFrame = NSMakeRect (METRICS_CONTENT_SIDE_MARGIN, listY,
                                 NSWidth (bounds)
                                   - 2 * METRICS_CONTENT_SIDE_MARGIN,
                                 NSHeight (bounds) - listY
                                   - METRICS_CONTENT_TOP_MARGIN);
  NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:listFrame];
  [scroll setHasVerticalScroller:YES];
  [scroll setBorderType:NSBezelBorder];
  [scroll setAutoresizingMask:(NSViewWidthSizable | NSViewHeightSizable)];

  _tableView = [[NSTableView alloc] initWithFrame:[scroll bounds]];
  [self addColumnWithIdentifier:@"app" title:@"Application" width:180];
  [self addColumnWithIdentifier:@"date" title:NSLocalizedString(@"Date", nil) width:200];
  [self addColumnWithIdentifier:@"signal" title:NSLocalizedString(@"Signal", nil) width:120];
  [_tableView setDataSource:self];
  [_tableView setDelegate:self];
  [_tableView setAllowsMultipleSelection:NO];
  [_tableView setTarget:self];
  [_tableView setDoubleAction:@selector (doubleClicked:)];
  [scroll setDocumentView:_tableView];
  [_tableView sizeLastColumnToFit];
  [cv addSubview:scroll];

  /* Centered over the list, below the header row */
  _emptyHint = [[NSTextField alloc] initWithFrame:
    NSMakeRect (NSMinX (listFrame), NSMidY (listFrame) - 10,
                NSWidth (listFrame), 20)];
  [_emptyHint setStringValue:NSLocalizedString(@"No applications have quit unexpectedly", nil)];
  [_emptyHint setBezeled:NO];
  [_emptyHint setDrawsBackground:NO];
  [_emptyHint setEditable:NO];
  [_emptyHint setSelectable:NO];
  [_emptyHint setAlignment:NSCenterTextAlignment];
  [_emptyHint setTextColor:[NSColor disabledControlTextColor]];
  [_emptyHint setAutoresizingMask:(NSViewWidthSizable | NSViewMinYMargin
                                   | NSViewMaxYMargin)];
  [cv addSubview:_emptyHint];

  [_mainWindow center];
  [_mainWindow makeKeyAndOrderFront:self];
}

- (void)addColumnWithIdentifier:(NSString *)identifier
                          title:(NSString *)title
                          width:(CGFloat)width
{
  NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:identifier];
  [[column headerCell] setStringValue:title];
  [column setWidth:width];
  [column setEditable:NO];
  [_tableView addTableColumn:column];
}

- (void)reportsDidChange
{
  [_tableView reloadData];
  [_emptyHint setHidden:([_reports count] > 0)];
  // Stripes behind the message would read as blank rows.
  [_tableView setUsesAlternatingRowBackgroundColors:[_emptyHint isHidden]];
  [self tableViewSelectionDidChange:nil];
}

- (void)tableViewSelectionDidChange:(NSNotification *)note
{
  [_showReportButton setEnabled:([_tableView selectedRow] >= 0)];
}

- (void)showSelectedReport:(id)sender
{
  [self showReportAtRow:[_tableView selectedRow]];
}

- (void)refreshReports
{
  [_reports removeAllObjects];
  NSString *base = GSCrashBaseDirectory ();
  NSFileManager *fm = [NSFileManager defaultManager];
  NSDirectoryEnumerator *apps =
    [fm enumeratorAtPath:base];
  for (NSString *app in apps)
    {
      NSString *appPath = [base stringByAppendingPathComponent:app];
      BOOL isDir = NO;
      [fm fileExistsAtPath:appPath isDirectory:&isDir];
      if (!isDir)
        continue;
      NSDirectoryEnumerator *crashes =
        [fm enumeratorAtPath:appPath];
      for (NSString *cr in crashes)
        {
          NSString *dir = [appPath stringByAppendingPathComponent:cr];
          BOOL d2 = NO;
          [fm fileExistsAtPath:dir isDirectory:&d2];
          if (!d2)
            continue;
          GSCrashReport *rep = [GSCrashReport reportFromDirectory:dir];
          if (rep != nil)
            [_reports addObject:rep];
        }
    }
  [_reports sortUsingComparator:^NSComparisonResult (id a, id b) {
    NSDate *da = [(GSCrashReport *)a timestamp];
    NSDate *db = [(GSCrashReport *)b timestamp];
    return [db compare:da];
  }];
  [self reportsDidChange];
}

/* NSTableViewDataSource */
- (NSInteger)numberOfRowsInTableView:(NSTableView *)tv
{
  return [_reports count];
}

- (id)tableView:(NSTableView *)tv
      objectValueForTableColumn:(NSTableColumn *)col
                            row:(NSInteger)row
{
  if (row < 0 || row >= (NSInteger)[_reports count])
    return nil;
  GSCrashReport *r = _reports[row];
  NSString *id = [col identifier];
  if ([id isEqualToString:@"app"])
    return r.applicationName ?: NSLocalizedString(@"(unknown)", nil);
  if ([id isEqualToString:@"date"])
    return [GSCrashReportText stringFromDate:r.timestamp];
  if ([id isEqualToString:@"signal"])
    return r.signal ?: @"?";
  return nil;
}

- (void)doubleClicked:(id)sender
{
  [self showReportAtRow:[_tableView clickedRow]];
}

- (void)showReportAtRow:(NSInteger)row
{
  if (row < 0 || row >= (NSInteger)[_reports count])
    return;
  [self presentReport:_reports[row]];
}

- (void)presentReport:(GSCrashReport *)report
{
  NSInteger choice = [gscr_alert_for_report (report) runModal];
  if (choice == GSCrashAlertShowDetails)
    [self showDetailsForReport:report];
  else if (choice == GSCrashAlertOpenFolder)
    gscr_open_folder (report.crashDirectory);
}

/* One details window per report, brought forward when asked for again */
- (void)showDetailsForReport:(GSCrashReport *)report
{
  NSString *key = report.crashDirectory ?: @"";
  GSCrashDetailsWindowController *wc = _detailsControllers[key];
  if (wc == nil)
    {
      wc = [[GSCrashDetailsWindowController alloc] initWithReport:report];
      _detailsControllers[key] = wc;
    }
  [wc showWindow:self];
}

/* SPEC 4: handle incoming crash notifications */
- (void)crashDetected:(NSNotification *)note
{
  NSDictionary *ui = [note userInfo];
  NSString *dir = [ui objectForKey:GSCrashNotificationCrashDirKey];
  if (dir == nil)
    return;
  GSCrashReport *rep = [GSCrashReport reportFromDirectory:dir];
  if (rep == nil)
    return;
  [_reports insertObject:rep atIndex:0];
  [self reportsDidChange];
  [self presentReport:rep];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app
{
  return NO;
}

@end
