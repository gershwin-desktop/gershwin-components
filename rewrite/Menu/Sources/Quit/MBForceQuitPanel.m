/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBForceQuitPanel.h"
#import "MenuCloseKey.h"
#import "ProcessHogMonitor.h"
#import "ProcessSampler.h"
#import "AppearanceMetrics.h"

#include <errno.h>
#include <signal.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static const CGFloat PanelWidth = 400;
static const CGFloat PanelHeight = 320;
static const CGFloat MessageHeight = 34;
static const CGFloat HintHeight = 28;
/* The standard table pitch (20 + 2), with the spacing given to the cells
   so the icon fills the row and stays recognizable. */
static const CGFloat RowHeight = 22;
static const CGFloat IconSize = 22;
static const CGFloat IconColumnWidth = 26;
static const CGFloat DetailColumnWidth = 130;
/* ARCHITECTURE.md section 7: a hang shows only in a fresh sample. */
static const NSTimeInterval RefreshInterval = 1.0;

static NSString *L(NSString *key)
{
    return NSLocalizedString(key, nil);
}

static NSTimeInterval MonotonicNow(void)
{
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (NSTimeInterval)now.tv_sec + (NSTimeInterval)now.tv_nsec / 1e9;
}

/* The table is first responder and swallows Escape, so the panel closes
   before the event is dispatched; Command-W as any window of Menu (Q399). */
@interface MBForceQuitWindow : NSPanel
@end

@implementation MBForceQuitWindow
- (void)sendEvent:(NSEvent *)event
{
    if ([event type] == NSKeyDown) {
        NSString *characters = [event charactersIgnoringModifiers];
        if ([characters length] == 1 && [characters characterAtIndex:0] == 0x1B) {
            [self performClose:nil];
            return;
        }
    }
    [super sendEvent:event];
}

- (BOOL)performKeyEquivalent:(NSEvent *)event
{
    if (MenuEventClosesWindow(event)) {
        [self performClose:nil];
        return YES;
    }
    return [super performKeyEquivalent:event];
}
@end

@interface MBForceQuitPanel () <NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate>
@end

@implementation MBForceQuitPanel
{
    NSArray *_applications;
    NSArray *_hogs;
    NSMutableDictionary *_iconsByName;
    NSImage *_processIcon;
    NSTimer *_timer;
    ProcessHogMonitor *_monitor;
    BOOL _choosesFirstRow;
}

+ (instancetype)sharedPanel
{
    static MBForceQuitPanel *shared = nil;
    if (shared == nil) {
        shared = [[MBForceQuitPanel alloc] init];
    }
    return shared;
}

static NSTextField *Label(NSRect frame, NSString *text, NSFont *font)
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:frame];
    [label setStringValue:text];
    [label setFont:font];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [[label cell] setWraps:YES];
    return label;
}

- (instancetype)init
{
    self = [super init];
    if (self == nil) {
        return nil;
    }
    _applications = @[];
    _hogs = @[];
    _rows = @[];
    _iconsByName = [NSMutableDictionary dictionary];
    _panel = [[MBForceQuitWindow alloc]
        initWithContentRect:NSMakeRect(0, 0, PanelWidth, PanelHeight)
                  styleMask:NSTitledWindowMask | NSClosableWindowMask | NSResizableWindowMask
                    backing:NSBackingStoreBuffered
                      defer:YES];
    /* Opened rarely: no X window and pixmap kept while closed; and it must
       not end up behind the hung program's windows (Q289). */
    [_panel setOneShot:YES];
    [_panel setTitle:L(@"Force Quit Applications")];
    [_panel setReleasedWhenClosed:NO];
    [_panel setHidesOnDeactivate:NO];
    [_panel setLevel:NSFloatingWindowLevel];
    [_panel setContentMinSize:NSMakeSize(PanelWidth, 200)];
    [_panel setDelegate:self];
    [self buildContent];
    [_panel center];
    return self;
}

