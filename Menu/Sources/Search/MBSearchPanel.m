/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBSearchPanel.h"
#import "MBSearchIndex.h"
#import "MBMenuNode.h"
#import "MBXFocus.h"
#import "MBXFocusReturn.h"
#import "ActionSearchFocus.h"
#import "MenuApplicationActivation.h"
#import "MenuDesktopEntryNames.h"
#import <GNUstepGUI/GSTheme.h>
/* GSDisplayServer.h declares a few methods without a return type. */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wmissing-method-return-type"
#import <GNUstepGUI/GSDisplayServer.h>
#pragma clang diagnostic pop
#include <X11/Xatom.h>
#include <limits.h>
#include <unistd.h>
#if defined(__FreeBSD__) || defined(__NetBSD__)
#include <sys/param.h>
#include <sys/types.h>
#include <sys/sysctl.h>
#endif

/* The box's width before results widen it, and the space between the
   field and the box's sides. */
static const CGFloat MBSearchBoxWidth = 200;
static const CGFloat MBSearchFieldInset = 4;
/* The file search waits for typing to pause (Q327; ARCHITECTURE.md
   section 7). */
static const NSTimeInterval MBSearchFileDelay = 0.15;
static NSString *const MBSearchMdfind = @"/System/Library/Tools/mdfind";

/* A borderless window, never an NSPanel: the theme types panels as dialogs,
   which the window manager stacks over the results (Q310).  It takes the
   keyboard without becoming main (Q311), and it reads the keys the field
   editor would swallow or that Menu has no menu for (Q312, Q313, Q335). */
@interface MBSearchBox : NSWindow
@property (nonatomic, weak) MBSearchPanel *search;
@end

/* The box's backdrop behind the rounded field, in the color of the
   theme's menus, so box and results read as one piece (Q321). */
@interface MBSearchBackdrop : NSView
@end

@interface MBSearchPanel () <NSTextFieldDelegate>
@property (nonatomic, readwrite) NSWindow *box;
@property (nonatomic, readwrite) NSMenu *results;
@property (nonatomic, strong) NSTextField *field;
@property (nonatomic) ActionSearchPhase phase;
@property (nonatomic) NSUInteger showings;
@property (nonatomic, copy) NSArray *entries;
@property (nonatomic, strong) MBSearchPrograms *programs;
@property (nonatomic, copy) NSArray *found;
@property (nonatomic, copy) NSArray *rows;
@property (nonatomic, strong) NSTask *fileSearch;
/* The box's width without results, in the window's own units. */
@property (nonatomic) CGFloat narrowWidth;
@end

@implementation MBSearchBox

- (BOOL)canBecomeKeyWindow
{
    return YES;
}

- (BOOL)canBecomeMainWindow
{
    return NO;
}

- (void)sendEvent:(NSEvent *)event
{
    MBSearchPanel *search = self.search;
    NSString *keys = [event type] == NSKeyDown ? [event charactersIgnoringModifiers] : nil;
    if ([keys length] != 1 || search == nil) {
        [super sendEvent:event];
        return;
    }
    unichar key = [keys characterAtIndex:0];
    NSText *editor = [self fieldEditor:NO forObject:nil];
    if (([event modifierFlags] & NSCommandKeyMask) != 0 && editor != nil
        && (key == 'a' || key == 'c' || key == 'v' || key == 'x')) {
        SEL command = key == 'a' ? @selector(selectAll:) : key == 'c' ? @selector(copy:)
                    : key == 'v' ? @selector(paste:) : @selector(cut:);
        [NSApp sendAction:command to:editor from:self];
    } else if (key == 0x1B) {
        [search close];
    } else if (key == NSUpArrowFunctionKey || key == NSDownArrowFunctionKey) {
        [search moveHighlight:key == NSUpArrowFunctionKey ? -1 : 1];
    } else if (key == '\r' || key == '\n' || key == 0x03) {
        [search chooseHighlighted];
    } else {
        [super sendEvent:event];
    }
}

