/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ConsoleController.h"
#import "AppearanceMetrics.h"
#import <stdarg.h>
#import <sys/stat.h>

#define ConsoleDebugLog(...) ((void)0)

static const CGFloat kDefaultLogListWidth = 200.0;
/* Share of the right side given to the message list over the detail text. */
static const CGFloat kDefaultMessageListFraction = 0.7;

static ConsoleController *sharedInstance = nil;

// Marks the New System Log Query name field for the text delegate
static const NSInteger kQueryNameFieldTag = 4201;
static NSString *const kUserQueriesKey = @"UserLogQueries";

// The theme draws the disclosure triangle in a box as tall as the arrow
// image plus 5px, pinned to the top of the row, which leaves it above the
// row text. Moving the box to the middle of the row lines the two up, and
// clicks hit the triangle where it is drawn.
@interface ConsoleSourceListView : NSOutlineView
@end

@implementation ConsoleSourceListView

- (NSRect)frameOfOutlineCellAtRow:(NSInteger)row
{
    NSRect frame = [super frameOfOutlineCellAtRow:row];
    if (NSIsEmptyRect(frame)) {
        return frame;
    }
    NSImage *arrow = [NSImage imageNamed:@"common_ArrowRightH"];
    CGFloat boxHeight = [arrow size].height + 5;
    CGFloat offset = floor((NSHeight([self rectOfRow:row]) - boxHeight) / 2);
    if (offset > 0) {
        frame.origin.y += offset;
    }
    return frame;
}

@end

@implementation ConsoleController

+ (ConsoleController *)sharedController
{
    if (!sharedInstance) {
        sharedInstance = [[ConsoleController alloc] init];
    }
    return sharedInstance;
}

- (id)init
{
    self = [super init];
    if (self) {
        _logSources = [[NSMutableArray alloc] init];
        _allLogEntries = [[NSMutableArray alloc] init];
        _filteredLogEntries = [[NSMutableArray alloc] init];
        _queries = [[NSMutableArray alloc] init];
        _currentQuery = nil;
        _currentSourceName = nil;
        _currentSourcePrefix = nil;
        
        _maxLogEntries = 10000;
        _refreshInterval = 1.0;
        
        _logEntriesLock = [[NSLock alloc] init];
        _showingLogList = YES;
        _logListWidth = kDefaultLogListWidth;
        
        [self loadConfiguration];
        [self initializeLogSources];
        [self createDefaultQueries];
    }
    return self;
}

- (void)dealloc
{
    [self stopMonitoring];
    [_logSources release];
    [_allLogEntries release];
    [_filteredLogEntries release];
    [_queries release];
    [_currentQuery release];
    [_currentSourceName release];
    [_currentSourcePrefix release];
    [_logEntriesLock release];
    [_detailHint release];
    [super dealloc];
}

- (void)awakeFromNib
{
    // Configure table view
    if (_logTableView) {
        [_logTableView setTarget:self];
        [_logTableView setDoubleAction:@selector(showDetailForSelectedLog:)];
    }
    
    // Configure split view
    if (_splitView) {
        [_splitView setPosition:kDefaultLogListWidth ofDividerAtIndex:0];
    }
    
    // Start monitoring
    [self startMonitoring];
    
    // Update UI
    [self updateLogList];
    [self updateLogTable];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    // If no nib/gorm loaded, create programmatic UI
    if (!_mainWindow) {
        [self createMenu];
        [self createProgrammaticUI];
    }
    
    [self relaunchWithSudoIfNeeded];
    if (_mainWindow == nil) {
        return;
    }
    
    // Start monitoring
    [self startMonitoring];
}

- (BOOL)hasReadableSystemLogs
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *paths = @[
        @"/var/log/syslog",
        @"/var/log/messages",
        @"/var/log/system.log",
        @"/var/log/auth.log",
        @"/var/log/secure"
    ];
    for (NSString *path in paths) {
        if ([fm fileExistsAtPath:path] && [fm isReadableFileAtPath:path]) {
            return YES;
        }
    }
    return NO;
}

- (BOOL)hasUnreadableSystemLogs
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *paths = @[
        @"/var/log/syslog",
        @"/var/log/messages",
        @"/var/log/system.log",
        @"/var/log/auth.log",
        @"/var/log/secure"
    ];
    for (NSString *path in paths) {
        if ([fm fileExistsAtPath:path] && ![fm isReadableFileAtPath:path]) {
            return YES;
        }
    }
    return NO;
}

- (void)relaunchWithSudoIfNeeded
{
    NSDictionary *env = [[NSProcessInfo processInfo] environment];
    if ([env objectForKey:@"CONSOLE_ELEVATED"]) {
        return;
    }
    
    if ([self hasReadableSystemLogs] || ![self hasUnreadableSystemLogs]) {
        return;
    }
    
    NSString *sudoPath = @"/usr/bin/sudo";
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:sudoPath]) {
        return;
    }

    NSString *askpassPath = [env objectForKey:@"SUDO_ASKPASS"];
    if (!askpassPath || ![[NSFileManager defaultManager] isExecutableFileAtPath:askpassPath]) {
        return;
    }
    
    NSString *exePath = [[NSBundle mainBundle] executablePath];
    if (!exePath) {
        return;
    }
    
    NSMutableDictionary *newEnv = [NSMutableDictionary dictionaryWithDictionary:env];
    [newEnv setObject:@"1" forKey:@"CONSOLE_ELEVATED"];
    [newEnv setObject:NSHomeDirectory() forKey:@"CONSOLE_ORIGINAL_HOME"];
    
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:sudoPath];
    [task setArguments:@[@"-A", @"-E", exePath]];
    [task setEnvironment:newEnv];
    
    @try {
        [task launch];
        [NSApp terminate:nil];
    } @catch (NSException *exception) {
        NSDebugLLog(@"gwcomp", @"Failed to relaunch with sudo: %@", exception);
    }
    
    [task release];
}

- (NSMenu *)addSubmenuWithTitle:(NSString *)title toMenu:(NSMenu *)mainMenu
{
    NSMenuItem *item = (NSMenuItem *)[mainMenu addItemWithTitle:title action:NULL keyEquivalent:@""];
    NSMenu *submenu = [[NSMenu alloc] initWithTitle:title];
    [mainMenu setSubmenu:submenu forItem:item];
    [submenu release];
    return submenu;
}

- (void)addItemWithTitle:(NSString *)title action:(SEL)action
           keyEquivalent:(NSString *)key toMenu:(NSMenu *)menu
{
    [(NSMenuItem *)[menu addItemWithTitle:title action:action keyEquivalent:key] setTarget:self];
}