- (void)buildContent
{
    NSView *content = [_panel contentView];
    CGFloat w = NSWidth([content frame]);
    CGFloat h = NSHeight([content frame]);
    CGFloat side = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat innerW = w - 2 * side;

    CGFloat messageY = h - METRICS_CONTENT_TOP_MARGIN - MessageHeight;
    NSTextField *message = Label(NSMakeRect(side, messageY, innerW, MessageHeight),
        L(@"If an application does not respond for a while, select its name and click Force Quit."),
        METRICS_FONT_SYSTEM_REGULAR_13);
    [message setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    [content addSubview:message];

    /* The button grows leftwards to its translated title (Q299) and sits
       in the middle of the two-line hint. */
    CGFloat hintY = METRICS_CONTENT_BOTTOM_MARGIN;
    CGFloat buttonY = hintY + floor((HintHeight - METRICS_BUTTON_HEIGHT) / 2);
    _forceQuitButton = [[NSButton alloc] initWithFrame:NSMakeRect(0, buttonY, METRICS_BUTTON_MIN_WIDTH,
                                                                  METRICS_BUTTON_HEIGHT)];
    [_forceQuitButton setTitle:L(@"Force Quit")];
    [_forceQuitButton setBezelStyle:NSRoundedBezelStyle];
    [_forceQuitButton sizeToFit];
    CGFloat buttonW = MAX(METRICS_BUTTON_MIN_WIDTH, ceil(NSWidth([_forceQuitButton frame])) + 20);
    [_forceQuitButton setFrame:NSMakeRect(w - side - buttonW, buttonY, buttonW, METRICS_BUTTON_HEIGHT)];
    [_forceQuitButton setKeyEquivalent:@"\r"];
    [_forceQuitButton setTarget:self];
    [_forceQuitButton setAction:@selector(forceQuit:)];
    [_forceQuitButton setEnabled:NO];
    [_forceQuitButton setAutoresizingMask:NSViewMinXMargin | NSViewMaxYMargin];
    [content addSubview:_forceQuitButton];

    NSTextField *hint = Label(NSMakeRect(side, hintY, innerW - buttonW - METRICS_BUTTON_HORIZ_INTERSPACE,
                                         HintHeight),
        L(@"You can open this window by pressing Command-Shift-Escape."),
        METRICS_FONT_SYSTEM_REGULAR_11);
    [hint setAutoresizingMask:NSViewWidthSizable | NSViewMaxYMargin];
    [content addSubview:hint];

    CGFloat scrollY = hintY + HintHeight + METRICS_SPACE_12;
    NSScrollView *scroll = [[NSScrollView alloc]
        initWithFrame:NSMakeRect(side, scrollY, innerW, messageY - METRICS_SPACE_8 - scrollY)];
    [scroll setHasVerticalScroller:YES];
    [scroll setBorderType:NSBezelBorder];
    [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

    NSSize size = [scroll contentSize];
    _tableView = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)];
    [_tableView setHeaderView:nil];
    [_tableView setCornerView:nil];
    [_tableView setRowHeight:RowHeight];
    [_tableView setIntercellSpacing:NSMakeSize([_tableView intercellSpacing].width, 0)];
    [_tableView setAllowsMultipleSelection:NO];
    [_tableView setAllowsEmptySelection:YES];
    [_tableView setColumnAutoresizingStyle:NSTableViewLastColumnOnlyAutoresizingStyle];

    NSTableColumn *icon = [[NSTableColumn alloc] initWithIdentifier:@"icon"];
    NSImageCell *iconCell = [[NSImageCell alloc] init];
    [iconCell setImageAlignment:NSImageAlignCenter];
    [icon setDataCell:iconCell];
    [icon setWidth:IconColumnWidth];
    [icon setMinWidth:IconColumnWidth];
    [icon setMaxWidth:IconColumnWidth];
    [icon setEditable:NO];
    [_tableView addTableColumn:icon];

    /* The text columns keep their own cells: those truncate, and only a
       cell that does not wrap gets centered in the row by the table. */
    NSTableColumn *name = [[NSTableColumn alloc] initWithIdentifier:@"name"];
    [name setEditable:NO];
    [name setWidth:size.width - IconColumnWidth - DetailColumnWidth];
    [name setResizingMask:NSTableColumnAutoresizingMask];
    [_tableView addTableColumn:name];

    NSTableColumn *detail = [[NSTableColumn alloc] initWithIdentifier:@"detail"];
    NSTextFieldCell *detailCell = (NSTextFieldCell *)[detail dataCell];
    [detailCell setAlignment:NSRightTextAlignment];
    [detailCell setTextColor:[NSColor darkGrayColor]];
    [detail setEditable:NO];
    [detail setWidth:DetailColumnWidth];
    [detail setMinWidth:DetailColumnWidth];
    [detail setMaxWidth:DetailColumnWidth];
    [_tableView addTableColumn:detail];

    [_tableView setDataSource:self];
    [_tableView setDelegate:self];
    [_tableView setTarget:self];
    [_tableView setDoubleAction:@selector(forceQuit:)];
    [scroll setDocumentView:_tableView];
    [content addSubview:scroll];
}