@end

@implementation MBSearchBackdrop

- (void)drawRect:(NSRect)dirtyRect
{
    [[[GSTheme theme] menuBackgroundColor] set];
    NSRectFill(dirtyRect);
}

- (BOOL)isOpaque
{
    return YES;
}

@end

@implementation MBSearchPanel

- (instancetype)init
{
    if ((self = [super init])) {
        _phase = ActionSearchPhaseHidden;
    }
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (BOOL)isOpen
{
    return self.phase != ActionSearchPhaseHidden;
}

- (void)setMenus:(NSArray *)menus
{
    _menus = [menus copy];
    if (self.isOpen) {
        self.entries = MBSearchMenuEntries(_menus);
        [self searchFor:[self query]];
    }
}

- (void)toggleBelowBar:(NSRect)barFrame
{
    if (self.isOpen) {
        [self close];
    } else {
        [self openBelowBar:barFrame];
    }
}

/* The dock type is read when the window is first mapped (Q310). */
static void MBSearchMakeDock(NSWindow *window)
{
    GSDisplayServer *server = GSServerForWindow(window);
    Display *display = (Display *)[server serverDevice];
    Window xid = (Window)(uintptr_t)[server windowDevice:(int)[window windowNumber]];
    if (display == NULL || xid == None) {
        return;
    }
    Atom dock = XInternAtom(display, "_NET_WM_WINDOW_TYPE_DOCK", False);
    XChangeProperty(display, xid, XInternAtom(display, "_NET_WM_WINDOW_TYPE", False), XA_ATOM,
                    32, PropModeReplace, (unsigned char *)&dock, 1);
    XFlush(display);
}

- (void)openBelowBar:(NSRect)barFrame
{
    if (self.isOpen) {
        return;
    }
    /* A new box for every opening, measured at the scale there is now
       (Q320). */
    CGFloat height = [[GSTheme theme] menuItemHeight];
    NSRect frame = NSMakeRect(NSMinX(barFrame) + 8, NSMinY(barFrame) - height,
                              MBSearchBoxWidth, height);
    MBSearchBox *box = [[MBSearchBox alloc] initWithContentRect:frame
                                                      styleMask:NSBorderlessWindowMask
                                                        backing:NSBackingStoreBuffered
                                                          defer:NO];
    box.search = self;
    [box setLevel:NSStatusWindowLevel];
    [box setHasShadow:NO];
    [box setOpaque:NO];
    [box setBackgroundColor:[NSColor clearColor]];
    [box setReleasedWhenClosed:NO];
    /* Closed only by the search: a deactivation must not hide it and bring
       it back when the bar is clicked. */
    [box setHidesOnDeactivate:NO];
    NSRect content = NSMakeRect(0, 0, MBSearchBoxWidth, height);
    MBSearchBackdrop *backdrop = [[MBSearchBackdrop alloc] initWithFrame:content];
    [backdrop setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [[box contentView] addSubview:backdrop];
    NSRect inset = NSInsetRect(content, MBSearchFieldInset, 0);
    if ([NSSearchFieldCell instancesRespondToSelector:@selector(EAUsearchButtonRectForBounds:)]) {
        self.field = [[NSSearchField alloc] initWithFrame:inset];
    } else {
        self.field = [[NSTextField alloc] initWithFrame:inset];
        [self.field setBezeled:YES];
        [self.field setBezelStyle:NSTextFieldRoundedBezel];
    }
    NSFont *font = [NSFont menuFontOfSize:0];
    [self.field setFont:font];
    [self.field setAutoresizingMask:NSViewWidthSizable];
    [self.field setDelegate:self];
    NSDictionary *gray = @{NSForegroundColorAttributeName: [NSColor grayColor],
                           NSFontAttributeName: font};
    [[self.field cell] setPlaceholderAttributedString:
        [[NSAttributedString alloc] initWithString:NSLocalizedString(@"Search menus...", @"Placeholder of the search field for menus")
                                        attributes:gray]];
    [[box contentView] addSubview:self.field];
    MBSearchMakeDock(box);
    self.box = box;
    self.narrowWidth = NSWidth([box frame]);

    self.results = [[NSMenu alloc] initWithTitle:@""];
    [self.results setAutoenablesItems:NO];
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self selector:@selector(focusLost:)
                   name:NSWindowDidResignKeyNotification object:box];
    [center addObserver:self selector:@selector(focusLost:)
                   name:NSApplicationDidResignActiveNotification object:nil];
    [center addObserver:self selector:@selector(resultsEndedTracking:)
                   name:NSMenuDidEndTrackingNotification object:self.results];

    NSDictionary *environment = [[NSProcessInfo processInfo] environment];
    self.programs = MBSearchProgramsScan(NSStandardApplicationPaths(),
                                         MenuDesktopEntryDirectories(environment, NSHomeDirectory()),
                                         environment[@"PATH"]);
    self.entries = MBSearchMenuEntries(self.menus);
    self.found = @[];
    self.rows = @[];
    self.phase = ActionSearchPhaseSettling;
    NSUInteger showing = ++self.showings;
    if (self.keyboardTaken != nil) {
        self.keyboardTaken(YES);
    }
    [self captureFrontWindow];
    [NSApp activateIgnoringOtherApps:YES];
    [box makeKeyAndOrderFront:nil];
    [box makeFirstResponder:self.field];
    /* The window manager and the toolkit still move the focus around for
       the new box; a loss then does not close it (Q307). */
    [self performSelector:@selector(settled:) withObject:@(showing)
               afterDelay:ActionSearchSettleTime];
}

- (void)settled:(NSNumber *)showing
{
    if (self.phase == ActionSearchPhaseSettling && [showing unsignedIntegerValue] == self.showings) {
        self.phase = ActionSearchPhaseOpen;
    }
}

#pragma mark - The keyboard of the program in front

/* The X thread's connection is the only one Menu asks windows of; the
   window is kept there for the return, the commands run in order. */
static unsigned long MBSearchFrontWindow;

- (void)captureFrontWindow
{
    if (self.xCommand == nil) {
        return;
    }
    self.xCommand(^(Display *display) {
        Window active = MBXActiveWindow(display);
        NSDictionary *record = MBXWindowRecord(display, active);
        MBSearchFrontWindow = [record[@"pid"] intValue] == getpid() ? 0 : active;
    });
}

- (void)returnKeyboard
{
    if (self.xCommand == nil) {
        return;
    }
    self.xCommand(^(Display *display) {
        MBXReturnKeyboard(display, MBSearchFrontWindow, getpid());
        MBSearchFrontWindow = 0;
    });
}

#pragma mark - Closing

- (void)close
{
    [self closeReturningKeyboard:YES];
}

- (void)closeReturningKeyboard:(BOOL)returnKeyboard
{
    if (!self.isOpen) {
        return;
    }
    self.phase = ActionSearchPhaseHidden;
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [self stopFileSearch];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self hideResults];
    self.results = nil;
    [self.field setDelegate:nil];
    [self.box orderOut:nil];
    [self.box close];
    self.box = nil;
    self.field = nil;
    if (self.keyboardTaken != nil) {
        self.keyboardTaken(NO);
    }
    if (returnKeyboard) {
        [self returnKeyboard];
    }
}

