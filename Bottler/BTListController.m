/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTListController.h"
#import "AppearanceMetrics.h"
#import "BTListFilter.h"
#import "BTListNames.h"
#import "BTNativePrograms.h"
#import "BWFilterField.h"
#import "BWListCell.h"
#import "BWListEntry.h"

static const CGFloat BTWindowWidth = 560.0;
static const CGFloat BTWindowHeight = 480.0;
static const CGFloat BTListMinHeight = 110.0;
/* Two lines: the name and the description. */
static const CGFloat BTRowHeight = 36.0;
static const CGFloat BTSpinnerSize = 16.0;
static const CGFloat BTStatusHeight = 16.0;
static const CGFloat BTMessageTitleHeight = 18.0;
static const CGFloat BTMessageTextHeight = 48.0;
/* Rows that are only scrolled past are not worth two downloads each. */
static const NSTimeInterval BTRestTime = 0.4;

#pragma mark One row

@interface BTListRow : NSObject <BWListEntry>
{
    NSString *_name;
    NSString *_desc;
}
- (id)initWithName:(NSString *)name desc:(NSString *)desc;
@end

@implementation BTListRow

- (id)initWithName:(NSString *)name desc:(NSString *)desc
{
    self = [super init];
    if (self != nil) {
        _name = [name copy];
        _desc = [desc copy];
    }
    return self;
}

- (void)dealloc
{
    [_name release];
    [_desc release];
    [super dealloc];
}

- (NSString *)name
{
    return _name;
}

- (NSString *)desc
{
    return _desc;
}

@end

#pragma mark The table

/* Whoever types while the list has the keyboard wants to filter it. */
@interface BTListTable : NSTableView
{
    NSTextField *_filterField;
}
/* Not retained. */
@property (nonatomic, assign) NSTextField *filterField;
@end

@implementation BTListTable

@synthesize filterField = _filterField;

- (void)keyDown:(NSEvent *)event
{
    NSString *typed = [event characters];
    NSUInteger other = NSCommandKeyMask | NSControlKeyMask | NSAlternateKeyMask;
    if ([typed length] == 0 || ([event modifierFlags] & other) != 0
        || ![[NSCharacterSet alphanumericCharacterSet] characterIsMember:[typed characterAtIndex:0]]) {
        [super keyDown:event];
        return;
    }
    [[self window] makeFirstResponder:_filterField];
    NSText *editor = [_filterField currentEditor];
    [editor setSelectedRange:NSMakeRange([[editor string] length], 0)];
    [editor keyDown:event];
}

@end

#pragma mark What a background thread brings

@interface BTLoadedList : NSObject
{
@public
    BTListFilter *_filter;
    BTListNames *_names;
    BTNativePrograms *_natives;
}
@end

@implementation BTLoadedList

- (void)dealloc
{
    [_filter release];
    [_names release];
    [_natives release];
    [super dealloc];
}

@end

@implementation BTListController

@synthesize failedIdentifiers = _failedIdentifiers;

@synthesize delegate = _delegate;

- (id)initWithSizeFinder:(BTSizeFinder)finder
{
    NSString *descriptions = [[BTCatalogStore defaultDirectory] stringByAppendingPathComponent:@"Descriptions.plist"];
    BTCatalogStore *store = [[[BTCatalogStore alloc] initWithDirectory:[BTCatalogStore defaultDirectory]] autorelease];
    return [self initWithStore:store
              descriptionsPath:descriptions
                    nativePath:[BTNativePrograms defaultPath]
                  hasAppGarden:[[NSWorkspace sharedWorkspace] fullPathForApplication:@"AppGarden"] != nil
                    sizeFinder:finder];
}

