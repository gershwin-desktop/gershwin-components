/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "STWindowController.h"
#import "STAppearance.h"
#import "STCells.h"
#import "STDisksView.h"
#import "STFormat.h"
#import "STKindsView.h"
#import "STMainWindow.h"
#import "STScanModel.h"
#import "STTrash.h"
#import "STTreemapView.h"
#import "STWorkspace.h"
#include "STLayout.h"
#include "STVolumes.h"

#include <errno.h>
#include <string.h>

/* The sidebar's soft backdrop. */
@interface STSidebarBackground : NSView
@end

@implementation STSidebarBackground

- (void)drawRect:(NSRect)dirtyRect
{
    [STSidebarColor() set];
    NSRectFill(dirtyRect);
}

@end

/* Where you are: the folders from the scanned one down to the shown one,
 * each a click away. */
@interface STPathControl : NSPathControl
@end

@implementation STPathControl

/* A click selects at once, also while the window is not yet the key
 * window, as list rows do. */
- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
    return YES;
}

@end

/* The window refreshes its list and picture every this many progress
 * ticks while a scan runs: often enough to watch, seldom enough to stay
 * light. */
static const int kRefreshTicks = 4;

@interface STWindowController () <NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate, NSSplitViewDelegate,
                                  STDisksViewDelegate, STTreemapViewDelegate>
@end

@implementation STWindowController {
    NSScrollView *_disksScroll;
    STDisksView *_disks;
    NSView *_results;

    NSButton *_disksButton;
    NSPathControl *_pathBar;

    STListView *_list;
    STTreemapView *_treemap;
    STListView *_largest;
    STKindsView *_kinds;

    NSProgressIndicator *_spinner;
    NSTextField *_status;
    NSTextField *_emptyLabel; /* over the list of an empty folder */
    NSButton *_rescanButton;
    NSButton *_revealButton;
    NSButton *_trashButton;

    STScanModel *_model;
    NSString *_title;
    uint32_t _folder;
    /* the selected file or folder, at any depth below the shown folder;
     * the list shows the row of the item that holds it */
    uint32_t _selected;
    BOOL _selectingRow; /* the list's row follows _selected, not the reverse */
    NSArray *_items;
    NSArray *_largestItems;
    NSString *_statusText;
    NSArray *_pendingPath;  /* names to go back to after a rescan */
    NSTimer *_timer;
    int _ticks;
    NSUInteger _shownGeneration;
    NSDateFormatter *_dates;
    NSNumberFormatter *_numbers;
}

- (instancetype)init
{
    if ((self = [super init])) {
        _selected = ST_NONE;
        _dates = [[NSDateFormatter alloc] init];
        /* the dates speak the window's language, in the user's region
         * when that speaks it too */
        [_dates setLocale:STDisplayLocale(NSLocalizedString(@"LanguageCode", @"two-letter code of this language"),
                                          [NSLocale currentLocale])];
        [_dates setDateStyle:NSDateFormatterMediumStyle];
        [_dates setTimeStyle:NSDateFormatterNoStyle];
        _numbers = [[NSNumberFormatter alloc] init];
        [_numbers setNumberStyle:NSNumberFormatterDecimalStyle];
        /* the language's grouping, also where the system has no locale data */
        [_numbers setUsesGroupingSeparator:YES];
        [_numbers setGroupingSize:3];
        [_numbers setGroupingSeparator:NSLocalizedString(@",", @"thousands separator")];
        [self buildWindow];
    }
    return self;
}

#pragma mark - Building

- (void)buildWindow
{
    _window = STNewMainWindow();
    [_window setTitle:@"Storage"];
    [_window setDelegate:self];

    NSView *content = [_window contentView];
    _disksScroll = [[NSScrollView alloc] initWithFrame:[content bounds]];
    [_disksScroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [_disksScroll setHasVerticalScroller:YES];
    [_disksScroll setAutohidesScrollers:YES];
    [_disksScroll setBorderType:NSNoBorder];
    [_disksScroll setDrawsBackground:YES];
    [_disksScroll setBackgroundColor:STSidebarColor()];
    _disks = [[STDisksView alloc] initWithFrame:[content bounds]];
    _disks.delegate = self;
    [_disksScroll setDocumentView:_disks];

    _results = [[NSView alloc] initWithFrame:[content bounds]];
    [_results setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [self buildResults];
}

- (NSTableColumn *)columnNamed:(NSString *)identifier title:(NSString *)title width:(CGFloat)width
{
    NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:identifier];
    [[column headerCell] setStringValue:title];
    [column setWidth:width];
    /* only the name column gives way when the window narrows; sizes and
     * dates are never cut */
    [column setMinWidth:width];
    [column setEditable:NO];
    return column;
}

- (NSScrollView *)scrollViewFor:(NSView *)view frame:(NSRect)frame
{
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:frame];
    [scroll setHasVerticalScroller:YES];
    [scroll setAutohidesScrollers:YES];
    [scroll setBorderType:NSNoBorder];
    [scroll setDocumentView:view];
    return scroll;
}