/* While the results are up they take the key window for a pick; a loss
   then does not count (Q317). */
- (void)focusLost:(NSNotification *)notification
{
    ActionSearchFocusLoss loss = [[notification name] isEqualToString:NSWindowDidResignKeyNotification]
        ? ActionSearchFocusLossPanelResignedKey : ActionSearchFocusLossMenuResignedActive;
    if (ActionSearchClosesOnFocusLoss(self.phase, loss, [self resultsShown])) {
        [self close];
    }
}

- (void)activeWindowChanged:(unsigned long)window pid:(pid_t)pid
{
    if (window == 0 || pid == getpid() || [NSApp windowWithWindowNumber:(NSInteger)window] != nil) {
        return;
    }
    if (ActionSearchClosesOnFocusLoss(self.phase, ActionSearchFocusLossOtherWindowActive,
                                      [self resultsShown])) {
        [self close];
    }
}

/* A click outside the results while they track ends the search. */
- (void)resultsEndedTracking:(NSNotification *)notification
{
    if (self.isOpen && ![self.box isKeyWindow]) {
        [self close];
    }
}

#pragma mark - Searching

- (NSString *)query
{
    /* The field editor holds what was typed; the field's own value lags
       behind it by a key while editing. */
    NSText *editor = [self.box fieldEditor:NO forObject:self.field];
    NSString *text = [self.box firstResponder] == editor && editor != nil ? [editor string]
                                                                          : [self.field stringValue];
    return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] ?: @"";
}