- (id)initWithStore:(BTCatalogStore *)store descriptionsPath:(NSString *)path
         nativePath:(NSString *)nativePath hasAppGarden:(BOOL)hasAppGarden sizeFinder:(BTSizeFinder)finder
{
    self = [super init];
    if (self != nil) {
        NSString *language = [[[NSUserDefaults standardUserDefaults] stringArrayForKey:@"NSLanguages"] firstObject];
        _store = [store retain];
        _descriptions = [[BTProgramDescriptions alloc] initWithStore:store path:path
            language:[NSLocale canonicalLanguageIdentifierFromString:language ?: @"en"]];
        [_descriptions setDelegate:self];
        _sizes = [[BTSizeLookup alloc] initWithFinder:finder];
        [_sizes setDelegate:self];
        _nativePath = [nativePath copy];
        _hasAppGarden = hasAppGarden;
        _filterText = [@"" copy];
    }
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_descriptions setDelegate:nil];
    [_sizes setDelegate:nil];
    [_window setDelegate:nil];
    [_table setDelegate:nil];
    [_table setDataSource:nil];
    [_filterField setTarget:nil];
    [_window close];
    [_window release];
    [_filterEditor release];
    [_store release];
    [_descriptions release];
    [_sizes release];
    [_failedIdentifiers release];
    [_filter release];
    [_names release];
    [_natives release];
    [_nativePath release];
    [_shown release];
    [_filterText release];
    [_problem release];
    [super dealloc];
}

#pragma mark The window

- (NSTextField *)addLabelWithFrame:(NSRect)frame font:(NSFont *)font
{
    NSTextField *label = [[[NSTextField alloc] initWithFrame:frame] autorelease];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setFont:font];
    [[_window contentView] addSubview:label];
    return label;
}

/* Titles are longer in other languages than in English. */
- (NSButton *)addButtonWithTitle:(NSString *)title action:(SEL)action
{
    NSButton *button = [[[NSButton alloc] initWithFrame:NSZeroRect] autorelease];
    [button setTitle:title];
    [button setTarget:self];
    [button setAction:action];
    NSDictionary *attributes = [NSDictionary dictionaryWithObject:[button font] forKey:NSFontAttributeName];
    CGFloat width = ceil([title sizeWithAttributes:attributes].width) + 2 * METRICS_BUTTON_TITLE_MIN_MARGIN;
    [button setFrameSize:NSMakeSize(MAX(width, METRICS_BUTTON_MIN_WIDTH), METRICS_BUTTON_HEIGHT)];
    [[_window contentView] addSubview:button];
    return button;
}

- (void)makeButtonsInWidth:(CGFloat)width
{
    _installButton = [self addButtonWithTitle:NSLocalizedString(@"Install",
        @"Button: install the selected Windows program") action:@selector(install:)];
    CGFloat x = width - METRICS_CONTENT_SIDE_MARGIN - NSWidth([_installButton frame]);
    [_installButton setFrameOrigin:NSMakePoint(x, METRICS_CONTENT_BOTTOM_MARGIN)];
    [_installButton setAutoresizingMask:NSViewMinXMargin | NSViewMaxYMargin];
    [_installButton setKeyEquivalent:@"\r"];
    [_installButton setEnabled:NO];

    _openButton = [self addButtonWithTitle:NSLocalizedString(@"Open...",
        @"Button: choose an installer or a program file") action:@selector(openFile:)];
    x -= METRICS_BUTTON_HORIZ_INTERSPACE + NSWidth([_openButton frame]);
    [_openButton setFrameOrigin:NSMakePoint(x, METRICS_CONTENT_BOTTOM_MARGIN)];
    [_openButton setAutoresizingMask:NSViewMinXMargin | NSViewMaxYMargin];

    _retryButton = [self addButtonWithTitle:NSLocalizedString(@"Try Again",
        @"Button: get the list of Windows programs again") action:@selector(getNewestList:)];
    [_retryButton setFrameOrigin:NSMakePoint(METRICS_CONTENT_SIDE_MARGIN, METRICS_CONTENT_BOTTOM_MARGIN)];
    [_retryButton setAutoresizingMask:NSViewMaxXMargin | NSViewMaxYMargin];
    [_retryButton setHidden:YES];
}