- (void)createMenu
{
    NSMenu *mainMenu = [[NSMenu alloc] initWithTitle:@"Console"];

    NSMenu *appMenu = [self addSubmenuWithTitle:@"Console" toMenu:mainMenu];
    [appMenu addItemWithTitle:NSLocalizedString(@"About Console", nil) action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:NSLocalizedString(@"Hide Console", nil) action:@selector(hide:) keyEquivalent:@"h"];
    [appMenu addItemWithTitle:NSLocalizedString(@"Hide Others", nil) action:@selector(hideOtherApplications:) keyEquivalent:@""];
    [appMenu addItemWithTitle:NSLocalizedString(@"Show All", nil) action:@selector(unhideAllApplications:) keyEquivalent:@""];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:NSLocalizedString(@"Quit Console", nil) action:@selector(terminate:) keyEquivalent:@"q"];

    NSMenu *fileMenu = [self addSubmenuWithTitle:NSLocalizedString(@"File", nil) toMenu:mainMenu];
    [self addItemWithTitle:NSLocalizedString(@"New System Log Query...", nil) action:@selector(newQuery:)
             keyEquivalent:@"n" toMenu:fileMenu];
    [self addItemWithTitle:NSLocalizedString(@"Delete Log Query", nil) action:@selector(deleteQuery:)
             keyEquivalent:@"" toMenu:fileMenu];
    [fileMenu addItem:[NSMenuItem separatorItem]];
    [self addItemWithTitle:NSLocalizedString(@"Save a Copy As...", nil) action:@selector(saveLogToFile:)
             keyEquivalent:@"s" toMenu:fileMenu];

    // Untargeted, so the search field and the detail text get them first;
    // with the log list focused, copy: reaches this controller as delegate
    NSMenu *editMenu = [self addSubmenuWithTitle:NSLocalizedString(@"Edit", nil) toMenu:mainMenu];
    [editMenu addItemWithTitle:NSLocalizedString(@"Cut", nil) action:@selector(cut:) keyEquivalent:@"x"];
    [editMenu addItemWithTitle:NSLocalizedString(@"Copy", nil) action:@selector(copy:) keyEquivalent:@"c"];
    [editMenu addItemWithTitle:NSLocalizedString(@"Paste", nil) action:@selector(paste:) keyEquivalent:@"v"];
    [editMenu addItemWithTitle:NSLocalizedString(@"Select All", nil) action:@selector(selectAll:) keyEquivalent:@"a"];
    [editMenu addItem:[NSMenuItem separatorItem]];
    [self addItemWithTitle:NSLocalizedString(@"Clear Log Entries", nil) action:@selector(clearLogs:)
             keyEquivalent:@"k" toMenu:editMenu];

    NSMenu *viewMenu = [self addSubmenuWithTitle:NSLocalizedString(@"View", nil) toMenu:mainMenu];
    [self addItemWithTitle:NSLocalizedString(@"Hide Log List", nil) action:@selector(toggleLogList:)
             keyEquivalent:@"l" toMenu:viewMenu];

    NSMenu *windowMenu = [self addSubmenuWithTitle:NSLocalizedString(@"Window", nil) toMenu:mainMenu];
    [windowMenu addItemWithTitle:NSLocalizedString(@"Minimize", nil) action:@selector(performMiniaturize:) keyEquivalent:@"m"];
    [windowMenu addItemWithTitle:NSLocalizedString(@"Zoom", nil) action:@selector(performZoom:) keyEquivalent:@""];
    [windowMenu addItemWithTitle:NSLocalizedString(@"Close", nil) action:@selector(performClose:) keyEquivalent:@"w"];
    [NSApp setWindowsMenu:windowMenu];

    [NSApp setMainMenu:mainMenu];
    [mainMenu release];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
    if ([item action] == @selector(toggleLogList:)) {
        [item setTitle:_showingLogList ? NSLocalizedString(@"Hide Log List", nil) : NSLocalizedString(@"Show Log List", nil)];
    } else if ([item action] == @selector(copy:)) {
        return [_logTableView selectedRow] >= 0;
    } else if ([item action] == @selector(deleteQuery:)) {
        // only the user's own queries, not the built-in ones
        return [_currentQuery isUserDefined];
    }
    return YES;
}

- (NSSplitView *)thinSplitViewWithFrame:(NSRect)frame vertical:(BOOL)vertical
{
    NSSplitView *split = [[NSSplitView alloc] initWithFrame:frame];
    [split setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [split setVertical:vertical];
    [split setDividerStyle:NSSplitViewDividerStyleThin];
    return [split autorelease];
}

- (void)addLogColumnWithIdentifier:(NSString *)identifier title:(NSString *)title width:(CGFloat)width
{
    NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:identifier];
    [[column headerCell] setStringValue:title];
    [column setWidth:width];
    [column setMinWidth:40];
    [column setEditable:NO];
    [_logTableView addTableColumn:column];
    [column release];
}