#pragma mark - Showing

- (void)showPanel:(id)sender
{
    if (_timer == nil) {
        _monitor = [[ProcessHogMonitor alloc] initWithTotalMemoryKB:[ProcessSampler totalMemoryKB]
                                                     ticksPerSecond:sysconf(_SC_CLK_TCK)
                                                        currentUser:[ProcessSampler userNameForUid:geteuid()]];
        /* The first reading can judge memory only (Q293); CPU follows at
           the first tick. */
        [self sampleHogs];
        /* Default mode only: the list holds still under the caution
           alert. */
        _timer = [NSTimer scheduledTimerWithTimeInterval:RefreshInterval target:self
                                                selector:@selector(timerFired:) userInfo:nil
                                                 repeats:YES];
    }
    /* The programs may arrive later, from the X thread: the first row is
       chosen when they do. */
    _choosesFirstRow = YES;
    [self askForApplications];
    /* Menu is never the active program by itself. */
    [NSApp activateIgnoringOtherApps:YES];
    [_panel makeKeyAndOrderFront:nil];
    [_panel makeFirstResponder:_tableView];
}

- (void)windowWillClose:(NSNotification *)notification
{
    [_timer invalidate];
    _timer = nil;
    _monitor = nil;
    _hogs = @[];
}

- (void)timerFired:(NSTimer *)timer
{
    [self refresh];
}

- (void)refresh
{
    [self sampleHogs];
    [self askForApplications];
}

- (void)askForApplications
{
    if (self.applicationsSource == nil) {
        [self reloadRows];
        return;
    }
    self.applicationsSource(^(NSArray *applications) {
        self->_applications = [applications copy] ?: @[];
        [self reloadRows];
    });
}

- (void)sampleHogs
{
    if (self.hogsSource != nil) {
        _hogs = [self.hogsSource() copy] ?: @[];
    } else if (_monitor != nil) {
        _hogs = [_monitor hogsAfterSample:[ProcessSampler scanProcessesTruncated:NULL]
                                   atTime:MonotonicNow()] ?: @[];
    }
}

#pragma mark - The rows

- (void)reloadRows
{
    NSNumber *selectedPid = [self selectedPid];
    NSArray *rows = [ProcessHogMonitor rowsForApplications:_applications hogs:_hogs];
    if ([rows isEqualToArray:_rows]) {
        [self chooseFirstRowIfAsked];
        return;
    }
    _rows = rows;
    [_tableView reloadData];
    /* Rows shift as programs start and quit; the choice follows its pid
       (Q290). */
    [_tableView deselectAll:nil];
    for (NSUInteger i = 0; selectedPid != nil && i < [_rows count]; i++) {
        if ([_rows[i][@"pid"] isEqual:selectedPid]) {
            [_tableView selectRowIndexes:[NSIndexSet indexSetWithIndex:i] byExtendingSelection:NO];
            break;
        }
    }
    [self chooseFirstRowIfAsked];
}