- (NSScrollView *)makeListWithFrame:(NSRect)frame
{
    NSScrollView *scrollView = [[[NSScrollView alloc] initWithFrame:frame] autorelease];
    [scrollView setHasVerticalScroller:YES];
    [scrollView setHasHorizontalScroller:NO];
    [scrollView setBorderType:NSBezelBorder];
    [scrollView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

    BTListTable *table = [[[BTListTable alloc] initWithFrame:[[scrollView contentView] bounds]] autorelease];
    [table setFilterField:_filterField];
    _table = table;
    [_table setRowHeight:BTRowHeight];
    [_table setHeaderView:nil];
    [_table setAllowsMultipleSelection:NO];
    [_table setAllowsEmptySelection:YES];
    [_table setColumnAutoresizingStyle:NSTableViewUniformColumnAutoresizingStyle];
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:@"program"] autorelease];
    [column setEditable:NO];
    [column setResizingMask:NSTableColumnAutoresizingMask];
    [column setDataCell:[[[BWListCell alloc] initTextCell:@""] autorelease]];
    [_table addTableColumn:column];
    [_table setDataSource:self];
    [_table setDelegate:self];
    [_table setTarget:self];
    [_table setDoubleAction:@selector(rowDoubleClicked:)];
    [scrollView setDocumentView:_table];
    [_table sizeLastColumnToFit];
    [[_window contentView] addSubview:scrollView];
    return scrollView;
}

/* In the place of rows, when there are none to show. */
- (void)makeMessageInListFrame:(NSRect)list
{
    CGFloat width = NSWidth(list) - 2 * METRICS_CONTENT_SIDE_MARGIN;
    CGFloat height = BTMessageTitleHeight + METRICS_TITLE_MESSAGE_GAP + BTMessageTextHeight;
    CGFloat y = floor(NSMidY(list) - height / 2);
    NSUInteger mask = NSViewWidthSizable | NSViewMinYMargin | NSViewMaxYMargin;
    _messageText = [self addLabelWithFrame:
        NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y, width, BTMessageTextHeight) font:METRICS_FONT_SYSTEM_REGULAR_11];
    _messageTitle = [self addLabelWithFrame:
        NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y + BTMessageTextHeight + METRICS_TITLE_MESSAGE_GAP,
                   width, BTMessageTitleHeight) font:METRICS_FONT_SYSTEM_BOLD_13];
    for (NSTextField *label in [NSArray arrayWithObjects:_messageTitle, _messageText, nil]) {
        [label setAlignment:NSCenterTextAlignment];
        [label setAutoresizingMask:mask];
        [label setHidden:YES];
    }
    [[_messageText cell] setWraps:YES];
}