- (void)createProgrammaticUI
{
    _mainWindow = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 960, 600)
                                              styleMask:NSTitledWindowMask |
                                                       NSClosableWindowMask |
                                                       NSMiniaturizableWindowMask |
                                                       NSResizableWindowMask
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
    [_mainWindow setTitle:NSLocalizedString(@"Console", nil)];
    [_mainWindow setDelegate:self];
    [_mainWindow setMinSize:NSMakeSize(640, 400)];
    [_mainWindow center];
    // Restores the saved frame now, so the splits below start from it
    [_mainWindow setFrameAutosaveName:@"ConsoleMainWindow"];
    NSRect contentBounds = [[_mainWindow contentView] bounds];

    _splitView = [[self thinSplitViewWithFrame:contentBounds vertical:YES] retain];
    [[_mainWindow contentView] addSubview:_splitView];

    // Left side: the log sources; its groups name themselves, so no header
    NSScrollView *leftScroll = [[NSScrollView alloc] initWithFrame:
        NSMakeRect(0, 0, kDefaultLogListWidth, NSHeight(contentBounds))];
    [leftScroll setHasVerticalScroller:YES];
    [leftScroll setAutohidesScrollers:YES];
    [leftScroll setBorderType:NSNoBorder];
    [leftScroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

    _logListView = [[ConsoleSourceListView alloc] initWithFrame:[[leftScroll contentView] bounds]];
    [_logListView setDataSource:self];
    [_logListView setDelegate:self];
    [_logListView setHeaderView:nil];
    // The cell inset is half the spacing; 12 keeps the triangles 6px off
    // the pane's edge instead of nearly touching it
    [_logListView setIntercellSpacing:
        NSMakeSize(12, [_logListView intercellSpacing].height)];
    [_logListView setColumnAutoresizingStyle:NSTableViewLastColumnOnlyAutoresizingStyle];

    NSTableColumn *nameColumn = [[NSTableColumn alloc] initWithIdentifier:@"name"];
    [nameColumn setEditable:NO];
    [_logListView addTableColumn:nameColumn];
    [nameColumn release];

    [_logListView setOutlineTableColumn:[_logListView tableColumnWithIdentifier:@"name"]];
    [leftScroll setDocumentView:_logListView];
    [_logListView sizeLastColumnToFit];
    [_splitView addSubview:leftScroll];
    [leftScroll release];

    // Right side: search and messages above, details of the selection below
    NSRect rightFrame = NSMakeRect(0, 0, NSWidth(contentBounds) - kDefaultLogListWidth,
                                   NSHeight(contentBounds));
    NSSplitView *rightSplit = [self thinSplitViewWithFrame:rightFrame vertical:NO];

    NSView *topPanel = [[NSView alloc] initWithFrame:
        NSMakeRect(0, 0, NSWidth(rightFrame), floor(NSHeight(rightFrame) * kDefaultMessageListFraction))];
    [topPanel setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

    CGFloat topHeight = NSHeight([topPanel bounds]);
    CGFloat topWidth = NSWidth([topPanel bounds]);
    CGFloat searchHeight = 22.0;
    CGFloat searchMargin = 8.0;
    NSRect searchFrame = NSMakeRect(searchMargin, topHeight - searchHeight - searchMargin,
                                    topWidth - 2 * searchMargin, searchHeight);
    BOOL themeSearch = [NSSearchFieldCell instancesRespondToSelector:@selector(EAUsearchButtonRectForBounds:)];
    if (themeSearch)
      {
        _searchField = [[NSSearchField alloc] initWithFrame:searchFrame];
      }
    else
      {
        NSTextField *tf = [[NSTextField alloc] initWithFrame:searchFrame];
        [tf setBezeled:YES];
        [tf setBezelStyle:NSTextFieldRoundedBezel];
        [tf setEditable:YES];
        [tf setSelectable:YES];
        _searchField = (NSTextField *)tf;
      }
    [_searchField setTarget:self];
    [_searchField setAction:@selector(search:)];
    [_searchField setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    [(id)_searchField setPlaceholderString:NSLocalizedString(@"Search", nil)];
    [[_searchField cell] setSendsActionOnEndEditing:NO];
    [topPanel addSubview:_searchField];

    // Messages are cut to the column; the detail text below shows them whole
    NSScrollView *tableScroll = [[NSScrollView alloc] initWithFrame:
        NSMakeRect(0, 0, topWidth, topHeight - searchHeight - 2 * searchMargin)];
    [tableScroll setHasVerticalScroller:YES];
    [tableScroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

    _logTableView = [[NSTableView alloc] initWithFrame:[[tableScroll contentView] bounds]];
    [_logTableView setDataSource:self];
    [_logTableView setDelegate:self];
    [_logTableView setTarget:self];
    [_logTableView setDoubleAction:@selector(showDetailForSelectedLog:)];
    [_logTableView setUsesAlternatingRowBackgroundColors:YES];
    [_logTableView setColumnAutoresizingStyle:NSTableViewLastColumnOnlyAutoresizingStyle];
    [_logTableView setAutosaveName:@"ConsoleLogTable"];

    [self addLogColumnWithIdentifier:@"timestamp" title:NSLocalizedString(@"Time", nil) width:100];
    [self addLogColumnWithIdentifier:@"process" title:NSLocalizedString(@"Process", nil) width:130];
    [self addLogColumnWithIdentifier:@"priority" title:NSLocalizedString(@"Level", nil) width:60];
    [self addLogColumnWithIdentifier:@"message" title:NSLocalizedString(@"Message", nil) width:300];
    [_logTableView setAutosaveTableColumns:YES];

    [tableScroll setDocumentView:_logTableView];
    [_logTableView sizeLastColumnToFit];
    [topPanel addSubview:tableScroll];
    [tableScroll release];

    NSView *bottomPanel = [[NSView alloc] initWithFrame:
        NSMakeRect(0, 0, NSWidth(rightFrame), NSHeight(rightFrame) - NSHeight([topPanel frame]))];
    [bottomPanel setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

    NSScrollView *detailScroll = [[NSScrollView alloc] initWithFrame:[bottomPanel bounds]];
    [detailScroll setHasVerticalScroller:YES];
    [detailScroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

    _detailTextView = [[NSTextView alloc] initWithFrame:[[detailScroll contentView] bounds]];
    [_detailTextView setEditable:NO];
    [_detailTextView setSelectable:YES];
    [_detailTextView setAutoresizingMask:NSViewWidthSizable];
    // The text keeps a margin from the pane's edges like any window content
    [_detailTextView setTextContainerInset:NSMakeSize(12, 8)];
    [detailScroll setDocumentView:_detailTextView];
    [bottomPanel addSubview:detailScroll];
    [detailScroll release];

    // An empty white pane looks broken; say what will appear there
    NSRect bounds = [bottomPanel bounds];
    _detailHint = [[NSTextField alloc] initWithFrame:
        NSMakeRect(24, floor(NSMidY(bounds) - 10), NSWidth(bounds) - 48, 20)];
    [_detailHint setStringValue:NSLocalizedString(@"Select a message to see all of it here.", nil)];
    [_detailHint setEditable:NO];
    [_detailHint setSelectable:NO];
    [_detailHint setBezeled:NO];
    [_detailHint setDrawsBackground:NO];
    [_detailHint setAlignment:NSCenterTextAlignment];
    [_detailHint setTextColor:[NSColor disabledControlTextColor]];
    [_detailHint setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin | NSViewMaxYMargin];
    [bottomPanel addSubview:_detailHint];

    [rightSplit addSubview:topPanel];
    [rightSplit addSubview:bottomPanel];
    [topPanel release];
    [bottomPanel release];

    [_splitView addSubview:rightSplit];
    [_splitView adjustSubviews];
    [_splitView setPosition:kDefaultLogListWidth ofDividerAtIndex:0];
    [rightSplit adjustSubviews];
    [rightSplit setPosition:floor(NSHeight([rightSplit bounds]) * kDefaultMessageListFraction)
           ofDividerAtIndex:0];

    // Named only after the defaults are in place: a saved layout then
    // replaces them, and dragging a divider saves the new one
    [_splitView setAutosaveName:@"ConsoleSourcesSplit"];
    [_splitView adjustSubviews];
    [rightSplit setAutosaveName:@"ConsoleMessagesSplit"];
    [rightSplit adjustSubviews];

    [_mainWindow makeKeyAndOrderFront:nil];
}

// MARK: - Log Source Management

- (void)initializeLogSources
{
    ConsoleDebugLog(@"Initializing log sources...");
    // Try systemd first
    SystemdLogSource *systemdSource = [[SystemdLogSource alloc] initWithName:@"systemd journal"];
    if ([systemdSource isAvailable]) {
        [systemdSource setDelegate:self];
        [_logSources addObject:systemdSource];
        ConsoleDebugLog(@"Enabled systemd journal source");
    }
    [systemdSource release];
    
    // The ASL store, where syslogd keeps one (NextBSD); system.log is only
    // a text copy of part of it, so it is not read as the system log then
    ASLLogSource *aslSource = [[ASLLogSource alloc] initWithName:@"ASL"];
    BOOL haveASL = [aslSource isAvailable];
    if (haveASL) {
        [aslSource setDelegate:self];
        [_logSources addObject:aslSource];
    }
    [aslSource release];

    // Traditional syslog files
    NSArray *syslogPaths = haveASL ? @[] : @[
        @"/var/log/syslog",
        @"/var/log/messages",
        @"/var/log/system.log"
    ];
    
    for (NSString *path in syslogPaths) {
        SyslogLogSource *source = [[SyslogLogSource alloc] initWithLogFilePath:path];
        if ([source isAvailable]) {
            [source setDelegate:self];
            [_logSources addObject:source];
            ConsoleDebugLog(@"Enabled syslog source: %@", path);
            break;  // Only need one system log
        }
        [source release];
    }
    
    // Authentication logs
    NSArray *authPaths = @[
        @"/var/log/auth.log",
        @"/var/log/secure"
    ];
    
    for (NSString *path in authPaths) {
        SyslogLogSource *source = [[SyslogLogSource alloc] initWithLogFilePath:path];
        if ([source isAvailable]) {
            [source setDelegate:self];
            [_logSources addObject:source];
            ConsoleDebugLog(@"Enabled auth log source: %@", path);
            break;
        }
        [source release];
    }
    
    // Kernel log
    KernelLogSource *kernelSource = [[KernelLogSource alloc] initWithName:@"Kernel"];
    [kernelSource setDelegate:self];
    [_logSources addObject:kernelSource];
    ConsoleDebugLog(@"Enabled kernel log source");
    [kernelSource release];
    
    // Application logs
    NSMutableSet *readElsewhere = [NSMutableSet set];
    for (LogSource *source in _logSources) {
        if ([source isKindOfClass:[SyslogLogSource class]]) {
            [readElsewhere addObject:[(SyslogLogSource *)source logFilePath]];
        }
    }
    if (haveASL) {
        [readElsewhere addObject:[ASLLogSource textMirrorPath]];
    }
    NSArray *appLogDirs = [@[[self userLogsDirectory]]
        arrayByAddingObjectsFromArray:[self systemLogDirectories]];
    
    for (NSString *dir in appLogDirs) {
        ApplicationLogSource *source = [[ApplicationLogSource alloc] initWithLogDirectory:dir];
        [source setExcludedPaths:readElsewhere];
        if ([source isAvailable]) {
            [source setDelegate:self];
            [_logSources addObject:source];
            ConsoleDebugLog(@"Enabled application log dir: %@", dir);
        }
        [source release];
    }
}

- (void)startMonitoring
{
    ConsoleDebugLog(@"Starting monitoring (%lu sources)", (unsigned long)[_logSources count]);
    for (LogSource *source in _logSources) {
        [source start];
    }
}

- (void)stopMonitoring
{
    for (LogSource *source in _logSources) {
        [source stop];
    }
}

- (NSArray *)logSources
{
    return _logSources;
}

// MARK: - Log Entry Management

- (void)addLogEntry:(LogEntry *)entry
{
    [_logEntriesLock lock];
    
    // Add to all entries
    [_allLogEntries addObject:entry];
    
    // Enforce maximum size (circular buffer)
    while ([_allLogEntries count] > _maxLogEntries) {
        [_allLogEntries removeObjectAtIndex:0];
    }
    
    // Check if entry matches current filter
    BOOL matchesQuery = (!_currentQuery || [_currentQuery matchesLogEntry:entry]);
    BOOL matchesSource = (!_currentSourceName || [[entry sourceName] isEqualToString:_currentSourceName]);
    BOOL matchesPrefix = (!_currentSourcePrefix || ([[entry sourceName] hasPrefix:_currentSourcePrefix]));
    if (matchesQuery && matchesSource && matchesPrefix) {
        [_filteredLogEntries addObject:entry];
        
        // Enforce maximum size for filtered entries too
        while ([_filteredLogEntries count] > _maxLogEntries) {
            [_filteredLogEntries removeObjectAtIndex:0];
        }
        
        // Update UI on main thread
        [self performSelectorOnMainThread:@selector(updateLogTable)
                               withObject:nil
                            waitUntilDone:NO];
    }
    
    // Check for alerts
    if (_currentQuery && [_currentQuery alertOnMatch] && [_currentQuery matchesLogEntry:entry]) {
        [self performSelectorOnMainThread:@selector(showAlertForLogEntry:)
                               withObject:entry
                            waitUntilDone:NO];
    }
    
    [_logEntriesLock unlock];
}

- (void)addLogEntries:(NSArray *)entries
{
    if ([entries count] == 0) {
        return;
    }

    ConsoleDebugLog(@"Adding %lu log entries", (unsigned long)[entries count]);

    [_logEntriesLock lock];

    for (LogEntry *entry in entries) {
        [_allLogEntries addObject:entry];
    }

    while ([_allLogEntries count] > _maxLogEntries) {
        [_allLogEntries removeObjectAtIndex:0];
    }

    if (_currentQuery || _currentSourceName || _currentSourcePrefix) {
        for (LogEntry *entry in entries) {
            BOOL matchesQuery = (!_currentQuery || [_currentQuery matchesLogEntry:entry]);
            BOOL matchesSource = (!_currentSourceName || [[entry sourceName] isEqualToString:_currentSourceName]);
            BOOL matchesPrefix = (!_currentSourcePrefix || ([[entry sourceName] hasPrefix:_currentSourcePrefix]));
            if (matchesQuery && matchesSource && matchesPrefix) {
                [_filteredLogEntries addObject:entry];
            }
        }
    } else {
        [_filteredLogEntries addObjectsFromArray:entries];
    }

    while ([_filteredLogEntries count] > _maxLogEntries) {
        [_filteredLogEntries removeObjectAtIndex:0];
    }

    [self performSelectorOnMainThread:@selector(updateLogTable)
                           withObject:nil
                        waitUntilDone:NO];

    [_logEntriesLock unlock];
}

- (NSArray *)allLogEntries
{
    return _allLogEntries;
}

- (NSArray *)filteredLogEntries
{
    return _filteredLogEntries;
}

- (void)clearLogEntries
{
    [_logEntriesLock lock];
    [_allLogEntries removeAllObjects];
    [_filteredLogEntries removeAllObjects];
    [_logEntriesLock unlock];
    
    [self updateLogTable];
}

// MARK: - Query Management

- (void)createDefaultQueries
{
    // All Messages query
    LogQuery *allQuery = [[LogQuery alloc] initWithName:NSLocalizedString(@"All Messages", nil)];
    [self addQuery:allQuery];
    [allQuery release];
    
    // Errors and warnings
    LogQuery *errorsQuery = [[LogQuery alloc] initWithName:NSLocalizedString(@"Errors & Warnings", nil)];
    [errorsQuery setPriorityLevels:@[
        [NSNumber numberWithInt:LogPriorityEmergency],
        [NSNumber numberWithInt:LogPriorityAlert],
        [NSNumber numberWithInt:LogPriorityCritical],
        [NSNumber numberWithInt:LogPriorityError],
        [NSNumber numberWithInt:LogPriorityWarning]
    ]];
    [self addQuery:errorsQuery];
    [errorsQuery release];
    
    // System events
    LogQuery *systemQuery = [[LogQuery alloc] initWithName:NSLocalizedString(@"System Events", nil)];
    [systemQuery setProcessPattern:@"(systemd|kernel|init|syslog|rsyslog|daemon|klogd|dmesg)"];
    [self addQuery:systemQuery];
    [systemQuery release];
    
    // then the user's own, from the last launch
    [self loadUserQueries];

    // Set default query
    [self setCurrentQuery:allQuery];
}

- (NSArray *)logFilesList
{
    NSMutableArray *files = [NSMutableArray array];
    NSFileManager *fm = [NSFileManager defaultManager];
    
    for (NSString *dir in [self systemLogDirectories]) {
        NSArray *entries = [fm contentsOfDirectoryAtPath:dir error:nil];
        for (NSString *name in entries) {
            NSString *path = [dir stringByAppendingPathComponent:name];
            BOOL isDir = NO;
            if ([fm fileExistsAtPath:path isDirectory:&isDir] && !isDir && [fm isReadableFileAtPath:path]) {
                // Check if it's a log file or FIFO
                if (LogSourceIsLogFileName(name)) {
                    [files addObject:path];
                }
            }
        }
    }
    
    [files sortUsingComparator:^NSComparisonResult(id a, id b) {
        return [[(NSString *)a lastPathComponent] compare:[(NSString *)b lastPathComponent] options:NSCaseInsensitiveSearch];
    }];
    // The ASL store is a binary database, not a file to list, but it is the
    // system log where there is one, so it goes first, in place of its
    // partial text copy
    for (LogSource *source in _logSources) {
        if ([source isKindOfClass:[ASLLogSource class]]) {
            [files removeObject:[ASLLogSource textMirrorPath]];
            [files insertObject:[ASLLogSource storePath] atIndex:0];
            break;
        }
    }
    return files;
}

// Directories whose log files are tailed and listed; launchd keeps its own
// logs in a subdirectory where it runs as init (NextBSD)
- (NSArray *)systemLogDirectories
{
    NSMutableArray *dirs = [NSMutableArray arrayWithObject:@"/var/log"];
    NSString *launchdDir = @"/var/log/com.apple.launchd";
    BOOL isDir = NO;
    if ([[NSFileManager defaultManager] fileExistsAtPath:launchdDir isDirectory:&isDir] && isDir) {
        [dirs addObject:launchdDir];
    }
    [dirs addObject:@"/tmp"];
    return dirs;
}

- (NSString *)userLogsDirectory
{
    NSString *home = [[[NSProcessInfo processInfo] environment] objectForKey:@"CONSOLE_ORIGINAL_HOME"];
    if (!home) home = NSHomeDirectory();
    return [home stringByAppendingPathComponent:@"Library/Logs"];
}

- (NSArray *)userLogFilesList
{
    NSMutableArray *files = [NSMutableArray array];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *logDir = [self userLogsDirectory];
    
    NSArray *entries = [fm contentsOfDirectoryAtPath:logDir error:nil];
    for (NSString *name in entries) {
        NSString *path = [logDir stringByAppendingPathComponent:name];
        BOOL isDir = NO;
        if ([fm fileExistsAtPath:path isDirectory:&isDir] && !isDir && [fm isReadableFileAtPath:path]) {
            if (LogSourceIsLogFileName(name)) {
                [files addObject:path];
            }
        }
    }
    
    [files sortUsingComparator:^NSComparisonResult(id a, id b) {
        return [[(NSString *)a lastPathComponent] compare:[(NSString *)b lastPathComponent] options:NSCaseInsensitiveSearch];
    }];
    return files;
}

- (void)addQuery:(LogQuery *)query
{
    [_queries addObject:query];
    [self updateLogList];
}

- (void)removeQuery:(LogQuery *)query
{
    if (_currentQuery == query) {
        [_currentQuery release];
        _currentQuery = nil;
    }
    [_queries removeObject:query];
    [self updateLogList];
}

- (NSArray *)queries
{
    return _queries;
}

- (void)setCurrentQuery:(LogQuery *)query
{
    if (_currentQuery != query) {
        [_currentQuery release];
        _currentQuery = [query retain];
        
        if (_currentQuery) {
            [_currentSourceName release];
            _currentSourceName = nil;
            [_currentSourcePrefix release];
            _currentSourcePrefix = nil;
        }
        
        // Refilter all entries
        [self refilterLogEntries];
        [self updateLogTable];
        [self updateLogList];
    }
}

- (void)setCurrentSourceName:(NSString *)sourceName
{
    if (_currentSourceName != sourceName) {
        [_currentSourceName release];
        _currentSourceName = [sourceName copy];
        
        if (_currentSourceName) {
            [_currentQuery release];
            _currentQuery = nil;
            [_currentSourcePrefix release];
            _currentSourcePrefix = nil;
        }
        
        [self refilterLogEntries];
        [self updateLogTable];
        [self updateLogList];
    }
}

- (void)setCurrentSourcePrefix:(NSString *)sourcePrefix
{
    if (_currentSourcePrefix != sourcePrefix) {
        [_currentSourcePrefix release];
        _currentSourcePrefix = [sourcePrefix copy];

        if (_currentSourcePrefix) {
            [_currentQuery release];
            _currentQuery = nil;
            [_currentSourceName release];
            _currentSourceName = nil;
        }

        [self refilterLogEntries];
        [self updateLogTable];
        [self updateLogList];
    }
}

- (LogQuery *)currentQuery
{
    return _currentQuery;
}

- (void)refilterLogEntries
{
    [_logEntriesLock lock];
    
    [_filteredLogEntries removeAllObjects];
    
    if (_currentQuery) {
        [_filteredLogEntries addObjectsFromArray:[_currentQuery filterLogEntries:_allLogEntries]];
    } else if (_currentSourceName) {
        for (LogEntry *entry in _allLogEntries) {
            if ([[entry sourceName] isEqualToString:_currentSourceName]) {
                [_filteredLogEntries addObject:entry];
            }
        }
    } else if (_currentSourcePrefix) {
        for (LogEntry *entry in _allLogEntries) {
            NSString *sourceName = [entry sourceName];
            if (sourceName && [sourceName hasPrefix:_currentSourcePrefix]) {
                [_filteredLogEntries addObject:entry];
            }
        }
    } else {
        [_filteredLogEntries addObjectsFromArray:_allLogEntries];
    }
    
    [_logEntriesLock unlock];
}

// MARK: - LogSourceDelegate

- (void)logSource:(LogSource *)source didReceiveLogEntry:(LogEntry *)entry
{
    [self addLogEntry:entry];
}

- (void)logSource:(LogSource *)source didReceiveLogEntries:(NSArray *)entries
{
    [self addLogEntries:entries];
}

- (void)logSource:(LogSource *)source didEncounterError:(NSError *)error
{
    NSDebugLLog(@"gwcomp", @"Log source %@ error: %@", [source name], error);
}

// MARK: - UI Updates

- (void)updateLogTable
{
    [_logTableView reloadData];
    // A new filter can drop the selected message without a selection notice
    if ([_logTableView selectedRow] < 0 && [_detailHint isHidden]) {
        [self showDetailForSelectedLog:nil];
    }
    
    // Scroll to bottom
    if ([_filteredLogEntries count] > 0) {
        [_logTableView scrollRowToVisible:[_filteredLogEntries count] - 1];
    }
}

- (void)updateLogList
{
    [_logListView reloadData];
}

// MARK: - NSTableView DataSource

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    if (tableView == _logTableView) {
        return [_filteredLogEntries count];
    }
    return 0;
}

- (id)tableView:(NSTableView *)tableView objectValueForTableColumn:(NSTableColumn *)tableColumn row:(NSInteger)row
{
    if (tableView == _logTableView && row < [_filteredLogEntries count]) {
        LogEntry *entry = [_filteredLogEntries objectAtIndex:row];
        NSString *identifier = [tableColumn identifier];
        
        if ([identifier isEqualToString:@"timestamp"]) {
            NSDateFormatter *formatter = [[[NSDateFormatter alloc] init] autorelease];
            [formatter setDateFormat:@"HH:mm:ss.SSS"];
            return [formatter stringFromDate:[entry timestamp]];
        } else if ([identifier isEqualToString:@"process"]) {
            return [entry process];
        } else if ([identifier isEqualToString:@"message"]) {
            return [entry message];
        } else if ([identifier isEqualToString:@"priority"]) {
            return [entry priorityString];
        }
    }
    return nil;
}

// MARK: - NSOutlineView DataSource

- (NSInteger)outlineView:(NSOutlineView *)outlineView numberOfChildrenOfItem:(id)item
{
    if (item == nil) {
        return 3;  // "System Log Queries", "Log Files", "User Logs"
    }
    
    if ([item isKindOfClass:[NSString class]]) {
        NSString *category = (NSString *)item;
        if ([category isEqualToString:@"System Log Queries"]) {
            return [_queries count];
        } else if ([category isEqualToString:@"Log Files"]) {
            return [[self logFilesList] count];
        } else if ([category isEqualToString:@"User Logs"]) {
            return [[self userLogFilesList] count];
        }
    }
    
    return 0;
}

- (id)outlineView:(NSOutlineView *)outlineView child:(NSInteger)index ofItem:(id)item
{
    if (item == nil) {
        if (index == 0) return @"System Log Queries";
        if (index == 1) return @"Log Files";
        if (index == 2) return @"User Logs";
        return nil;
    }
    
    if ([item isKindOfClass:[NSString class]]) {
        NSString *category = (NSString *)item;
        if ([category isEqualToString:@"System Log Queries"]) {
            return [_queries objectAtIndex:index];
        } else if ([category isEqualToString:@"Log Files"]) {
            return [[self logFilesList] objectAtIndex:index];
        } else if ([category isEqualToString:@"User Logs"]) {
            return [[self userLogFilesList] objectAtIndex:index];
        }
    }
    
    return nil;
}

- (BOOL)outlineView:(NSOutlineView *)outlineView isItemExpandable:(id)item
{
    if (![item isKindOfClass:[NSString class]]) {
        return NO;
    }
    NSString *str = (NSString *)item;
    if ([str isEqualToString:@"System Log Queries"] || [str isEqualToString:@"Log Files"] || [str isEqualToString:@"User Logs"]) {
        return YES;
    }
    return NO;
}

/* The sidebar categories are identified by their English names; only
   the text shown is translated. */
static NSString *ConsoleCategoryTitle(NSString *category)
{
    if ([category isEqualToString:@"System Log Queries"]) {
        return NSLocalizedString(@"System Log Queries", nil);
    }
    if ([category isEqualToString:@"Log Files"]) {
        return NSLocalizedString(@"Log Files", nil);
    }
    if ([category isEqualToString:@"User Logs"]) {
        return NSLocalizedString(@"User Logs", nil);
    }
    return category;
}

- (id)outlineView:(NSOutlineView *)outlineView objectValueForTableColumn:(NSTableColumn *)tableColumn forItem:(id)item
{
    if ([item isKindOfClass:[NSString class]]) {
        NSString *str = (NSString *)item;
        if ([str hasPrefix:@"/"]) {
            // For file paths, show directory/filename
            NSString *dir = [str stringByDeletingLastPathComponent];
            NSString *file = [str lastPathComponent];
            return [NSString stringWithFormat:@"%@/%@", [dir lastPathComponent], file];
        }
        return ConsoleCategoryTitle(str);
    } else if ([item isKindOfClass:[LogQuery class]]) {
        return [(LogQuery *)item name];
    }
    return nil;
}

// GNUstep compatibility: NSOutlineViewDataSource required methods
- (id)outlineView:(NSOutlineView *)outlineView objectValueForTableColumn:(NSTableColumn *)tableColumn byItem:(id)item
{
    return [self outlineView:outlineView objectValueForTableColumn:tableColumn forItem:item];
}

- (BOOL)outlineView:(NSOutlineView *)outlineView acceptDrop:(id<NSDraggingInfo>)info item:(id)item childIndex:(NSInteger)index
{
    return NO;
}

- (NSDragOperation)outlineView:(NSOutlineView *)outlineView validateDrop:(id<NSDraggingInfo>)info proposedItem:(id)item proposedChildIndex:(NSInteger)index
{
    return NSDragOperationNone;
}

- (BOOL)outlineView:(NSOutlineView *)outlineView writeItems:(NSArray *)items toPasteboard:(NSPasteboard *)pasteboard
{
    return NO;
}

- (void)outlineView:(NSOutlineView *)outlineView setObjectValue:(id)object forTableColumn:(NSTableColumn *)tableColumn byItem:(id)item
{
    // Read-only outline view
}

- (id)outlineView:(NSOutlineView *)outlineView itemForPersistentObject:(id)object
{
    return nil;
}

- (id)outlineView:(NSOutlineView *)outlineView persistentObjectForItem:(id)item
{
    return nil;
}

- (void)outlineView:(NSOutlineView *)outlineView sortDescriptorsDidChange:(NSArray *)oldDescriptors
{
    // No-op for now
}

- (NSArray *)outlineView:(NSOutlineView *)outlineView namesOfPromisedFilesDroppedAtDestination:(NSURL *)dropDestination forDraggedItems:(NSArray *)items
{
    return nil;
}

- (void)outlineViewSelectionDidChange:(NSNotification *)notification
{
    NSInteger row = [_logListView selectedRow];
    if (row >= 0) {
        id item = [_logListView itemAtRow:row];
        
        if ([item isKindOfClass:[LogQuery class]]) {
            [self setCurrentQuery:item];
        } else if ([item isKindOfClass:[NSString class]]) {
            NSString *str = (NSString *)item;
            if ([str isEqualToString:@"Log Files"]) {
                [self setCurrentSourcePrefix:nil];
                [self setCurrentQuery:nil];
                [self setCurrentSourceName:nil];
            } else if ([str isEqualToString:@"User Logs"]) {
                [self setCurrentSourcePrefix:[self userLogsDirectory]];
                [self setCurrentQuery:nil];
                [self setCurrentSourceName:nil];
            } else if ([str isEqualToString:@"System Log Queries"]) {
                if ([_queries count] > 0) {
                    [self setCurrentQuery:[_queries objectAtIndex:0]];
                }
            } else if ([str hasPrefix:@"/"]) {
                [self setCurrentSourceName:str];
            }
        }
    }
}

- (void)outlineViewColumnDidMove:(NSNotification *)notification
{
    // No-op
}

- (void)outlineViewColumnDidResize:(NSNotification *)notification
{
    // No-op
}

- (void)outlineViewItemDidCollapse:(NSNotification *)notification
{
    // No-op
}

- (void)outlineViewItemDidExpand:(NSNotification *)notification
{
    // No-op
}

- (void)outlineViewItemWillCollapse:(NSNotification *)notification
{
    // No-op
}

- (void)outlineViewItemWillExpand:(NSNotification *)notification
{
    // No-op
}

- (void)outlineViewSelectionIsChanging:(NSNotification *)notification
{
    // No-op
}

- (BOOL)outlineView:(NSOutlineView *)outlineView shouldCollapseItem:(id)item
{
    return YES;
}

- (BOOL)outlineView:(NSOutlineView *)outlineView shouldExpandItem:(id)item
{
    return YES;
}

- (BOOL)outlineView:(NSOutlineView *)outlineView shouldEditTableColumn:(NSTableColumn *)tableColumn item:(id)item
{
    return NO;
}

- (BOOL)outlineView:(NSOutlineView *)outlineView shouldSelectItem:(id)item
{
    return YES;
}

- (BOOL)outlineView:(NSOutlineView *)outlineView shouldSelectTableColumn:(NSTableColumn *)tableColumn
{
    return YES;
}

- (BOOL)outlineView:(NSOutlineView *)outlineView shouldShowOutlineCellForItem:(id)item
{
    return [item isKindOfClass:[NSString class]];
}

- (NSCell *)outlineView:(NSOutlineView *)outlineView dataCellForTableColumn:(NSTableColumn *)tableColumn item:(id)item
{
    return nil;
}

- (void)outlineView:(NSOutlineView *)outlineView willDisplayCell:(id)cell forTableColumn:(NSTableColumn *)tableColumn item:(id)item
{
    // No-op
}

- (void)outlineView:(NSOutlineView *)outlineView willDisplayOutlineCell:(id)cell forTableColumn:(NSTableColumn *)tableColumn item:(id)item
{
    // No-op
}

- (BOOL)selectionShouldChangeInOutlineView:(NSOutlineView *)outlineView
{
    return YES;
}

- (void)outlineView:(NSOutlineView *)outlineView didClickTableColumn:(NSTableColumn *)tableColumn
{
    // No-op
}

- (NSView *)outlineView:(NSOutlineView *)outlineView viewForTableColumn:(NSTableColumn *)tableColumn item:(id)item
{
    return nil;
}

- (NSTableRowView *)outlineView:(NSOutlineView *)outlineView rowViewForItem:(id)item
{
    return nil;
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
    if ([notification object] == _logTableView) {
        [self showDetailForSelectedLog:nil];
    }
}

// MARK: - Actions

- (IBAction)toggleLogList:(id)sender
{
    _showingLogList = !_showingLogList;

    if (_showingLogList) {
        [_splitView setPosition:_logListWidth ofDividerAtIndex:0];
    } else {
        _logListWidth = NSWidth([[[_splitView subviews] objectAtIndex:0] frame]);
        [_splitView setPosition:0 ofDividerAtIndex:0];
    }
}

- (IBAction)clearLogs:(id)sender
{
    NSAlert *alert = [NSAlert alertWithMessageText:NSLocalizedString(@"Clear All Logs", nil)
                                     defaultButton:NSLocalizedString(@"Clear", nil)
                                   alternateButton:NSLocalizedString(@"Cancel", nil)
                                       otherButton:nil
                         informativeTextWithFormat:NSLocalizedString(@"This will clear all log entries from memory. This action cannot be undone.", nil)];
    
    if ([alert runModal] == NSAlertDefaultReturn) {
        [self clearLogEntries];
    }
}

// Escape in the query name field means Cancel, as it does everywhere else
// in the panel; GNUstep binds it to complete: in a text field
- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView
    doCommandBySelector:(SEL)command
{
    if ([control tag] == kQueryNameFieldTag
        && (command == @selector(complete:) || command == @selector(cancelOperation:))) {
        [NSApp abortModal];
        return YES;
    }
    return NO;
}

// A label of the New System Log Query panel, right aligned before its field
- (void)addQueryLabel:(NSString *)title frame:(NSRect)frame to:(NSView *)view
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:frame];
    [label setStringValue:title];
    [label setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [label setAlignment:NSRightTextAlignment];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setEditable:NO];
    // Not selectable, so the panel's first responder is a field
    [label setSelectable:NO];
    [view addSubview:label];
    [label release];
}

- (NSTextField *)addQueryField:(NSRect)frame to:(NSView *)view
{
    NSTextField *field = [[NSTextField alloc] initWithFrame:frame];
    [field setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    // The field editor takes Escape for itself; the delegate turns it back
    // into Cancel
    [field setTag:kQueryNameFieldTag];
    [field setDelegate:self];
    [view addSubview:field];
    return [field autorelease];
}

- (IBAction)newQuery:(id)sender
{
    // Laid out per the house metrics: window margins, a column of right
    // aligned labels before the fields, 8px between the rows, a group gap
    // before the buttons, Create at the lower right
    CGFloat labelWidth = 120;
    CGFloat fieldWidth = 260;
    CGFloat labelHeight = 17;
    CGFloat rowStep = METRICS_TEXT_INPUT_FIELD_HEIGHT + METRICS_SPACE_8;
    CGFloat fieldX = METRICS_CONTENT_SIDE_MARGIN + labelWidth + METRICS_SPACE_8;
    CGFloat width = fieldX + fieldWidth + METRICS_CONTENT_SIDE_MARGIN;
    CGFloat height = METRICS_CONTENT_BOTTOM_MARGIN + METRICS_BUTTON_HEIGHT + METRICS_SPACE_16
        + 4 * rowStep - METRICS_SPACE_8 + METRICS_CONTENT_TOP_MARGIN;
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, width, height)
                                                styleMask:NSTitledWindowMask
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];
    [panel setTitle:NSLocalizedString(@"New System Log Query", nil)];
    NSView *cv = [panel contentView];

    CGFloat buttonY = METRICS_CONTENT_BOTTOM_MARGIN;
    CGFloat rowY = height - METRICS_CONTENT_TOP_MARGIN - METRICS_TEXT_INPUT_FIELD_HEIGHT;
    CGFloat labelDY = floor((METRICS_TEXT_INPUT_FIELD_HEIGHT - labelHeight) / 2);
    NSRect labelFrame = NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, rowY + labelDY, labelWidth, labelHeight);
    NSRect fieldFrame = NSMakeRect(fieldX, rowY, fieldWidth, METRICS_TEXT_INPUT_FIELD_HEIGHT);

    [self addQueryLabel:NSLocalizedString(@"Query name:", nil) frame:labelFrame to:cv];
    NSTextField *nameField = [self addQueryField:fieldFrame to:cv];
    labelFrame.origin.y -= rowStep;
    fieldFrame.origin.y -= rowStep;
    [self addQueryLabel:NSLocalizedString(@"Process contains:", nil) frame:labelFrame to:cv];
    NSTextField *processField = [self addQueryField:fieldFrame to:cv];
    labelFrame.origin.y -= rowStep;
    fieldFrame.origin.y -= rowStep;
    [self addQueryLabel:NSLocalizedString(@"Message contains:", nil) frame:labelFrame to:cv];
    NSTextField *messageField = [self addQueryField:fieldFrame to:cv];
    labelFrame.origin.y -= rowStep;
    fieldFrame.origin.y -= rowStep;
    [self addQueryLabel:NSLocalizedString(@"Show:", nil) frame:labelFrame to:cv];
    NSPopUpButton *levelPopup = [[[NSPopUpButton alloc] initWithFrame:
        NSMakeRect(fieldX, fieldFrame.origin.y, 200, METRICS_TEXT_INPUT_FIELD_HEIGHT) pullsDown:NO] autorelease];
    [levelPopup setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    // the tag is the mildest priority shown, -1 for all of them
    NSString *levelTitles[] = { NSLocalizedString(@"All Messages", nil), NSLocalizedString(@"Errors and Worse", nil), NSLocalizedString(@"Warnings and Worse", nil), NSLocalizedString(@"Notices and Worse", nil) };
    NSInteger levelTags[] = { -1, LogPriorityError, LogPriorityWarning, LogPriorityNotice };
    NSUInteger i;
    for (i = 0; i < 4; i++) {
        [levelPopup addItemWithTitle:levelTitles[i]];
        [[levelPopup lastItem] setTag:levelTags[i]];
    }
    [cv addSubview:levelPopup];
    [panel setInitialFirstResponder:nameField];
    [nameField setNextKeyView:processField];
    [processField setNextKeyView:messageField];
    [messageField setNextKeyView:levelPopup];
    [levelPopup setNextKeyView:nameField];

    CGFloat createX = width - METRICS_CONTENT_SIDE_MARGIN - METRICS_BUTTON_MIN_WIDTH;
    NSButton *createBtn = [[NSButton alloc] initWithFrame:
        NSMakeRect(createX, buttonY, METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT)];
    [createBtn setTitle:NSLocalizedString(@"Create", nil)];
    [createBtn setTarget:NSApp];
    [createBtn setAction:@selector(stopModal)];
    [createBtn setKeyEquivalent:@"\r"];
    [cv addSubview:createBtn];
    [createBtn release];

    NSButton *cancelBtn = [[NSButton alloc] initWithFrame:
        NSMakeRect(createX - METRICS_BUTTON_HORIZ_INTERSPACE - METRICS_BUTTON_MIN_WIDTH, buttonY,
                   METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT)];
    [cancelBtn setTitle:NSLocalizedString(@"Cancel", nil)];
    [cancelBtn setTarget:NSApp];
    [cancelBtn setAction:@selector(abortModal)];
    [cancelBtn setKeyEquivalent:@"\033"];
    [cv addSubview:cancelBtn];
    [cancelBtn release];

    [panel center];
    [panel makeKeyAndOrderFront:nil];

    NSInteger result = [NSApp runModalForWindow:panel];
    [panel orderOut:nil];

    if (result == NSRunStoppedResponse) {
        NSString *queryName = [[nameField stringValue] stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([queryName length] > 0) {
            LogQuery *query = [LogQuery queryNamed:queryName
                                   processContains:[processField stringValue]
                                   messageContains:[messageField stringValue]
                                      worstPriority:[[levelPopup selectedItem] tag]];
            [query setUserDefined:YES];
            [self addQuery:query];
            [self saveUserQueries];
            // the new query is shown at once
            [self setCurrentQuery:query];
        }
    }

    [panel release];
}

// The user's own queries, kept in the defaults so they come back
- (void)saveUserQueries
{
    NSMutableArray *list = [NSMutableArray array];
    for (LogQuery *q in _queries) {
        if ([q isUserDefined]) {
            [list addObject:[q propertyList]];
        }
    }
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:list forKey:kUserQueriesKey];
    // written at once: a query made or deleted is kept even if Console is
    // ended before the defaults would next be written
    [defaults synchronize];
}

- (void)loadUserQueries
{
    NSArray *list = [[NSUserDefaults standardUserDefaults] arrayForKey:kUserQueriesKey];
    for (id plist in list) {
        LogQuery *q = [[LogQuery alloc] initWithPropertyList:plist];
        if (q) {
            [q setUserDefined:YES];
            [self addQuery:q];
            [q release];
        }
    }
}

- (IBAction)deleteQuery:(id)sender
{
    LogQuery *q = _currentQuery;
    if (![q isUserDefined]) {
        return;
    }
    [[q retain] autorelease];
    [self removeQuery:q];
    [self saveUserQueries];
    if ([_queries count] > 0) {
        [self setCurrentQuery:[_queries objectAtIndex:0]];
    }
}

- (IBAction)search:(id)sender
{
    NSString *searchText = [_searchField stringValue];
    
    if ([searchText length] > 0) {
        LogQuery *searchQuery = [[LogQuery alloc] initWithName:NSLocalizedString(@"Search Results", nil)];
        [searchQuery setMessagePattern:searchText];
        [self setCurrentQuery:searchQuery];
        [searchQuery release];
    } else {
        // Reset to all messages
        if ([_queries count] > 0) {
            [self setCurrentQuery:[_queries objectAtIndex:0]];
        }
    }
}

- (IBAction)copy:(id)sender
{
    NSInteger row = [_logTableView selectedRow];
    if (row >= 0 && row < [_filteredLogEntries count]) {
        LogEntry *entry = [_filteredLogEntries objectAtIndex:row];
        NSString *text = [entry formattedString];
        
        NSPasteboard *pb = [NSPasteboard generalPasteboard];
        [pb declareTypes:@[NSStringPboardType] owner:nil];
        [pb setString:text forType:NSStringPboardType];
    }
}

- (IBAction)saveLogToFile:(id)sender
{
    NSSavePanel *panel = [NSSavePanel savePanel];
    [panel setAllowedFileTypes:@[@"log", @"txt"]];
    [panel setNameFieldStringValue:@"console.log"];
    
    if ([panel runModal] == NSFileHandlingPanelOKButton) {
        NSMutableString *content = [NSMutableString string];
        
        for (LogEntry *entry in _filteredLogEntries) {
            [content appendString:[entry formattedString]];
            [content appendString:@"\n"];
        }
        
        NSError *error = nil;
        [content writeToURL:[panel URL]
                 atomically:YES
                   encoding:NSUTF8StringEncoding
                      error:&error];
        
        if (error) {
            NSAlert *alert = [NSAlert alertWithError:error];
            [alert runModal];
        }
    }
}

- (void)showDetailForSelectedLog:(id)sender
{
    NSInteger row = [_logTableView selectedRow];
    BOOL selected = (row >= 0 && row < [_filteredLogEntries count]);
    [_detailHint setHidden:selected];
    if (!selected) {
        [[_detailTextView textStorage] setAttributedString:
         [[[NSAttributedString alloc] initWithString:@""] autorelease]];
    }
    if (selected) {
        LogEntry *entry = [_filteredLogEntries objectAtIndex:row];
        
        NSString *text = [entry hasDetailedReport] ? [entry detailedReport]
                                                   : [entry formattedString];
        // A string without attributes is drawn in a bold default face
        NSDictionary *attributes = [NSDictionary dictionaryWithObject:
            [NSFont systemFontOfSize:[NSFont systemFontSize]]
                                                               forKey:NSFontAttributeName];
        [[_detailTextView textStorage] setAttributedString:
         [[[NSAttributedString alloc] initWithString:text attributes:attributes] autorelease]];
    }
}

- (void)showAlertForLogEntry:(LogEntry *)entry
{
    // Show notification or badge
    NSDebugLLog(@"gwcomp", @"Alert: %@", [entry message]);
    [NSApp requestUserAttention:NSInformationalRequest];
}

// MARK: - Configuration

- (void)loadConfiguration
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    
    NSNumber *maxEntries = [defaults objectForKey:@"MaxLogEntries"];
    if (maxEntries) {
        _maxLogEntries = [maxEntries integerValue];
    }
    
    NSNumber *refreshInterval = [defaults objectForKey:@"RefreshInterval"];
    if (refreshInterval) {
        _refreshInterval = [refreshInterval doubleValue];
    }
}

- (void)saveConfiguration
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    
    [defaults setObject:[NSNumber numberWithInteger:_maxLogEntries]
                 forKey:@"MaxLogEntries"];
    [defaults setObject:[NSNumber numberWithDouble:_refreshInterval]
                 forKey:@"RefreshInterval"];
    
    [defaults synchronize];
}

// MARK: - NSWindow Delegate

- (BOOL)windowShouldClose:(id)sender
{
    [NSApp terminate:nil];
    return YES;
}

@end