- (void)controlTextDidChange:(NSNotification *)notification
{
    [self searchFor:[self query]];
}

static NSArray *MBSearchContents(NSString *folder)
{
    return [[[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder error:NULL]
               sortedArrayUsingSelector:@selector(compare:)];
}

static BOOL MBSearchIsFolder(NSString *path)
{
    BOOL isDir = NO;
    return [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isDir] && isDir;
}

- (void)searchFor:(NSString *)query
{
    if (!self.isOpen) {
        return;
    }
    if (![[self query] isEqualToString:query]) {
        [self.field setStringValue:query];
    }
    [self stopFileSearch];
    self.found = MBSearchResults(self.entries, query, self.programs,
                                 ^NSArray *(NSString *folder) { return MBSearchContents(folder); },
                                 ^BOOL(NSString *path) { return MBSearchIsFolder(path); });
    [self showResultsHighlighting:-1];
    if (MBSearchWantsFiles(self.found, query)
        && [[NSFileManager defaultManager] isExecutableFileAtPath:MBSearchMdfind]) {
        [self performSelector:@selector(startFileSearch:) withObject:query
                   afterDelay:MBSearchFileDelay];
    }
}

/* The metadata index's search, names and contents, read without a thread
   (Q328). */
- (void)startFileSearch:(NSString *)query
{
    if (!self.isOpen || ![[self query] isEqualToString:query]) {
        return;
    }
    NSString *quoted = [[query stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"]
                           stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""];
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:MBSearchMdfind];
    [task setArguments:@[ [NSString stringWithFormat:
        @"(GSMDItemTextContent == \"*%@*\"c) || (GSMDItemFSName == \"*%@*\"c)", quoted, quoted] ]];
    NSPipe *pipe = [NSPipe pipe];
    [task setStandardOutput:pipe];
    [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    NSFileHandle *output = [pipe fileHandleForReading];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(filesFound:)
                                                 name:NSFileHandleReadToEndOfFileCompletionNotification
                                               object:output];
    @try {
        [task launch];
    } @catch (NSException *exception) {
        [[NSNotificationCenter defaultCenter] removeObserver:self
            name:NSFileHandleReadToEndOfFileCompletionNotification object:output];
        return;
    }
    self.fileSearch = task;
    [output readToEndOfFileInBackgroundAndNotifyForModes:
        @[ NSDefaultRunLoopMode, NSEventTrackingRunLoopMode ]];
}

- (void)stopFileSearch
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(startFileSearch:)
                                               object:nil];
    if (self.fileSearch != nil) {
        [[NSNotificationCenter defaultCenter] removeObserver:self
            name:NSFileHandleReadToEndOfFileCompletionNotification object:nil];
        if ([self.fileSearch isRunning]) {
            [self.fileSearch terminate];
        }
        self.fileSearch = nil;
    }
}