- (void)makeWindow
{
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, BTWindowWidth, BTWindowHeight)
                                          styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                  | NSMiniaturizableWindowMask | NSResizableWindowMask
                                            backing:NSBackingStoreBuffered
                                              defer:NO];
    [_window setReleasedWhenClosed:NO];
    [_window setTitle:NSLocalizedString(@"Windows Programs", @"Title of the window with the list of programs")];
    [_window setDelegate:self];
    NSView *content = [_window contentView];

    [self makeButtonsInWidth:BTWindowWidth];
    CGFloat y = METRICS_CONTENT_BOTTOM_MARGIN + METRICS_BUTTON_HEIGHT + METRICS_SPACE_12;

    _sizeLabel = [self addLabelWithFrame:
        NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y, BTWindowWidth - 2 * METRICS_CONTENT_SIDE_MARGIN, BTStatusHeight)
                                    font:METRICS_FONT_SYSTEM_REGULAR_11];
    [_sizeLabel setAutoresizingMask:NSViewWidthSizable | NSViewMaxYMargin];
    [[_sizeLabel cell] setLineBreakMode:NSLineBreakByTruncatingTail];
    y += BTStatusHeight;

    _spinner = [[[NSProgressIndicator alloc] initWithFrame:
        NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y, BTSpinnerSize, BTSpinnerSize)] autorelease];
    [_spinner setStyle:NSProgressIndicatorSpinningStyle];
    [_spinner setIndeterminate:YES];
    [_spinner setDisplayedWhenStopped:NO];
    [_spinner setHidden:YES];
    [content addSubview:_spinner];
    _statusLabel = [self addLabelWithFrame:
        NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y, BTWindowWidth - 2 * METRICS_CONTENT_SIDE_MARGIN, BTStatusHeight)
                                      font:METRICS_FONT_SYSTEM_REGULAR_11];
    [_statusLabel setAutoresizingMask:NSViewWidthSizable | NSViewMaxYMargin];
    [[_statusLabel cell] setLineBreakMode:NSLineBreakByTruncatingTail];
    y += BTStatusHeight + METRICS_SPACE_8;

    CGFloat top = BTWindowHeight - METRICS_CONTENT_TOP_MARGIN - METRICS_TEXT_INPUT_FIELD_HEIGHT;
    _filterField = BWFilterField(NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, top,
        BTWindowWidth - 2 * METRICS_CONTENT_SIDE_MARGIN, METRICS_TEXT_INPUT_FIELD_HEIGHT));
    [(id)_filterField setPlaceholderString:NSLocalizedString(@"Filter...", @"Placeholder of the filter field")];
    [_filterField setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    /* The button that empties the field sends the action only. */
    [_filterField setTarget:self];
    [_filterField setAction:@selector(filterChanged:)];
    [content addSubview:_filterField];
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self selector:@selector(filterChanged:)
                   name:NSControlTextDidChangeNotification object:_filterField];

    NSRect list = NSMakeRect(0, y, BTWindowWidth, top - METRICS_SPACE_8 - y);
    NSScrollView *scrollView = [self makeListWithFrame:list];
    [self makeMessageInListFrame:list];
    [[scrollView contentView] setPostsBoundsChangedNotifications:YES];
    [[scrollView contentView] setPostsFrameChangedNotifications:YES];
    [center addObserver:self selector:@selector(visibleRowsChanged:)
                   name:NSViewBoundsDidChangeNotification object:[scrollView contentView]];
    [center addObserver:self selector:@selector(visibleRowsChanged:)
                   name:NSViewFrameDidChangeNotification object:[scrollView contentView]];

    [_filterField setNextKeyView:_table];
    [_table setNextKeyView:_retryButton];
    [_retryButton setNextKeyView:_openButton];
    [_openButton setNextKeyView:_installButton];
    [_installButton setNextKeyView:_filterField];

    /* Room for all three buttons, and for the filter field to be of use. */
    CGFloat minWidth = 2 * METRICS_CONTENT_SIDE_MARGIN + 2 * METRICS_BUTTON_HORIZ_INTERSPACE
        + NSWidth([_retryButton frame]) + NSWidth([_openButton frame]) + NSWidth([_installButton frame]);
    [_window setContentMinSize:NSMakeSize(minWidth, BTWindowHeight - NSHeight(list) + BTListMinHeight)];
    [_window center];
    [_window setFrameAutosaveName:@"BottlerListWindow"];
}

- (void)showWindow
{
    BOOL isFirst = _window == nil;
    if (isFirst) {
        [self makeWindow];
    }
    [_window makeKeyAndOrderFront:nil];
    if (isFirst) {
        [_window makeFirstResponder:_filterField];
    }
    if (isFirst || _problem != nil) {
        [self getNewestList:nil];
    }
}

- (void)windowWillClose:(NSNotification *)notification
{
    (void)notification;
    [_descriptions wishForEntries:[NSArray array]];
    [_sizes wishForEntry:nil];
    [_delegate listControllerDidClose:self];
}

- (id)windowWillReturnFieldEditor:(NSWindow *)sender toObject:(id)object
{
    (void)sender;
    if (object != _filterField) {
        return nil;
    }
    if (_filterEditor == nil) {
        _filterEditor = [[BWFilterFieldEditor alloc] init];
        [_filterEditor setFilteredTable:_table];
    }
    return _filterEditor;
}