- (void)buildResults
{
    NSRect b = [_results bounds];
    CGFloat W = NSWidth(b), H = NSHeight(b);

    /* top bar: back to the disks, and where you are */
    NSView *top = [[NSView alloc] initWithFrame:NSMakeRect(0, H - ST_TOP_BAR_HEIGHT, W, ST_TOP_BAR_HEIGHT)];
    [top setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    _disksButton = STButton(NSLocalizedString(@"All Disks", @"button back to the disks page"), self,
                            @selector(showDisks:));
    [_disksButton setFrameOrigin:NSMakePoint(METRICS_CONTENT_SIDE_MARGIN, METRICS_SPACE_12)];
    [top addSubview:_disksButton];
    /* the path reads as a label beside the button, a control's spacing
     * away */
    CGFloat px = NSMaxX([_disksButton frame]) + METRICS_SPACE_12;
    _pathBar = [[STPathControl alloc]
        initWithFrame:NSMakeRect(px, METRICS_SPACE_12, W - px - METRICS_CONTENT_SIDE_MARGIN, METRICS_BUTTON_HEIGHT)];
    [_pathBar setAutoresizingMask:NSViewWidthSizable];
    [_pathBar setTarget:self];
    [_pathBar setAction:@selector(pathClicked:)];
    /* the arrow keys stay with the list */
    [_pathBar setRefusesFirstResponder:YES];
    [top addSubview:_pathBar];
    [_results addSubview:top];

    /* bottom bar: what is going on, and what can be done.  The buttons
     * for the selected item come last, the harmless one in the corner
     * where a default button would stand, so the Trash is never the
     * button the eye lands on first; Rescan, which acts on the whole
     * scan, stands apart as a group of its own. */
    NSView *bottom = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, W, ST_BOTTOM_BAR_HEIGHT)];
    [bottom setAutoresizingMask:NSViewWidthSizable | NSViewMaxYMargin];
    _revealButton = STButton(NSLocalizedString(@"Show in Workspace", @"button"), self, @selector(showInWorkspace:));
    _trashButton = STButton(NSLocalizedString(@"Move to Trash", @"button"), self, @selector(moveToTrash:));
    _rescanButton = STButton(NSLocalizedString(@"Rescan", @"button"), self, @selector(rescan:));
    NSArray *buttons = @[ _revealButton, _trashButton, _rescanButton ];
    double widths[3], lefts[3];
    const int newGroup[3] = { 0, 0, 1 };
    NSUInteger i;
    for (i = 0; i < 3; i++) {
        widths[i] = NSWidth([buttons[i] frame]);
    }
    CGFloat buttonsLeft = st_row_from_right(W - METRICS_CONTENT_SIDE_MARGIN, widths, newGroup, 3,
                                            METRICS_BUTTON_HORIZ_INTERSPACE, ST_BUTTON_GROUP_GAP, lefts);
    for (i = 0; i < 3; i++) {
        NSButton *button = buttons[i];
        [button setFrameOrigin:NSMakePoint(lefts[i], METRICS_CONTENT_BOTTOM_MARGIN)];
        [button setAutoresizingMask:NSViewMinXMargin];
        [bottom addSubview:button];
    }
    /* the spinner and the status line share the buttons' row */
    CGFloat spinnerSide = METRICS_SPACE_16;
    _spinner = [[NSProgressIndicator alloc]
        initWithFrame:NSMakeRect(METRICS_CONTENT_SIDE_MARGIN,
                                 st_center_in_row(METRICS_CONTENT_BOTTOM_MARGIN, METRICS_BUTTON_HEIGHT, spinnerSide),
                                 spinnerSide, spinnerSide)];
    [_spinner setStyle:NSProgressIndicatorSpinningStyle];
    [_spinner setIndeterminate:YES];
    [_spinner setDisplayedWhenStopped:NO];
    [bottom addSubview:_spinner];
    _status = STLabel(@"", METRICS_FONT_SYSTEM_REGULAR_11);
    [_status setTextColor:STQuietTextColor()];
    [[_status cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
    CGFloat lh = NSHeight([_status frame]);
    CGFloat sx = METRICS_CONTENT_SIDE_MARGIN;
    [_status setFrame:NSMakeRect(sx, st_center_in_row(METRICS_CONTENT_BOTTOM_MARGIN, METRICS_BUTTON_HEIGHT, lh),
                                 buttonsLeft - METRICS_SPACE_12 - sx, lh)];
    [_status setAutoresizingMask:NSViewWidthSizable];
    [bottom addSubview:_status];
    [_results addSubview:bottom];

    /* middle: sidebar | list over treemap */
    NSRect middle = NSMakeRect(0, ST_BOTTOM_BAR_HEIGHT, W, H - ST_TOP_BAR_HEIGHT - ST_BOTTOM_BAR_HEIGHT);
    NSSplitView *split = [[STSplitView alloc] initWithFrame:middle];
    [split setDelegate:self];
    [split setVertical:YES];
    [split setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

    NSView *sidebar = [self buildSidebarWithHeight:NSHeight(middle)];
    [split addSubview:sidebar];

    NSRect mainRect = NSMakeRect(0, 0, W - ST_SIDEBAR_WIDTH, NSHeight(middle));
    NSSplitView *stack = [[STSplitView alloc] initWithFrame:mainRect];
    [stack setVertical:NO];
    [stack setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

    _list = [[STListView alloc] initWithFrame:NSMakeRect(0, 0, NSWidth(mainRect), NSHeight(mainRect) / 2)];
    NSTableColumn *name = [self columnNamed:@"name" title:NSLocalizedString(@"Name", @"column")
                                      width:NSWidth(mainRect) - ST_SIZE_COLUMN_WIDTH - ST_SHARE_COLUMN_WIDTH
                                            - ST_DATE_COLUMN_WIDTH - METRICS_SCROLLBAR_WIDTH - METRICS_SPACE_8];
    [name setDataCell:[[STNameCell alloc] init]];
    [name setResizingMask:NSTableColumnAutoresizingMask];
    [name setMinWidth:ST_NAME_COLUMN_MIN_WIDTH];
    NSTableColumn *size = [self columnNamed:@"size" title:NSLocalizedString(@"Size", @"column")
                                      width:ST_SIZE_COLUMN_WIDTH];
    [[size dataCell] setAlignment:NSRightTextAlignment];
    [[size dataCell] setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [[size headerCell] setAlignment:NSRightTextAlignment];
    NSTableColumn *share = [self columnNamed:@"share" title:@"" width:ST_SHARE_COLUMN_WIDTH];
    [share setDataCell:[[STShareCell alloc] init]];
    NSTableColumn *date = [self columnNamed:@"date" title:NSLocalizedString(@"Date Modified", @"column")
                                      width:ST_DATE_COLUMN_WIDTH];
    [[date dataCell] setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    for (NSTableColumn *c in @[ name, size, share, date ]) {
        [_list addTableColumn:c];
    }
    [_list setRowHeight:ST_ROW_HEIGHT];
    [_list setUsesAlternatingRowBackgroundColors:YES];
    [_list setAllowsMultipleSelection:NO];
    [_list setAllowsEmptySelection:YES];
    [_list setColumnAutoresizingStyle:NSTableViewFirstColumnOnlyAutoresizingStyle];
    [_list setDataSource:self];
    [_list setDelegate:self];
    [_list setTarget:self];
    [_list setDoubleAction:@selector(listDoubleClicked:)];
    [_list setReturnAction:@selector(openSelection:)];
    NSScrollView *listScroll = [self scrollViewFor:_list
                                             frame:NSMakeRect(0, 0, NSWidth(mainRect), NSHeight(mainRect) * 0.42)];
    [stack addSubview:listScroll];
    _emptyLabel = STLabel(NSLocalizedString(@"This folder is empty.", @"list of an empty folder"),
                          METRICS_FONT_SYSTEM_REGULAR_13);
    [_emptyLabel setTextColor:STQuietTextColor()];
    NSRect el = [_emptyLabel frame];
    el.origin = NSMakePoint(floor((NSWidth([listScroll bounds]) - NSWidth(el)) / 2),
                            floor((NSHeight([listScroll bounds]) - NSHeight(el)) / 2));
    [_emptyLabel setFrame:el];
    [_emptyLabel setAutoresizingMask:NSViewMinXMargin | NSViewMaxXMargin | NSViewMinYMargin | NSViewMaxYMargin];
    [_emptyLabel setHidden:YES];
    [listScroll addSubview:_emptyLabel];

    _treemap = [[STTreemapView alloc]
        initWithFrame:NSMakeRect(0, 0, NSWidth(mainRect), NSHeight(mainRect) * 0.58)];
    _treemap.delegate = self;
    [stack addSubview:_treemap];
    [stack adjustSubviews];
    [split addSubview:stack];
    [self splitView:split resizeSubviewsWithOldSize:[split bounds].size];
    [_results addSubview:split];
}

- (NSView *)buildSidebarWithHeight:(CGFloat)height
{
    CGFloat w = ST_SIDEBAR_WIDTH;
    NSView *sidebar = [[STSidebarBackground alloc] initWithFrame:NSMakeRect(0, 0, w, height)];
    [sidebar setAutoresizingMask:NSViewHeightSizable];
    CGFloat inner = w - ST_SIDEBAR_LEADING - ST_SIDEBAR_TRAILING;

    /* Two groups without a box, each a small bold heading over what it
     * names: the headings a text gap above their contents, the groups
     * the group spacing apart. */
    _kinds = [[STKindsView alloc] initWithFrame:NSMakeRect(ST_SIDEBAR_LEADING, METRICS_SPACE_12, inner, 0)];
    NSRect kf = [_kinds frame];
    kf.size.height = [_kinds neededHeight];
    [_kinds setFrame:kf];
    [_kinds setAutoresizingMask:NSViewMaxYMargin];
    [sidebar addSubview:_kinds];

    NSTextField *kindsTitle = STLabel(NSLocalizedString(@"Space by kind", @"sidebar heading"),
                                      METRICS_FONT_SYSTEM_BOLD_11);
    [kindsTitle setFrameOrigin:NSMakePoint(ST_SIDEBAR_LEADING, NSMaxY(kf) + METRICS_TITLE_MESSAGE_GAP)];
    [kindsTitle setAutoresizingMask:NSViewMaxYMargin];
    [sidebar addSubview:kindsTitle];

    NSTextField *largestTitle = STLabel(NSLocalizedString(@"Largest files", @"sidebar heading"),
                                        METRICS_FONT_SYSTEM_BOLD_11);
    CGFloat ty = height - METRICS_SPACE_12 - NSHeight([largestTitle frame]);
    [largestTitle setFrameOrigin:NSMakePoint(ST_SIDEBAR_LEADING, ty)];
    [largestTitle setAutoresizingMask:NSViewMinYMargin];
    [sidebar addSubview:largestTitle];

    /* The list runs from edge to edge, so its scroller sits against the
     * divider; its icons and sizes line up with the headings and with
     * the legend's swatches and sizes. */
    CGFloat listBottom = NSMaxY([kindsTitle frame]) + METRICS_SPACE_20;
    CGFloat listTop = ty - METRICS_TITLE_MESSAGE_GAP;
    _largest = [[STListView alloc] initWithFrame:NSMakeRect(0, 0, w, listTop - listBottom)];
    /* the columns and the space the list keeps around each fill the
     * width beside the scroller exactly, so the sizes are never cut */
    NSTableColumn *name = [self columnNamed:@"name" title:@""
                                      width:w - ST_SIDEBAR_SIZE_COLUMN_WIDTH - METRICS_SCROLLBAR_WIDTH
                                            - 2 * [_largest intercellSpacing].width];
    STNameCell *nameCell = [[STNameCell alloc] init];
    nameCell.leadingInset = ST_SIDEBAR_LEADING - [_largest intercellSpacing].width / 2;
    [name setDataCell:nameCell];
    NSTableColumn *size = [self columnNamed:@"size" title:@"" width:ST_SIDEBAR_SIZE_COLUMN_WIDTH];
    [[size dataCell] setAlignment:NSRightTextAlignment];
    [[size dataCell] setFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [(NSTextFieldCell *)[size dataCell] setTextColor:STQuietTextColor()];
    [_largest addTableColumn:name];
    [_largest addTableColumn:size];
    [_largest setHeaderView:nil];
    [_largest setRowHeight:ST_ROW_HEIGHT];
    [_largest setBackgroundColor:STSidebarColor()];
    [_largest setGridStyleMask:NSTableViewGridNone];
    [_largest setColumnAutoresizingStyle:NSTableViewFirstColumnOnlyAutoresizingStyle];
    [_largest setDataSource:self];
    [_largest setDelegate:self];
    NSScrollView *scroll = [self scrollViewFor:_largest
                                         frame:NSMakeRect(0, listBottom, w, listTop - listBottom)];
    [scroll setDrawsBackground:NO];
    [scroll setAutoresizingMask:NSViewHeightSizable | NSViewWidthSizable];
    [sidebar addSubview:scroll];
    return sidebar;
}

#pragma mark - Pages

- (void)showWindow
{
    if ([_results superview] == nil && [_disksScroll superview] == nil) {
        [self showDisks:nil];
    }
    [_window makeKeyAndOrderFront:nil];
}

- (void)showPage:(NSView *)page
{
    NSView *content = [_window contentView];
    for (NSView *v in [[content subviews] copy]) {
        [v removeFromSuperview];
    }
    [page setFrame:[content bounds]];
    [content addSubview:page];
}

- (void)showDisks:(id)sender
{
    [self stopTimer];
    [_model stop];
    _model = nil;
    [_window setTitle:@"Storage"];
    [self showPage:_disksScroll];
    [_disks setFrame:[[_disksScroll contentView] bounds]];
    [_disks reload];
}

#pragma mark - Scanning

- (void)scanPath:(NSString *)path title:(NSString *)title
{
    [self scanPath:path title:title returnTo:nil];
}

/* Starts a scan; when it ends, the window goes to the folder with the
 * names "folder" below the root, as far as it still exists.  The place
 * belongs to this scan only: a small folder may be read completely
 * before this returns. */
- (void)scanPath:(NSString *)path title:(NSString *)title returnTo:(NSArray *)folder
{
    [self stopTimer];
    _pendingPath = nil;
    [_model stop];
    STScanModel *model = [[STScanModel alloc] initWithPath:path];
    if (model == nil || model.state == STScanFailed) {
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:[NSString stringWithFormat:NSLocalizedString(@"\"%@\" could not be read.", @"alert"),
                                                         title]];
        [alert setInformativeText:model.error == EACCES
                   ? NSLocalizedString(@"You do not have permission to look inside it.", @"alert")
                   : NSLocalizedString(@"It may have been moved, or the disk may no longer be connected.", @"alert")];
        [alert addButtonWithTitle:NSLocalizedString(@"OK", @"button")];
        [alert runModal];
        return;
    }
    _model = model;
    _title = [title copy];
    _folder = 0;
    _selected = ST_NONE;
    _items = @[];
    _largestItems = @[];
    _shownGeneration = NSNotFound;
    [_window setTitle:title];
    [self showPage:_results];
    _treemap.model = model;
    _treemap.folder = 0;
    [self updateButtons];
    [_spinner startAnimation:nil];
    [self placeStatusAfterSpinner:YES];
    _ticks = 0;
    _pendingPath = [folder copy];
    _timer = [NSTimer scheduledTimerWithTimeInterval:ST_PROGRESS_INTERVAL
                                              target:self
                                            selector:@selector(tick:)
                                            userInfo:nil
                                             repeats:YES];
    [self tick:nil];
}

- (void)stopTimer
{
    [_timer invalidate];
    _timer = nil;
    [_spinner stopAnimation:nil];
    [self placeStatusAfterSpinner:NO];
}

/* The status line starts at the margin, and moves aside for the spinner
 * while a scan runs. */
- (void)placeStatusAfterSpinner:(BOOL)spinning
{
    NSRect frame = [_status frame];
    CGFloat right = NSMaxX(frame);
    frame.origin.x = spinning ? NSMaxX([_spinner frame]) + METRICS_SPACE_8 : METRICS_CONTENT_SIDE_MARGIN;
    frame.size.width = right - frame.origin.x;
    [_status setFrame:frame];
    [[_status superview] setNeedsDisplay:YES];
}

- (void)tick:(NSTimer *)timer
{
    if (_model == nil) {
        [self stopTimer];
        return;
    }
    STScanState state = _model.state;
    if (state == STScanRunning) {
        NSString *where = [_model currentFolderPath];
        [self setStatus:[NSString stringWithFormat:NSLocalizedString(@"%@ found so far. Reading %@...", @"status"),
                                                   STFormatSize([_model totalSize]), where]];
        if (_ticks++ % kRefreshTicks == 0) {
            [self refreshContents];
        }
        return;
    }
    [self stopTimer];
    [self refreshContents];
    if (_pendingPath != nil) {
        [self goToNames:_pendingPath];
        _pendingPath = nil;
    }
    [self updateButtons];
    [self showFolderStatus];
}

- (void)stopScan:(id)sender
{
    [_model stop];
}

- (void)rescan:(id)sender
{
    if (_model == nil || _model.state == STScanRunning) {
        return;
    }
    NSArray *chain = [_model ancestorsOfNode:_folder];
    NSMutableArray *names = [NSMutableArray array];
    for (NSUInteger i = 1; i < [chain count]; i++) {
        [names addObject:[_model itemForNode:[chain[i] unsignedIntValue]].name];
    }
    [self scanPath:_model.path title:_title returnTo:names];
}

/* Goes to the folder with these names below the root, as far as it
 * still exists. */
- (void)goToNames:(NSArray *)names
{
    uint32_t node = 0;
    for (NSString *name in names) {
        uint32_t next = ST_NONE;
        for (STItem *item in [_model childrenOfNode:node]) {
            if (item.isFolder && [item.name isEqual:name]) {
                next = item.node;
                break;
            }
        }
        if (next == ST_NONE) {
            break;
        }
        node = next;
    }
    [self goToFolder:node select:ST_NONE];
}

#pragma mark - Showing a folder

- (void)setStatus:(NSString *)text
{
    _statusText = [text copy];
    [_status setStringValue:text ?: @""];
}

- (void)showFolderStatus
{
    if (_model == nil) {
        return;
    }
    STItem *folder = [_model itemForNode:_folder];
    [_emptyLabel setHidden:folder.items > 0 || _model.state == STScanRunning];
    /* whole sentences, so that a note after them reads as one */
    NSString *text;
    if (folder.items == 0) {
        text = [NSString stringWithFormat:NSLocalizedString(@"%@, empty.", @"status: size of an empty folder"),
                                          STFormatSize(folder.size)];
    } else if (folder.items == 1) {
        text = [NSString stringWithFormat:NSLocalizedString(@"%@ in 1 item.", @"status: size"),
                                          STFormatSize(folder.size)];
    } else {
        text = [NSString stringWithFormat:NSLocalizedString(@"%@ in %@ items.", @"status: size, count"),
                                          STFormatSize(folder.size), [_numbers stringFromNumber:@(folder.items)]];
    }
    if (_model.state == STScanStopped) {
        text = [text stringByAppendingFormat:@" %@", NSLocalizedString(@"The scan was stopped, so sizes may be "
                                                                       @"incomplete.", @"status")];
    } else if ([_model problems] > 0) {
        text = [text stringByAppendingFormat:@" %@", NSLocalizedString(@"Some items could not be read.", @"status")];
    }
    [self setStatus:text];
}

- (void)refreshContents
{
    NSUInteger generation = _model.generation;
    if (generation == _shownGeneration) {
        return;
    }
    _shownGeneration = generation;
    _items = [_model childrenOfNode:_folder];
    [_list reloadData];
    [_emptyLabel setHidden:[_items count] > 0 || _model.state == STScanRunning];
    [self selectInList:_selected];
    [_treemap reload];
    _largestItems = [_model largestFilesBelow:0 count:ST_LARGEST_COUNT];
    [_largest reloadData];
    uint64_t totals[ST_KIND_COUNT];
    [_model kindTotalsBelow:0 into:totals];
    /* Asked again on each change: the free space moves when the Trash
     * is emptied and as other programs write. */
    uint64_t capacity = 0, available = 0;
    st_volume_space([_model.path fileSystemRepresentation], &capacity, &available);
    [_kinds setTotals:totals capacity:capacity available:available];
    [self updatePathBar];
}

- (void)updatePathBar
{
    NSArray *chain = [_model ancestorsOfNode:_folder];
    NSMutableArray *cells = [NSMutableArray array];
    for (NSUInteger i = 0; i < [chain count]; i++) {
        uint32_t node = [chain[i] unsignedIntValue];
        NSString *path = [_model displayPathOfNode:node];
        NSString *name = i == 0 ? _title : [_model itemForNode:node].name;
        NSPathComponentCell *cell = [[NSPathComponentCell alloc] init];
        [cell setURL:[NSURL fileURLWithPath:path]];
        [cell setImage:[[NSWorkspace sharedWorkspace] iconForFile:path]];
        /* The control shows the file name by itself; themes that do not
         * draw path controls put a title on top of it. */
        if (![name isEqual:[path lastPathComponent]]) {
            [cell setStringValue:name ?: @""];
        }
        [cells addObject:cell];
    }
    [_pathBar setPathComponentCells:cells];
}

- (void)goToFolder:(uint32_t)folder select:(uint32_t)node
{
    _folder = folder;
    _selected = node;
    _shownGeneration = NSNotFound;
    _treemap.folder = folder;
    [self refreshContents];
    [self selectInList:node];
    if (_model.state != STScanRunning) {
        [self showFolderStatus];
    }
    [self updateButtons];
}

/* The item of the shown folder that holds "node" (or is it), or ST_NONE
 * when the node is not below the shown folder. */
- (uint32_t)rowNodeOfNode:(uint32_t)node
{
    if (node == ST_NONE || _model == nil) {
        return ST_NONE;
    }
    NSArray *chain = [_model ancestorsOfNode:node];
    NSUInteger i;
    for (i = 0; i + 1 < [chain count]; i++) {
        if ([chain[i] unsignedIntValue] == _folder) {
            return [chain[i + 1] unsignedIntValue];
        }
    }
    return ST_NONE;
}

- (void)selectInList:(uint32_t)node
{
    uint32_t rowNode = [self rowNodeOfNode:node];
    NSUInteger row = NSNotFound, i;
    for (i = 0; i < [_items count] && rowNode != ST_NONE; i++) {
        if (((STItem *)_items[i]).node == rowNode) {
            row = i;
            break;
        }
    }
    if (row == NSNotFound) {
        _selectingRow = YES;
        [_list deselectAll:nil];
        _selectingRow = NO;
        _treemap.selectedNode = ST_NONE;
        if (node != ST_NONE && _selected == node) {
            /* the selected item went away (it was in the trash) */
            _selected = ST_NONE;
        }
        return;
    }
    _selected = node;
    /* Selecting the row must not make the row's item the selection: a
     * file deep inside it stays the one the buttons act on. */
    _selectingRow = YES;
    [_list selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    _selectingRow = NO;
    [_list scrollRowToVisible:(NSInteger)row];
    _treemap.selectedNode = node;
}

- (void)pathClicked:(id)sender
{
    NSArray *chain = [_model ancestorsOfNode:_folder];
    NSUInteger index = [[_pathBar pathComponentCells] indexOfObjectIdenticalTo:[_pathBar clickedPathComponentCell]];
    if (index < [chain count]) { /* NSNotFound beside the path */
        uint32_t target = [chain[index] unsignedIntValue];
        /* coming back up, the folder you were in stays selected */
        uint32_t select = index + 1 < [chain count] ? [chain[index + 1] unsignedIntValue] : ST_NONE;
        [self goToFolder:target select:select];
    }
}

- (void)enclosingFolder:(id)sender
{
    if (_model == nil || _folder == 0) {
        return;
    }
    NSArray *chain = [_model ancestorsOfNode:_folder];
    if ([chain count] >= 2) {
        [self goToFolder:[chain[[chain count] - 2] unsignedIntValue] select:_folder];
    }
}

- (void)openNode:(uint32_t)node
{
    STItem *item = [_model itemForNode:node];
    /* the Trash is one item: what is in it is gone already */
    if (item.isFolder && !item.isTrash) {
        [self goToFolder:node select:ST_NONE];
    }
}

- (void)openSelection:(id)sender
{
    if (_selected != ST_NONE) {
        [self openNode:_selected];
    }
}

- (void)listDoubleClicked:(id)sender
{
    NSInteger row = [_list clickedRow];
    if (row >= 0 && (NSUInteger)row < [_items count]) {
        [self openNode:((STItem *)_items[(NSUInteger)row]).node];
    }
}

#pragma mark - Actions

- (STItem *)selectedItem
{
    if (_model == nil || _selected == ST_NONE || _selected == 0) {
        return nil;
    }
    return [_model itemForNode:_selected];
}

- (void)updateButtons
{
    BOOL running = _model.state == STScanRunning;
    BOOL selection = [self selectedItem] != nil;
    [_revealButton setEnabled:selection];
    [_trashButton setEnabled:selection && !running];
    [_rescanButton setTitle:running ? NSLocalizedString(@"Stop", @"button") : NSLocalizedString(@"Rescan", @"button")];
    [_rescanButton setAction:running ? @selector(stopScan:) : @selector(rescan:)];
    [_rescanButton setEnabled:_model != nil];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
    SEL action = [item action];
    BOOL results = [_results superview] != nil && _model != nil;
    BOOL running = _model.state == STScanRunning;
    if (action == @selector(showInWorkspace:)) {
        return results && [self selectedItem] != nil;
    }
    if (action == @selector(moveToTrash:)) {
        return results && !running && [self selectedItem] != nil;
    }
    if (action == @selector(rescan:)) {
        return results && !running;
    }
    if (action == @selector(stopScan:)) {
        return results && running;
    }
    if (action == @selector(enclosingFolder:)) {
        return results && _folder != 0;
    }
    if (action == @selector(openSelection:)) {
        return results && [self selectedItem].isFolder;
    }
    if (action == @selector(showDisks:)) {
        return [_disksScroll superview] == nil;
    }
    return YES;
}

- (NSString *)pathOfNode:(uint32_t)node
{
    NSData *bytes = [_model pathBytesOfNode:node];
    return STPathFromBytes([bytes bytes], [bytes length]);
}

- (void)showInWorkspace:(id)sender
{
    STItem *item = [self selectedItem];
    if (item == nil) {
        return;
    }
    NSString *path = [self pathOfNode:item.node];
    NSString *reason = nil;
    if (path == nil || !STShowInWorkspace(path, &reason)) {
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:[NSString stringWithFormat:NSLocalizedString(@"\"%@\" could not be shown.", @"alert"),
                                                         item.name]];
        [alert setInformativeText:reason ?: NSLocalizedString(@"Its name cannot be handed to the file manager.",
                                                              @"alert")];
        [alert addButtonWithTitle:NSLocalizedString(@"OK", @"button")];
        [alert runModal];
    }
}

- (void)moveToTrash:(id)sender
{
    STItem *item = [self selectedItem];
    if (item == nil || _model.state == STScanRunning) {
        return;
    }
    if ([_model isNodeInTrash:item.node]) {
        NSAlert *already = [[NSAlert alloc] init];
        [already setMessageText:item.isTrash
                     ? NSLocalizedString(@"These items are in the Trash already.", @"alert")
                     : [NSString stringWithFormat:NSLocalizedString(@"\"%@\" is in the Trash already.", @"alert"),
                                                  item.name]];
        [already setInformativeText:NSLocalizedString(@"Empty the Trash in Workspace to free this space.", @"alert")];
        [already addButtonWithTitle:NSLocalizedString(@"OK", @"button")];
        [already runModal];
        return;
    }
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:[NSString stringWithFormat:NSLocalizedString(@"Move \"%@\" to the Trash?", @"alert"),
                                                     item.name]];
    /* Space is free only when every name of a file is gone; say so
     * rather than promise space that hard links keep in use. */
    uint64_t frees = [_model bytesFreedByRemovingNode:item.node];
    NSString *info;
    if (frees == 0 && item.size > 0 && !item.isFolder) {
        info = NSLocalizedString(@"Other places still use this file, so this frees no space. You can take it out "
                                 @"of the Trash later.", @"alert");
    } else if (frees < item.size) {
        info = [NSString stringWithFormat:NSLocalizedString(@"It and everything in it use %@, but other places "
                                                            @"still use some of its files, so this frees %@. You "
                                                            @"can take it out of the Trash later.", @"alert"),
                                          STFormatSize(item.size), STFormatSize(frees)];
    } else {
        info = [NSString stringWithFormat:item.isFolder
                    ? NSLocalizedString(@"It and everything in it use %@. You can take it out of the Trash later.",
                                        @"alert")
                    : NSLocalizedString(@"It uses %@. You can take it out of the Trash later.", @"alert"),
                    STFormatSize(item.size)];
    }
    [alert setInformativeText:info];
    [alert addButtonWithTitle:NSLocalizedString(@"Move to Trash", @"button")];
    [alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"button")];
    if ([alert runModal] != NSAlertFirstButtonReturn) {
        return;
    }
    NSString *reason = nil;
    NSData *pathBytes = [_model pathBytesOfNode:item.node];
    if (!STMoveToTrash(pathBytes, STTrashFolder(), &reason)) {
        /* Gone already (removed by someone else): it leaves the list and
         * the totals now, as it would after a new scan. */
        if (!STPathExists(pathBytes)) {
            [_model removeNode:item.node];
            _selected = ST_NONE;
            _shownGeneration = NSNotFound;
            [self refreshContents];
            [self updateButtons];
            [self showFolderStatus];
        }
        NSAlert *failed = [[NSAlert alloc] init];
        [failed setMessageText:[NSString stringWithFormat:NSLocalizedString(@"\"%@\" could not be moved to the Trash.",
                                                                            @"alert"),
                                                          item.name]];
        [failed setInformativeText:reason ?: @""];
        [failed addButtonWithTitle:NSLocalizedString(@"OK", @"button")];
        [failed runModal];
        return;
    }
    [_model removeNode:item.node];
    _selected = ST_NONE;
    _shownGeneration = NSNotFound;
    [self refreshContents];
    [self updateButtons];
    if (frees == 0 && item.size > 0) {
        [self setStatus:[NSString stringWithFormat:NSLocalizedString(@"\"%@\" is in the Trash. Other places still "
                                                                     @"use it, so this frees no space.",
                                                                     @"status after trashing a hard link"),
                                                   item.name]];
    } else {
        [self setStatus:[NSString stringWithFormat:NSLocalizedString(@"\"%@\" is in the Trash. Empty the Trash to "
                                                                     @"free %@.", @"status after trashing"),
                                                   item.name, STFormatSize(frees)]];
    }
}

- (void)scanHomeFolder:(id)sender
{
    [self scanPath:NSHomeDirectory() title:NSLocalizedString(@"Home folder", @"row title")];
}

/* The folder the person chose.  The desktop's panel, in its list view,
 * answers with the folder it shows even when a folder in it is
 * highlighted, which is the one meant: that highlight is read from the
 * panel's file list (a table with name and size columns). */
- (NSString *)folderChosenIn:(NSOpenPanel *)panel
{
    NSString *path = [[panel filenames] firstObject];
    NSMutableArray *views = [NSMutableArray arrayWithObject:[panel contentView]];
    while ([views count] > 0) {
        NSView *view = [views lastObject];
        [views removeLastObject];
        [views addObjectsFromArray:[view subviews]];
        if (![view isKindOfClass:[NSTableView class]] || [view isHiddenOrHasHiddenAncestor]) {
            continue;
        }
        NSTableView *table = (NSTableView *)view;
        NSTableColumn *name = [table tableColumnWithIdentifier:@"name"];
        NSInteger row = [table selectedRow];
        if (name == nil || [table tableColumnWithIdentifier:@"size"] == nil || row < 0
            || ![[table dataSource] respondsToSelector:@selector(tableView:objectValueForTableColumn:row:)]) {
            continue;
        }
        id value = [[table dataSource] tableView:table objectValueForTableColumn:name row:row];
        BOOL folder = NO;
        if ([value isKindOfClass:[NSString class]] && path != nil) {
            NSString *inside = [path stringByAppendingPathComponent:value];
            if ([[NSFileManager defaultManager] fileExistsAtPath:inside isDirectory:&folder] && folder) {
                return inside;
            }
        }
    }
    return path;
}

- (void)chooseFolder:(id)sender
{
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    [panel setCanChooseDirectories:YES];
    [panel setCanChooseFiles:NO];
    [panel setAllowsMultipleSelection:NO];
    [panel setTitle:NSLocalizedString(@"Choose a Folder", @"open panel title")];
    /* The prompt names the field here, not the button, so the button,
     * the panel's default, is titled for what it does as well. */
    [panel setPrompt:NSLocalizedString(@"Scan", @"open panel button")];
    [(NSButtonCell *)[panel defaultButtonCell] setTitle:NSLocalizedString(@"Scan", @"open panel button")];
    if ([panel runModalForDirectory:NSHomeDirectory() file:nil types:nil] == NSOKButton) {
        NSString *path = [self folderChosenIn:panel];
        if (path != nil) {
            [self scanPath:path title:[[NSFileManager defaultManager] displayNameAtPath:path]];
        }
    }
}

#pragma mark - Disks page

- (void)disksView:(STDisksView *)view scanPath:(NSString *)path title:(NSString *)title
{
    [self scanPath:path title:title];
}

- (void)disksViewChooseFolder:(STDisksView *)view
{
    [self chooseFolder:nil];
}

- (void)windowDidResize:(NSNotification *)notification
{
    if ([_disksScroll superview] != nil) {
        [_disks setFrame:[[_disksScroll contentView] bounds]];
        [_disks reload];
    }
}

#pragma mark - Treemap

- (void)treemapView:(STTreemapView *)view hoversOver:(STItem *)item
{
    if (item == nil) {
        [_status setStringValue:_statusText ?: @""];
        return;
    }
    NSString *where = item.isTrash ? item.name : [_model relativePathOfNode:item.node];
    [_status setStringValue:[NSString stringWithFormat:@"%@   %@", where,
                                                       STFormatSize(item.size)]];
}

- (void)treemapView:(STTreemapView *)view hoversOverSmallItems:(NSUInteger)count
               size:(uint64_t)size
           inFolder:(uint32_t)folder
{
    NSString *what = [NSString stringWithFormat:NSLocalizedString(@"%@ small items in %@",
                                                                  @"treemap hover: count, folder"),
                                                [_numbers stringFromNumber:@(count)],
                                                [_model relativePathOfNode:folder]];
    [_status setStringValue:[NSString stringWithFormat:@"%@   %@", what, STFormatSize(size)]];
}

- (void)treemapView:(STTreemapView *)view selectsNode:(uint32_t)node
{
    [self selectInList:node];
    [self updateButtons];
}

- (void)treemapView:(STTreemapView *)view selectsSmallItemsInFolder:(uint32_t)folder
{
    [self selectInList:ST_NONE];
    _selected = ST_NONE;
    [self updateButtons];
}

/* A folder opens; a file, or the small items of a folder, open the
 * folder they are in, with the file selected, so it can be seen in its
 * list. */
- (void)treemapView:(STTreemapView *)view opensNode:(uint32_t)node
{
    /* the shown folder's own small items: it is open already */
    if (node == _folder) {
        return;
    }
    STItem *item = [_model itemForNode:node];
    if (item.isFolder && !item.isTrash) {
        [self openNode:node];
        return;
    }
    NSArray *chain = [_model ancestorsOfNode:node];
    if ([chain count] >= 2) {
        uint32_t parent = [chain[[chain count] - 2] unsignedIntValue];
        if (parent != _folder) {
            [self goToFolder:parent select:node];
        }
    }
}

#pragma mark - Sidebar

/* The sidebar keeps its width; the list and the picture take the rest. */
- (void)splitView:(NSSplitView *)split resizeSubviewsWithOldSize:(NSSize)oldSize
{
    NSArray *panes = [split subviews];
    if ([panes count] != 2) {
        [split adjustSubviews];
        return;
    }
    NSRect b = [split bounds];
    CGFloat side = MIN(ST_SIDEBAR_WIDTH, NSWidth(b));
    [panes[0] setFrame:NSMakeRect(0, 0, side, NSHeight(b))];
    CGFloat x = side + [split dividerThickness];
    [panes[1] setFrame:NSMakeRect(x, 0, MAX(NSWidth(b) - x, 0), NSHeight(b))];
}

- (CGFloat)splitView:(NSSplitView *)split constrainMinCoordinate:(CGFloat)proposed ofSubviewAt:(NSInteger)index
{
    return ST_SIDEBAR_WIDTH;
}

- (CGFloat)splitView:(NSSplitView *)split constrainMaxCoordinate:(CGFloat)proposed ofSubviewAt:(NSInteger)index
{
    return ST_SIDEBAR_WIDTH;
}

#pragma mark - Tables

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
    return (NSInteger)[(table == _list ? _items : _largestItems) count];
}

- (id)tableView:(NSTableView *)table objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    NSArray *items = table == _list ? _items : _largestItems;
    if (row < 0 || (NSUInteger)row >= [items count]) {
        return nil;
    }
    STItem *item = items[(NSUInteger)row];
    NSString *identifier = [column identifier];
    if ([identifier isEqual:@"name"]) {
        return item;
    }
    if ([identifier isEqual:@"size"]) {
        return STFormatSize(item.size);
    }
    if ([identifier isEqual:@"share"]) {
        STItem *folder = [_model itemForNode:_folder];
        double fraction = folder.size ? (double)item.size / (double)folder.size : 0;
        return @[ @(fraction), @(item.isFolder && item.kind != ST_KIND_APPS ? -1 : (int)item.kind) ];
    }
    if ([identifier isEqual:@"date"]) {
        return [_dates stringFromDate:item.modified];
    }
    return nil;
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
    NSTableView *table = [notification object];
    NSInteger row = [table selectedRow];
    if (table == _list) {
        if (_selectingRow) {
            return;
        }
        if (row >= 0 && (NSUInteger)row < [_items count]) {
            _selected = ((STItem *)_items[(NSUInteger)row]).node;
            _treemap.selectedNode = _selected;
        } else {
            _selected = ST_NONE;
            _treemap.selectedNode = ST_NONE;
        }
        [self updateButtons];
        return;
    }
    if (row >= 0 && (NSUInteger)row < [_largestItems count]) {
        /* a largest file: show it in its folder */
        STItem *item = _largestItems[(NSUInteger)row];
        NSArray *chain = [_model ancestorsOfNode:item.node];
        if ([chain count] >= 2) {
            [self goToFolder:[chain[[chain count] - 2] unsignedIntValue] select:item.node];
        }
        [_largest deselectAll:nil];
    }
}

@end