- (void)filesFound:(NSNotification *)notification
{
    [[NSNotificationCenter defaultCenter] removeObserver:self
        name:NSFileHandleReadToEndOfFileCompletionNotification object:[notification object]];
    self.fileSearch = nil;
    NSData *data = [notification userInfo][NSFileHandleNotificationDataItem];
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSMutableArray *paths = [NSMutableArray array];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        if ([line length] > 0 && [paths count] < MBSearchMaxResults) {
            [paths addObject:line];
        }
    }
    if (self.isOpen && [paths count] > 0) {
        self.found = MBSearchResultsWithFiles(self.found, paths);
        [self showResultsHighlighting:[self highlightedRow]];
    }
}

#pragma mark - The results list

- (BOOL)resultsShown
{
    return [[self.results window] isVisible];
}

- (void)hideResults
{
    if ([self resultsShown]) {
        [[self.results window] orderOut:nil];
    }
    NSRect frame = [self.box frame];
    if (self.box != nil && NSWidth(frame) != self.narrowWidth) {
        frame.size.width = self.narrowWidth;
        [self.box setFrame:frame display:YES];
    }
}

- (void)showResultsHighlighting:(NSInteger)highlight
{
    NSRect box = [self.box frame];
    /* A taller list would be moved up over the box by the theme (Q324). */
    NSUInteger fit = (NSUInteger)floor(NSMinY(box) / NSHeight(box));
    self.rows = MBSearchRows(self.found, fit);
    [self.results removeAllItems];
    if ([self.rows count] == 0 || !self.isOpen) {
        [self hideResults];
        return;
    }
    for (MBSearchResult *row in self.rows) {
        if ([row isKindOfClass:[NSNull class]]) {
            [self.results addItem:[NSMenuItem separatorItem]];
            continue;
        }
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:row.title
                                                      action:@selector(resultChosen:)
                                               keyEquivalent:row.node.keyEquivalent ?: @""];
        [item setKeyEquivalentModifierMask:row.node.modifiers];
        [item setTarget:self];
        [item setRepresentedObject:row];
        [item setEnabled:row.enabled];
        [self.results addItem:item];
    }
    /* Anchored at the box's own origin: the toolkit hangs the list under
       that point (Q330). */
    [self.results popUpMenuPositioningItem:nil atLocation:NSZeroPoint
                                    inView:[self.box contentView]];
    NSWindow *list = [self.results window];
    NSMenuView *view = (NSMenuView *)[self.results menuRepresentation];
    if (list != nil && view != nil) {
        /* Box and list are one piece: the box as wide as the list, the
           list trimmed to its rows (separators are lower than a row) and
           hung right under the box, in window coordinates, which differ
           from the view's points at a fractional scale.  A list no wider
           than its items needs is the box's width, its own border and one
           point more, which must not widen the box at every key. */
        NSRect inWindow = [view convertRect:[view bounds] toView:nil];
        CGFloat border = NSWidth([list frame]) - NSWidth(inWindow);
        CGFloat point = NSWidth([view bounds]) > 0 ? NSWidth(inWindow) / NSWidth([view bounds]) : 1;
        if (NSWidth([list frame]) - NSWidth(box) > border + point + 0.5) {
            box.size.width = NSWidth([list frame]);
            [self.box setFrame:box display:YES];
        }
        NSRect wanted = [list frame];
        wanted.size.height = NSHeight(inWindow);
        wanted.origin = NSMakePoint(NSMinX(box), NSMinY(box) - NSHeight(wanted));
        wanted.size.width = NSWidth(box);
        [list setFrame:wanted display:YES];
    }
    /* Placing the list resets its highlight, so it comes after. */
    NSInteger row = highlight >= 0 && highlight < (NSInteger)[self.rows count]
                    && [self.rows[(NSUInteger)highlight] isKindOfClass:[MBSearchResult class]]
        ? highlight : MBSearchStep(self.rows, -1, 1);
    [view setHighlightedItemIndex:row];
}