#pragma mark Getting the list

- (void)getNewestList:(id)sender
{
    (void)sender;
    if (_isLoading) {
        return;
    }
    _isLoading = YES;
    [_problem release];
    _problem = nil;
    [self showState];
    [NSThread detachNewThreadSelector:@selector(loadList:) toTarget:self
                           withObject:[NSNumber numberWithBool:_filter != nil]];
}

- (BTLoadedList *)readListWithError:(NSError **)error
{
    BTCatalog *catalog = [_store catalogWithError:error];
    if (catalog == nil) {
        return nil;
    }
    BTLoadedList *list = [[[BTLoadedList alloc] init] autorelease];
    list->_filter = [[BTListFilter alloc] initWithEntries:[catalog programs]];
    list->_names = [[BTListNames alloc] initWithEntries:[catalog programs]];
    list->_natives = _hasAppGarden ? [[BTNativePrograms alloc] initWithPath:_nativePath] : nil;
    return list;
}

/* Runs on a thread of its own: first what is there, then what is new. */
- (void)loadList:(NSNumber *)isShown
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    BOOL hasList = [isShown boolValue];
    if (!hasList && [_store catalogDate] != nil) {
        BTLoadedList *list = [self readListWithError:NULL];
        hasList = list != nil;
        if (hasList) {
            [self performSelectorOnMainThread:@selector(takeList:) withObject:list waitUntilDone:NO];
        }
    }
    NSDate *before = [_store catalogDate];
    NSError *error = nil;
    BOOL isRefreshed = [_store refreshWithError:&error];
    if (isRefreshed && (!hasList || ![[_store catalogDate] isEqual:before])) {
        BTLoadedList *list = [self readListWithError:&error];
        if (list != nil) {
            [self performSelectorOnMainThread:@selector(takeList:) withObject:list waitUntilDone:NO];
        }
        isRefreshed = list != nil;
    }
    [self performSelectorOnMainThread:@selector(loadDidEnd:) withObject:isRefreshed ? nil : error waitUntilDone:NO];
    [pool release];
}

- (void)takeList:(BTLoadedList *)list
{
    NSString *selected = [[[[self selectedEntry] identifier] retain] autorelease];
    [_filter release];
    _filter = [list->_filter retain];
    [_names release];
    _names = [list->_names retain];
    [_natives release];
    _natives = [list->_natives retain];
    [self showEntriesSelecting:selected];
}

- (void)loadDidEnd:(NSError *)problem
{
    _isLoading = NO;
    [_problem release];
    _problem = [problem retain];
    if (_problem == nil) {
        [_descriptions forgetFailures];
        [_sizes forgetSizes];
    }
    [self showState];
    [self visibleRowsChanged:nil];
}

#pragma mark Filtering

- (BTCatalogEntry *)selectedEntry
{
    NSInteger row = [_table selectedRow];
    return row >= 0 && row < (NSInteger)[_shown count] ? [_shown objectAtIndex:row] : nil;
}

- (void)filterChanged:(id)sender
{
    (void)sender;
    /* The action also comes when the arrow keys leave the field. */
    if ([[_filterField stringValue] isEqualToString:_filterText]) {
        return;
    }
    [_filterText release];
    _filterText = [[_filterField stringValue] copy];
    [self showEntriesSelecting:nil];
    if ([_filterText length] == 0) {
        [self performSelector:@selector(returnToFilterField) withObject:nil afterDelay:0];
    }
}

/* Escape and the button that empties the field end the editing after they
   said that the text changed, but the next text is for the field again. */
- (void)returnToFilterField
{
    if ([_window firstResponder] == _window) {
        [_window makeFirstResponder:_filterField];
    }
}

/* Selects the program with this identifier when it is there, else the first
   match.  Without a filter the first row means nothing, and Return must not
   install it. */