- (void)chooseFirstRowIfAsked
{
    if (_choosesFirstRow && [_rows count] > 0) {
        _choosesFirstRow = NO;
        if ([_tableView selectedRow] < 0) {
            [_tableView selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
        }
    }
    [self updateButton];
}

- (NSNumber *)selectedPid
{
    NSInteger row = [_tableView selectedRow];
    if (row < 0 || (NSUInteger)row >= [_rows count]) {
        return nil;
    }
    return _rows[row][@"pid"];
}

- (void)updateButton
{
    [_forceQuitButton setEnabled:[_tableView selectedRow] >= 0];
}

/* Looked up by name in the application folders and kept, misses too
   (Q295); -launchedApplications would ask the Workspace, which may be the
   program that hangs. */
- (NSImage *)iconForRow:(NSDictionary *)row
{
    if (![row[@"application"] boolValue]) {
        /* A process without a window is no application bundle, even when
           one of the same name is installed. */
        if (_processIcon == nil) {
            _processIcon = [[[NSWorkspace sharedWorkspace] iconForFile:@"/bin/sh"] copy];
            [_processIcon setSize:NSMakeSize(IconSize, IconSize)];
        }
        return _processIcon;
    }
    NSString *name = row[@"name"];
    id icon = _iconsByName[name];
    if (icon == nil) {
        NSString *path = [[NSWorkspace sharedWorkspace] fullPathForApplication:name];
        /* The application list is a cache and may name a bundle since
           moved or removed, whose icon would be the generic one. */
        if (path != nil && [[NSFileManager defaultManager] fileExistsAtPath:path]) {
            icon = [[[NSWorkspace sharedWorkspace] iconForFile:path] copy];
            [icon setSize:NSMakeSize(IconSize, IconSize)];
        }
        _iconsByName[name] = icon ?: [NSNull null];
    }
    return icon == [NSNull null] ? nil : icon;
}

#pragma mark - Force Quit

- (BOOL)confirm:(NSString *)name
{
    if (self.confirmForceQuit != nil) {
        return self.confirmForceQuit(name);
    }
    /* NSAlert, not NSRunAlertPanel, so the theme shows the caution icon
       as for the other system warnings (Q298). */
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setAlertStyle:NSWarningAlertStyle];
    [alert setMessageText:[NSString stringWithFormat:L(@"Do you want to force \"%@\" to quit?"), name]];
    [alert setInformativeText:L(@"You will lose any unsaved changes.")];
    [alert addButtonWithTitle:L(@"Force Quit")];
    [alert addButtonWithTitle:L(@"Cancel")];
    return [alert runModal] == NSAlertFirstButtonReturn;
}

- (void)forceQuit:(id)sender
{
    NSInteger row = [_tableView selectedRow];
    if (row < 0 || (NSUInteger)row >= [_rows count]) {
        return;
    }
    NSString *name = _rows[row][@"name"];
    pid_t pid = (pid_t)[_rows[row][@"pid"] intValue];
    if (![self confirm:name]) {
        return;
    }
    /* SIGKILL cannot be caught or ignored: the program does not answer a
       normal quit. */
    NSLog(@"MenuNext: force quitting %@ (pid %d)", name, (int)pid);
    int error = 0;
    if (self.killProcess != nil) {
        error = self.killProcess(pid);
    } else if (kill(pid, SIGKILL) != 0) {
        error = errno;
    }
    /* A process that ended meanwhile is no failure (Q297). */
    if (error != 0 && error != ESRCH) {
        NSAlert *failure = [[NSAlert alloc] init];
        [failure setAlertStyle:NSWarningAlertStyle];
        [failure setMessageText:L(@"Force Quit")];
        [failure setInformativeText:[NSString stringWithFormat:L(@"\"%@\" could not be forced to quit: %s"),
                                                               name, strerror(error)]];
        [failure addButtonWithTitle:L(@"OK")];
        [failure runModal];
    }
    /* The next sample would drop it anyway; not left in the list until
       then (Q296). */
    _hogs = [_hogs filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"pid != %d", (int)pid]];
    [self reloadRows];
}

#pragma mark - NSTableViewDataSource, NSTableViewDelegate

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    return (NSInteger)[_rows count];
}

- (id)tableView:(NSTableView *)tableView objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    if (row < 0 || (NSUInteger)row >= [_rows count]) {
        return nil;
    }
    NSDictionary *entry = _rows[row];
    if ([[column identifier] isEqual:@"icon"]) {
        return [self iconForRow:entry];
    }
    if ([[column identifier] isEqual:@"detail"]) {
        return entry[@"detail"];
    }
    return entry[@"name"];
}

- (BOOL)tableView:(NSTableView *)tableView shouldEditTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    return NO;
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
    [self updateButton];
}

@end