- (NSInteger)highlightedRow
{
    if (![self resultsShown]) {
        return -1;
    }
    return [(NSMenuView *)[self.results menuRepresentation] highlightedItemIndex];
}

- (void)moveHighlight:(NSInteger)step
{
    NSInteger row = MBSearchStep(self.rows, [self highlightedRow], step);
    if (row >= 0) {
        [(NSMenuView *)[self.results menuRepresentation] setHighlightedItemIndex:row];
    }
}

- (void)chooseHighlighted
{
    NSInteger row = [self highlightedRow];
    if (row < 0 || ![self.rows[(NSUInteger)row] isKindOfClass:[MBSearchResult class]]
        || ![(MBSearchResult *)self.rows[(NSUInteger)row] enabled]) {
        row = MBSearchStep(self.rows, -1, 1);
    }
    if (row >= 0) {
        [self choose:self.rows[(NSUInteger)row]];
    }
}

- (void)resultChosen:(NSMenuItem *)sender
{
    [self choose:[sender representedObject]];
}

- (void)choose:(MBSearchResult *)result
{
    [self closeReturningKeyboard:!result.bringsProgramForward];
    if (self.choose != nil) {
        self.choose(result.node);
    }
}

@end

BOOL MBSearchLaunch(NSArray *argv)
{
    if ([argv count] == 0) {
        return NO;
    }
    /* The shell finds the program in PATH as a desktop would. */
    NSArray *arguments = [@[ @"-c", @"exec \"$0\" \"$@\"" ] arrayByAddingObjectsFromArray:argv];
    @try {
        return [NSTask launchedTaskWithLaunchPath:@"/bin/sh" arguments:arguments] != nil;
    } @catch (NSException *exception) {
        NSLog(@"Menu: %@ did not start: %@", argv[0], [exception reason]);
        return NO;
    }
}

static NSString *MBSearchExecutableOfProcess(pid_t pid)
{
    char path[PATH_MAX];
#if defined(__FreeBSD__) || defined(__NetBSD__)
#if defined(__NetBSD__)
    int mib[4] = { CTL_KERN, KERN_PROC_ARGS, (int)pid, KERN_PROC_PATHNAME };
#else
    int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_PATHNAME, (int)pid };
#endif
    size_t length = sizeof(path);
    if (sysctl(mib, 4, path, &length, NULL, 0) != 0) {
        return nil;
    }
#else
    /* Linux names it exe, the BSDs' procfs file. */
    ssize_t length = -1;
    for (NSString *name in @[ @"exe", @"file" ]) {
        NSString *link = [NSString stringWithFormat:@"/proc/%d/%@", (int)pid, name];
        if (length < 0) {
            length = readlink([link fileSystemRepresentation], path, sizeof(path) - 1);
        }
    }
    if (length < 0) {
        return nil;
    }
    path[length] = '\0';
#endif
    char resolved[PATH_MAX];
    return [NSString stringWithUTF8String:realpath(path, resolved) != NULL ? resolved : path];
}

pid_t MBSearchActivateWindowless(Display *display, NSString *executable, NSArray *pids)
{
    NSMutableSet *owning = [NSMutableSet set];
    for (NSNumber *window in MBXClientList(display)) {
        NSNumber *pid = MBXWindowRecord(display, (Window)[window unsignedLongValue])[@"pid"];
        if (pid != nil) {
            [owning addObject:pid];
        }
    }
    pid_t pid = MenuWindowlessProcessForExecutable(executable, pids, owning, ^NSString *(pid_t p) {
        return MBSearchExecutableOfProcess(p);
    });
    if (pid > 0) {
        MenuRequestApplicationActivation(display, pid);
    }
    return pid;
}