- (void)showEntriesSelecting:(NSString *)identifier
{
    [_shown release];
    _shown = [[_filter entriesMatchingText:_filterText] retain];
    [_table reloadData];
    NSUInteger row = identifier == nil ? NSNotFound
        : [_shown indexOfObjectPassingTest:^BOOL(BTCatalogEntry *entry, NSUInteger index, BOOL *stop) {
              (void)index;
              (void)stop;
              return [[entry identifier] isEqualToString:identifier];
          }];
    BOOL isFiltered = [[_filterText stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]] length] > 0;
    if (row == NSNotFound && isFiltered && [_shown count] > 0) {
        row = 0;
    }
    if (row == NSNotFound) {
        [_table deselectAll:nil];
    } else {
        [_table selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    }
    if ([_shown count] > 0) {
        [_table scrollRowToVisible:row == NSNotFound ? 0 : row];
    }
    [self showState];
    [self visibleRowsChanged:nil];
}

#pragma mark What the window says

- (NSString *)statusText
{
    if (_isLoading) {
        return _filter != nil ? NSLocalizedString(@"Updating the list...", @"Status below the list of programs")
            : NSLocalizedString(@"Getting the list...", @"Status below the list of programs, which is still empty");
    }
    if (_filter == nil) {
        return @"";
    }
    if (_problem != nil) {
        return NSLocalizedString(@"The list could not be updated.",
            @"Status below the list of programs, which is an older one");
    }
    BTCatalogEntry *entry = [self selectedEntry];
    NSString *native = entry != nil ? [_natives nameForRepositories:[_descriptions repositoriesForEntry:entry]] : nil;
    if (native != nil) {
        return [NSString stringWithFormat:NSLocalizedString(@"Also available without Windows: %@, in AppGarden.",
            @"Status below the list: the selected Windows program (its name follows) has a native version"), native];
    }
    if (entry != nil && [_failedIdentifiers containsObject:[entry identifier]]) {
        return NSLocalizedString(@"This program did not work in our test.", @"Status below the list of Windows programs");
    }
    return NSLocalizedString(@"These programs are not tested. Some may not work here.",
        @"Status below the list of Windows programs");
}

- (void)showMessageTitle:(NSString *)title text:(NSString *)text
{
    [_messageTitle setStringValue:title ?: @""];
    [_messageText setStringValue:text ?: @""];
    [_messageTitle setHidden:title == nil];
    [_messageText setHidden:title == nil];
    /* Stripes behind the message would read as empty rows. */
    [_table setUsesAlternatingRowBackgroundColors:title == nil];
}

- (void)showState
{
    if (_filter == nil && _isLoading && [_store catalogDate] == nil) {
        [self showMessageTitle:NSLocalizedString(@"Getting the list of Windows programs",
                                   @"Bold line in the empty list")
                          text:NSLocalizedString(@"This is only needed once and takes a moment.",
                                   @"Line below \"Getting the list of Windows programs\"")];
    } else if (_filter == nil && _problem != nil) {
        NSString *advice = [[_problem domain] isEqualToString:BTDownloadErrorDomain]
            ? NSLocalizedString(@"Check the network connection and try again.", @"The list could not be downloaded")
            : [_problem localizedDescription];
        [self showMessageTitle:NSLocalizedString(@"The list of Windows programs is not available",
                                   @"Bold line in the empty list")
                          text:[NSString stringWithFormat:@"%@\n%@", advice,
                                   NSLocalizedString(@"You can still open an installer you already have.",
                                       @"Line below the reason why the list could not be loaded")]];
    } else if (_filter != nil && [_shown count] == 0) {
        [self showMessageTitle:NSLocalizedString(@"No Matching Programs", @"Bold line in the empty list")
                          text:NSLocalizedString(@"Try fewer or other words, or open an installer you already have.",
                                   @"Line below \"No Matching Programs\"")];
    } else {
        [self showMessageTitle:nil text:nil];
    }

    NSRect frame = [_statusLabel frame];
    CGFloat x = METRICS_CONTENT_SIDE_MARGIN + (_isLoading ? BTSpinnerSize + METRICS_SPACE_8 : 0);
    [_statusLabel setFrame:NSMakeRect(x, NSMinY(frame), NSMaxX(frame) - x, NSHeight(frame))];
    [_statusLabel setStringValue:[self statusText]];
    [[_statusLabel superview] setNeedsDisplayInRect:NSUnionRect(frame, [_statusLabel frame])];
    [_spinner setHidden:!_isLoading];
    if (_isLoading) {
        [_spinner startAnimation:nil];
    } else {
        [_spinner stopAnimation:nil];
    }
    [_retryButton setHidden:_isLoading || _problem == nil];
    [_messageText setToolTip:[_problem localizedDescription]];
    [_statusLabel setToolTip:[_problem localizedDescription]];
    [_installButton setEnabled:[self selectedEntry] != nil];
    [_sizeLabel setStringValue:[[_sizes sizeForEntry:[self selectedEntry]] text] ?: @""];
}

#pragma mark Descriptions

- (void)visibleRowsChanged:(NSNotification *)notification
{
    (void)notification;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(wishForVisibleRows) object:nil];
    [self performSelector:@selector(wishForVisibleRows) withObject:nil afterDelay:BTRestTime];
}

- (void)wishForVisibleRows
{
    if (![_window isVisible]) {
        return;
    }
    NSMutableArray *wishes = [NSMutableArray array];
    BTCatalogEntry *selected = [self selectedEntry];
    if (selected != nil) {
        [wishes addObject:selected];
    }
    NSRange rows = [_table rowsInRect:[_table visibleRect]];
    for (NSUInteger row = rows.location; row < NSMaxRange(rows) && row < [_shown count]; row++) {
        [wishes addObject:[_shown objectAtIndex:row]];
    }
    [_descriptions wishForEntries:wishes];
    [_sizes wishForEntry:selected];
}

- (void)sizeLookupDidFindSize:(BTSizeLookup *)lookup
{
    (void)lookup;
    [self showState];
}

- (void)forgetSizes
{
    [_sizes forgetSizes];
    [self showState];
    [self visibleRowsChanged:nil];
}

- (void)programDescriptions:(BTProgramDescriptions *)descriptions didGetEntry:(BTCatalogEntry *)entry
{
    (void)descriptions;
    NSRange rows = [_table rowsInRect:[_table visibleRect]];
    for (NSUInteger row = rows.location; row < NSMaxRange(rows) && row < [_shown count]; row++) {
        if ([[[_shown objectAtIndex:row] identifier] isEqualToString:[entry identifier]]) {
            [_table setNeedsDisplayInRect:[_table rectOfRow:row]];
        }
    }
    if ([[[self selectedEntry] identifier] isEqualToString:[entry identifier]]) {
        [self showState];
    }
}

#pragma mark The table

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    (void)tableView;
    return [_shown count];
}

- (id)tableView:(NSTableView *)tableView objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    (void)tableView;
    (void)column;
    if (row < 0 || row >= (NSInteger)[_shown count]) {
        return nil;
    }
    BTCatalogEntry *entry = [_shown objectAtIndex:row];
    NSString *description = [_descriptions descriptionForEntry:entry];
    return [[[BTListRow alloc] initWithName:[_names nameForEntry:entry]
                                       desc:description ?: [BTListNames hintForEntry:entry]] autorelease];
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
    (void)notification;
    [self showState];
    [self visibleRowsChanged:nil];
}

#pragma mark Actions

- (void)rowDoubleClicked:(id)sender
{
    (void)sender;
    /* A double-click below the last row means no program. */
    if ([_table clickedRow] >= 0) {
        [self install:nil];
    }
}

- (void)install:(id)sender
{
    (void)sender;
    BTCatalogEntry *entry = [self selectedEntry];
    if (entry != nil) {
        [_delegate listController:self install:[[entry retain] autorelease]];
    }
}

- (void)openFile:(id)sender
{
    (void)sender;
    [_delegate listControllerOpenFile:self];
}

@end
