/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import "UGPaneController.h"
#import "UGPaneViewState.h"
#import "UGDirectory.h"
#import "UGDirectoryService.h"
#import "UGAccountRules.h"
#import "UGControls.h"
#import "UGPanels.h"
#import "AppearanceMetrics.h"

/* System Preferences shows every pane in the same fixed area; the view is
   built at that size and re-laid out to whatever the host really gives. */
static const CGFloat kPaneWidth = 640.0;
static const CGFloat kPaneHeight = 440.0;

static const CGFloat kListWidth = 190.0;
static const CGFloat kMiniButtonWidth = 28.0;
static const CGFloat kLockSize = 24.0;
static const CGFloat kBoxTitleInset = 14.0;
static const CGFloat kTitleHeight = 22.0;
static const CGFloat kSubtitleHeight = 16.0;
static const CGFloat kValueHeight = 17.0;
static const CGFloat kNoteHeight = 14.0;
static const CGFloat kStatusHeight = 28.0;

#pragma mark - Views

/* The list's rows: section headers in small gray capitals' place, accounts
   and groups with their role or size on the right. */
@interface UGListCell : NSTextFieldCell
@property (nonatomic) BOOL isHeader;
@property (nonatomic, copy) NSString *detail;
@end

@implementation UGListCell

- (id)copyWithZone:(NSZone *)zone
{
    UGListCell *copy = [super copyWithZone:zone];
    copy->_detail = [_detail copy];
    return copy;
}

- (void)drawInteriorWithFrame:(NSRect)frame inView:(NSView *)view
{
    NSString *title = [self stringValue];
    BOOL selected = [self isHighlighted];
    NSDictionary *titleAttrs = @{
        NSFontAttributeName: _isHeader ? METRICS_FONT_SYSTEM_BOLD_11 : METRICS_FONT_SYSTEM_REGULAR_13,
        NSForegroundColorAttributeName: _isHeader ? [NSColor disabledControlTextColor]
            : (selected ? [NSColor selectedControlTextColor] : [NSColor controlTextColor])
    };
    NSDictionary *detailAttrs = @{
        NSFontAttributeName: METRICS_FONT_SYSTEM_REGULAR_11,
        NSForegroundColorAttributeName: selected ? [NSColor selectedControlTextColor]
                                                 : [NSColor disabledControlTextColor]
    };
    CGFloat inset = _isHeader ? 4.0 : 12.0;
    NSSize detailSize = _detail ? [_detail sizeWithAttributes:detailAttrs] : NSZeroSize;
    if (_detail != nil) {
        NSRect r = NSMakeRect(NSMaxX(frame) - detailSize.width - 4.0,
                              NSMidY(frame) - floor(detailSize.height / 2), detailSize.width, detailSize.height);
        [_detail drawInRect:r withAttributes:detailAttrs];
    }
    NSSize titleSize = [title sizeWithAttributes:titleAttrs];
    CGFloat maxTitle = NSWidth(frame) - inset - (detailSize.width > 0 ? detailSize.width + 12.0 : 4.0);
    NSRect r = NSMakeRect(NSMinX(frame) + inset, NSMidY(frame) - floor(titleSize.height / 2),
                          MAX(0.0, maxTitle), titleSize.height);
    [title drawInRect:r withAttributes:titleAttrs];
}

@end

@interface UGPaneMainView : NSView
@property (nonatomic, weak) UGPaneController *layoutOwner;
@end

@implementation UGPaneMainView

- (void)setFrameSize:(NSSize)size
{
    [super setFrameSize:size];
    [self.layoutOwner relayoutSubviewsForSize:size];
}

- (void)setFrame:(NSRect)frame
{
    [super setFrame:frame];
    [self.layoutOwner relayoutSubviewsForSize:frame.size];
}

- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    if ([self window] && [self superview]) {
        /* The host may not size the installed view to its content area,
           and the box content view comes out a few pixels too wide. */
        [self setFrame:[[self superview] bounds]];
    }
}

@end

/* A padlock drawn here rather than taken from any artwork: a rounded body
   and a shackle that is either seated or lifted and swung open. */
static NSImage *UGLockImage(BOOL open)
{
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(kLockSize, kLockSize)];
    [image lockFocus];
    NSColor *ink = [NSColor colorWithCalibratedWhite:0.25 alpha:1.0];
    NSRect body = NSMakeRect(5.0, 2.0, 14.0, 11.0);
    NSBezierPath *shackle = [NSBezierPath bezierPath];
    CGFloat left = open ? 12.0 : 7.5;
    CGFloat lift = open ? 3.0 : 0.0;
    [shackle moveToPoint:NSMakePoint(left, 13.0 + (open ? lift : 0.0))];
    [shackle lineToPoint:NSMakePoint(left, 17.0 + lift)];
    [shackle appendBezierPathWithArcWithCenter:NSMakePoint(left + 4.5, 17.0 + lift)
                                        radius:4.5 startAngle:180.0 endAngle:0.0 clockwise:YES];
    [shackle lineToPoint:NSMakePoint(left + 9.0, open ? 17.0 + lift : 13.0)];
    [shackle setLineWidth:2.0];
    [ink setStroke];
    [shackle stroke];
    [[NSBezierPath bezierPathWithRoundedRect:body xRadius:2.0 yRadius:2.0] fill];
    [image unlockFocus];
    return image;
}

#pragma mark - Controller

@implementation UGPaneController
{
    UGDirectoryService *_service;
    UGDirectory *_directory;
    NSString *_directoryError;
    UGSelection *_selection;
    BOOL _unlocked;
    BOOL _busy;
    NSString *_message;
    BOOL _messageIsError;
    UGPaneViewState *_state;
    BOOL _choosingProgrammatically;

    UGPaneMainView *_mainView;
    NSScrollView *_listScroll;
    NSTableView *_listTable;
    NSButton *_addButton;
    NSButton *_removeButton;
    NSButton *_lockButton;
    NSTextField *_lockLabel;
    NSTextField *_statusLabel;
    NSImage *_closedLock;
    NSImage *_openLock;

    NSTextField *_titleLabel;
    NSTextField *_subtitleLabel;

    NSBox *_accountBox;
    NSTextField *_realNameLabel;
    NSTextField *_realNameField;
    NSTextField *_userNameLabel;
    NSTextField *_userNameValue;
    NSTextField *_passwordLabel;
    NSTextField *_passwordValue;
    NSButton *_setPasswordButton;
    NSButton *_clearPasswordButton;
    NSButton *_adminCheckbox;
    NSTextField *_adminNote;

    NSBox *_checkBox;               /* the account's groups or the group's members */
    NSScrollView *_checkScroll;
    NSTableView *_checkTable;

    NSBox *_loginBox;
    NSTextField *_autoLoginLabel;
    NSTextField *_noPasswordLabel;
}

- (instancetype)init
{
    if ((self = [super init])) {
        _service = [[UGDirectoryService alloc] initWithRequesterName:UGLocalized(@"Users")];
    }
    return self;
}

#pragma mark Building

- (NSScrollView *)makeTable:(NSTableView * __strong *)tableOut cell:(NSCell *)cell
{
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    [scroll setBorderType:NSBezelBorder];
    [scroll setHasVerticalScroller:YES];
    [scroll setHasHorizontalScroller:NO];
    [scroll setAutohidesScrollers:YES];
    NSTableView *table = [[NSTableView alloc] initWithFrame:[[scroll contentView] bounds]];
    [table setHeaderView:nil];
    [table setCornerView:nil];
    [table setAllowsMultipleSelection:NO];
    /* An empty selection must be allowed, or reloadData selects the last
       row by itself; the render pass owns the selection instead. */
    [table setAllowsEmptySelection:YES];
    NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:@"main"];
    [column setDataCell:cell];
    [column setEditable:[cell isKindOfClass:[NSButtonCell class]]];
    [column setResizingMask:NSTableColumnAutoresizingMask];
    [table addTableColumn:column];
    [table setColumnAutoresizingStyle:NSTableViewUniformColumnAutoresizingStyle];
    [table setDataSource:self];
    [table setDelegate:self];
    [scroll setDocumentView:table];
    *tableOut = table;
    return scroll;
}

- (NSView *)createMainView
{
    _mainView = [[UGPaneMainView alloc] initWithFrame:NSMakeRect(0, 0, kPaneWidth, kPaneHeight)];
    [_mainView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

    _listScroll = [self makeTable:&_listTable cell:[[UGListCell alloc] initTextCell:@""]];
    _addButton = [[NSButton alloc] initWithFrame:NSZeroRect];
    _removeButton = [[NSButton alloc] initWithFrame:NSZeroRect];
    for (NSButton *b in @[ _addButton, _removeButton ]) {
        [b setBezelStyle:NSRegularSquareBezelStyle];
        [b setTarget:self];
    }
    [_addButton setTitle:@"+"];
    [_addButton setAction:@selector(add:)];
    [_addButton setToolTip:UGLocalized(@"Add an account or group")];
    [_removeButton setTitle:@"-"];
    [_removeButton setAction:@selector(remove:)];
    [_removeButton setToolTip:UGLocalized(@"Delete the selected account or group")];

    _closedLock = UGLockImage(NO);
    _openLock = UGLockImage(YES);
    _lockButton = [[NSButton alloc] initWithFrame:NSZeroRect];
    [_lockButton setBordered:NO];
    [_lockButton setTitle:@""];
    [_lockButton setImagePosition:NSImageOnly];
    [_lockButton setTarget:self];
    [_lockButton setAction:@selector(toggleLock:)];
    _lockLabel = UGMakeWrappingLabel(METRICS_FONT_SYSTEM_REGULAR_11);
    _statusLabel = UGMakeWrappingLabel(METRICS_FONT_SYSTEM_REGULAR_11);

    _titleLabel = UGMakeLabel(@"", NSLeftTextAlignment);
    [_titleLabel setFont:[NSFont boldSystemFontOfSize:16]];
    _subtitleLabel = UGMakeLabel(@"", NSLeftTextAlignment);
    [_subtitleLabel setFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [_subtitleLabel setTextColor:[NSColor disabledControlTextColor]];

    _accountBox = UGMakeBox(UGLocalized(@"Account"));
    _realNameLabel = UGMakeLabel(UGLocalized(@"Full name:"), NSRightTextAlignment);
    _realNameField = [[NSTextField alloc] initWithFrame:NSZeroRect];
    [_realNameField setTarget:self];
    [_realNameField setAction:@selector(commitRealName:)];
    [_realNameField setDelegate:self];
    _userNameLabel = UGMakeLabel(UGLocalized(@"User name:"), NSRightTextAlignment);
    _userNameValue = UGMakeLabel(@"", NSLeftTextAlignment);
    [_userNameValue setSelectable:YES];
    _passwordLabel = UGMakeLabel(UGLocalized(@"Password:"), NSRightTextAlignment);
    _passwordValue = UGMakeLabel(@"", NSLeftTextAlignment);
    [_passwordValue setFont:METRICS_FONT_SYSTEM_REGULAR_11];
    _setPasswordButton = UGMakeButton(UGLocalized(@"Change Password..."), self, @selector(setPassword:));
    _clearPasswordButton = UGMakeButton(UGLocalized(@"Clear Password..."), self, @selector(clearPassword:));
    _adminCheckbox = UGMakeCheckbox(UGLocalized(@"Allow this account to administer the computer"),
                                    self, @selector(toggleAdministrator:));
    _adminNote = UGMakeWrappingLabel(METRICS_FONT_SYSTEM_REGULAR_11);
    [_adminNote setTextColor:[NSColor disabledControlTextColor]];
    for (NSView *v in @[ _realNameLabel, _realNameField, _userNameLabel, _userNameValue, _passwordLabel,
                         _passwordValue, _setPasswordButton, _clearPasswordButton, _adminCheckbox, _adminNote ]) {
        [[_accountBox contentView] addSubview:v];
    }

    NSButtonCell *check = [[NSButtonCell alloc] init];
    [check setButtonType:NSSwitchButton];
    _checkBox = UGMakeBox(@"");
    _checkScroll = [self makeTable:&_checkTable cell:check];
    [[_checkBox contentView] addSubview:_checkScroll];

    _loginBox = UGMakeBox(UGLocalized(@"Logging In"));
    _autoLoginLabel = UGMakeWrappingLabel(METRICS_FONT_SYSTEM_REGULAR_13);
    _noPasswordLabel = UGMakeWrappingLabel(METRICS_FONT_SYSTEM_REGULAR_13);
    [[_loginBox contentView] addSubview:_autoLoginLabel];
    [[_loginBox contentView] addSubview:_noPasswordLabel];

    for (NSView *v in @[ _listScroll, _addButton, _removeButton, _lockButton, _lockLabel, _statusLabel,
                         _titleLabel, _subtitleLabel, _accountBox, _checkBox, _loginBox ]) {
        [_mainView addSubview:v];
    }
    _mainView.layoutOwner = self;
    [self reloadDirectory];
    [self relayoutSubviewsForSize:[_mainView bounds].size];
    return _mainView;
}

#pragma mark Layout

static CGFloat AccountBoxHeight(void)
{
    return kBoxTitleInset + METRICS_SPACE_16
        + METRICS_TEXT_INPUT_FIELD_HEIGHT + METRICS_SPACE_8      /* full name */
        + kValueHeight + 6.0                                     /* user name */
        + kValueHeight + 6.0                                     /* password state */
        + METRICS_BUTTON_HEIGHT + METRICS_SPACE_12               /* password buttons */
        + METRICS_RADIO_BUTTON_SIZE + 2.0 + kNoteHeight          /* administrator */
        + METRICS_SPACE_16;
}

- (void)relayoutSubviewsForSize:(NSSize)size
{
    if (_statusLabel == nil) {
        return;
    }
    const CGFloat margin = METRICS_CONTENT_SIDE_MARGIN;
    const CGFloat W = size.width, H = size.height;
    const CGFloat buttonH = METRICS_BUTTON_HEIGHT;

    /* Bottom: the lock across the pane, the +/- row above it. */
    CGFloat lockY = METRICS_SPACE_12;
    [_lockButton setFrame:NSMakeRect(margin, lockY, kLockSize, kLockSize)];
    CGFloat lockLabelX = margin + kLockSize + METRICS_SPACE_8;
    [_lockLabel setFrame:NSMakeRect(lockLabelX, lockY + 4.0, W - margin - lockLabelX, kLockSize - 4.0)];
    CGFloat buttonsY = lockY + kLockSize + METRICS_SPACE_12;

    /* Left column: the list fills the height above its +/- row. */
    CGFloat listTop = H - METRICS_CONTENT_TOP_MARGIN;
    CGFloat listBottom = buttonsY + buttonH;
    [_listScroll setFrame:NSMakeRect(margin, listBottom, kListWidth, listTop - listBottom)];
    [_addButton setFrame:NSMakeRect(margin, buttonsY, kMiniButtonWidth, buttonH)];
    /* -1: the two 1 px outlines coincide instead of forming a double line. */
    [_removeButton setFrame:NSMakeRect(margin + kMiniButtonWidth - 1, buttonsY, kMiniButtonWidth, buttonH)];

    /* Right column, top down: title, subtitle, the boxes; the status line
       sits level with the +/- row. */
    CGFloat rx = margin + kListWidth + METRICS_SPACE_16;
    CGFloat rw = W - margin - rx;
    [_statusLabel setFrame:NSMakeRect(rx, buttonsY - 4.0, rw, kStatusHeight)];
    CGFloat y = listTop - kTitleHeight;
    [_titleLabel setFrame:NSMakeRect(rx, y, rw, kTitleHeight)];
    y -= kSubtitleHeight;
    [_subtitleLabel setFrame:NSMakeRect(rx, y, rw, kSubtitleHeight)];
    CGFloat boxesTop = y - METRICS_SPACE_8;
    CGFloat boxesBottom = buttonsY + kStatusHeight + METRICS_SPACE_8;

    CGFloat accountH = AccountBoxHeight();
    [_accountBox setFrame:NSMakeRect(rx, boxesTop - accountH, rw, accountH)];
    [self layoutAccountBox];

    /* The check list is the one flexible box: under the account box for
       an account, right under the title for a group. */
    CGFloat checkTop = (_state.detailKind == UGItemUser) ? boxesTop - accountH - METRICS_SPACE_12 : boxesTop;
    [_checkBox setFrame:NSMakeRect(rx, boxesBottom, rw, MAX(0.0, checkTop - boxesBottom))];
    NSSize checkContent = [[_checkBox contentView] bounds].size;
    [_checkScroll setFrame:NSMakeRect(METRICS_SPACE_8, METRICS_SPACE_8, MAX(0.0, checkContent.width - 16.0),
                                      MAX(0.0, checkContent.height - 16.0))];
    [self fitColumn:_checkTable inScroll:_checkScroll];

    CGFloat loginH = kBoxTitleInset + METRICS_SPACE_16 + 3 * kValueHeight + METRICS_SPACE_12
        + 3 * kValueHeight + METRICS_SPACE_16;
    [_loginBox setFrame:NSMakeRect(rx, boxesTop - loginH, rw, loginH)];
    NSSize loginContent = [[_loginBox contentView] bounds].size;
    CGFloat lw = loginContent.width - 2 * METRICS_SPACE_16;
    CGFloat ly = loginContent.height - METRICS_SPACE_16 - 3 * kValueHeight;
    [_autoLoginLabel setFrame:NSMakeRect(METRICS_SPACE_16, ly, lw, 3 * kValueHeight)];
    ly -= METRICS_SPACE_12 + 3 * kValueHeight;
    [_noPasswordLabel setFrame:NSMakeRect(METRICS_SPACE_16, ly, lw, 3 * kValueHeight)];

    [self fitColumn:_listTable inScroll:_listScroll];
}

- (void)layoutAccountBox
{
    NSSize content = [[_accountBox contentView] bounds].size;
    const CGFloat inset = METRICS_SPACE_16;
    const CGFloat rowH = METRICS_TEXT_INPUT_FIELD_HEIGHT;
    CGFloat labelW = UGWidestLabel(@[ _realNameLabel, _userNameLabel, _passwordLabel ]);
    CGFloat fieldX = inset + labelW + METRICS_SPACE_8;
    CGFloat fieldW = MAX(40.0, content.width - fieldX - inset);

    CGFloat y = content.height - inset - rowH;
    UGPlaceLabel(_realNameLabel, inset, y, labelW);
    [_realNameField setFrame:NSMakeRect(fieldX, y, fieldW, rowH)];
    y -= METRICS_SPACE_8 + kValueHeight;
    [_userNameLabel setFrame:NSMakeRect(inset, y, labelW, kValueHeight)];
    [_userNameValue setFrame:NSMakeRect(fieldX, y, fieldW, kValueHeight)];
    y -= 6.0 + kValueHeight;
    [_passwordLabel setFrame:NSMakeRect(inset, y, labelW, kValueHeight)];
    [_passwordValue setFrame:NSMakeRect(fieldX, y, fieldW, kValueHeight)];
    y -= 6.0 + METRICS_BUTTON_HEIGHT;
    [_setPasswordButton sizeToFit];
    [_clearPasswordButton sizeToFit];
    CGFloat setW = MAX(NSWidth([_setPasswordButton frame]), METRICS_BUTTON_MIN_WIDTH);
    CGFloat clearW = MAX(NSWidth([_clearPasswordButton frame]), METRICS_BUTTON_MIN_WIDTH);
    /* Longer translations do not fit beside the labels: start the buttons
       at the box's edge then. */
    CGFloat bx = fieldX + setW + METRICS_SPACE_8 + clearW <= content.width - inset ? fieldX : inset;
    [_setPasswordButton setFrame:NSMakeRect(bx, y, setW, METRICS_BUTTON_HEIGHT)];
    [_clearPasswordButton setFrame:NSMakeRect(bx + setW + METRICS_SPACE_8, y, clearW, METRICS_BUTTON_HEIGHT)];
    y -= METRICS_SPACE_12 + METRICS_RADIO_BUTTON_SIZE;
    [_adminCheckbox setFrame:NSMakeRect(inset, y, content.width - 2 * inset, METRICS_RADIO_BUTTON_SIZE)];
    y -= 2.0 + kNoteHeight;
    /* Under the checkbox's title, not its box. */
    [_adminNote setFrame:NSMakeRect(inset + 20.0, y, content.width - 2 * inset - 20.0, kNoteHeight)];
}

/* The single column follows the scroll view, so a list never needs a
   horizontal scroller. Also after every reload: whether the vertical
   scroller shows depends on the row count. */
- (void)fitColumn:(NSTableView *)table inScroll:(NSScrollView *)scroll
{
    NSTableColumn *column = [[table tableColumns] objectAtIndex:0];
    CGFloat clipWidth = NSWidth([[scroll contentView] bounds]);
    [table tile];
    CGFloat width = [column width] + clipWidth - NSWidth([table frame]);
    [column setWidth:MAX(20.0, floor(width))];
    [table tile];
}

#pragma mark Rendering

- (void)reloadDirectory
{
    NSString *error = nil;
    _directory = [_service readDirectory:&error];
    _directoryError = error;
    [self render];
}

- (void)render
{
    if (_mainView == nil) {
        return;
    }
    UGPaneInput *input = [[UGPaneInput alloc] init];
    input.directory = _directory;
    input.directoryError = _directoryError;
    input.selection = _selection;
    input.currentUserName = NSUserName();
    input.unlocked = _unlocked;
    input.busy = _busy;
    input.autoLoginUserName = _directory ? [_service automaticLoginUser] : nil;
    __weak UGDirectoryService *service = _service;
    input.systemGroupsOfUser = ^NSArray *(NSString *name) { return [service systemGroupsOfUser:name]; };
    input.message = _message;
    input.messageIsError = _messageIsError;
    UGItemKind previousKind = _state.detailKind;
    _state = [UGPaneViewState viewStateWithInput:input];
    _selection = _state.selection;
    UGPaneViewState *s = _state;

    [_lockButton setImage:s.unlocked ? _openLock : _closedLock];
    [_lockButton setEnabled:s.canToggleLock];
    [_lockLabel setStringValue:s.lockText];
    [_addButton setEnabled:s.canAdd];
    [_removeButton setEnabled:s.canRemove];
    [_statusLabel setStringValue:s.statusText ?: @""];
    [_statusLabel setTextColor:s.statusIsError ? [NSColor redColor] : [NSColor controlTextColor]];

    BOOL user = s.detailKind == UGItemUser;
    BOOL group = s.detailKind == UGItemGroup;
    BOOL login = s.detailKind == UGItemLoginOptions;
    [_accountBox setHidden:!user];
    [_checkBox setHidden:!(user || group)];
    [_loginBox setHidden:!login];
    [_titleLabel setHidden:s.detailKind == UGItemNone];
    [_subtitleLabel setHidden:s.detailKind == UGItemNone];

    if (user) {
        [_titleLabel setStringValue:s.userTitle];
        [_subtitleLabel setStringValue:s.userSubtitle];
        /* Typing in the field must not be overwritten by a render. */
        if ([[_mainView window] firstResponder] != [_realNameField currentEditor]
            || ![[_realNameField stringValue] isEqualToString:s.realName]) {
            [_realNameField setStringValue:s.realName];
        }
        [_realNameField setEditable:s.canEditRealName];
        [_realNameField setEnabled:s.canEditRealName];
        [_userNameValue setStringValue:s.userName];
        [_passwordValue setStringValue:s.passwordText];
        [_setPasswordButton setTitle:s.setPasswordTitle];
        /* "Set" and "Change" differ in width. */
        [self layoutAccountBox];
        [_setPasswordButton setEnabled:s.canSetPassword];
        [_clearPasswordButton setEnabled:s.canClearPassword];
        [_adminCheckbox setState:s.isAdministrator ? NSOnState : NSOffState];
        [_adminCheckbox setEnabled:s.canChangeAdministrator];
        [_adminNote setStringValue:s.administratorNote ?: @""];
        [_checkBox setTitle:UGLocalized(@"Member of Groups")];
    } else if (group) {
        [_titleLabel setStringValue:s.groupTitle];
        [_subtitleLabel setStringValue:s.groupSubtitle];
        [_checkBox setTitle:UGLocalized(@"Members")];
    } else if (login) {
        [_titleLabel setStringValue:UGLocalized(@"Login Options")];
        [_subtitleLabel setStringValue:@""];
        [_autoLoginLabel setStringValue:s.autoLoginText];
        [_noPasswordLabel setStringValue:s.noPasswordText];
    }

    if (previousKind != s.detailKind) {
        [self relayoutSubviewsForSize:[_mainView bounds].size];
    }
    [_listTable reloadData];
    [_checkTable reloadData];
    [self fitColumn:_listTable inScroll:_listScroll];
    [self fitColumn:_checkTable inScroll:_checkScroll];
    [self assertSelection];
    /* A selection set before the table's first draw is dropped. */
    [self performSelector:@selector(assertSelection) withObject:nil afterDelay:0];
    [_mainView setNeedsDisplay:YES];
}

- (void)assertSelection
{
    _choosingProgrammatically = YES;
    if (_state.selectedRow >= 0 && _state.selectedRow < [_listTable numberOfRows]) {
        [_listTable selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)_state.selectedRow]
                byExtendingSelection:NO];
        [_listTable scrollRowToVisible:_state.selectedRow];
    } else {
        [_listTable deselectAll:nil];
    }
    [_checkTable deselectAll:nil];
    _choosingProgrammatically = NO;
}

- (NSArray *)checkRows
{
    return _state.detailKind == UGItemUser ? _state.membershipRows : _state.memberRows;
}

#pragma mark Table data

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
    return (NSInteger)[(table == _listTable ? _state.rows : [self checkRows]) count];
}

- (id)tableView:(NSTableView *)table objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    if (table == _listTable) {
        return [(UGListRow *)[_state.rows objectAtIndex:(NSUInteger)row] title];
    }
    return @([(UGCheckRow *)[[self checkRows] objectAtIndex:(NSUInteger)row] checked] ? NSOnState : NSOffState);
}

- (void)tableView:(NSTableView *)table willDisplayCell:(id)cell forTableColumn:(NSTableColumn *)column
              row:(NSInteger)row
{
    if (table == _listTable) {
        UGListRow *r = [_state.rows objectAtIndex:(NSUInteger)row];
        [(UGListCell *)cell setIsHeader:r.isHeader];
        [(UGListCell *)cell setDetail:r.detail];
    } else {
        UGCheckRow *r = [[self checkRows] objectAtIndex:(NSUInteger)row];
        [cell setTitle:r.title];
        [cell setEnabled:r.enabled];
    }
}

- (BOOL)tableView:(NSTableView *)table shouldSelectRow:(NSInteger)row
{
    if (table == _listTable) {
        return ![(UGListRow *)[_state.rows objectAtIndex:(NSUInteger)row] isHeader];
    }
    return NO;
}

- (BOOL)tableView:(NSTableView *)table shouldEditTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    return table == _checkTable && [(UGCheckRow *)[[self checkRows] objectAtIndex:(NSUInteger)row] enabled];
}

- (void)tableViewSelectionDidChange:(NSNotification *)note
{
    if ([note object] != _listTable || _choosingProgrammatically) {
        return;
    }
    NSInteger row = [_listTable selectedRow];
    if (row < 0) {
        return;
    }
    [self commitRealName:nil];
    _selection = [(UGListRow *)[_state.rows objectAtIndex:(NSUInteger)row] item];
    _message = nil;
    [self render];
}

- (void)tableView:(NSTableView *)table setObjectValue:(id)value forTableColumn:(NSTableColumn *)column
              row:(NSInteger)row
{
    if (table != _checkTable) {
        return;
    }
    UGCheckRow *r = [[self checkRows] objectAtIndex:(NSUInteger)row];
    if (!r.enabled) {
        return;
    }
    BOOL join = !r.checked;
    NSString *user = _state.detailKind == UGItemUser ? _state.userName : r.name;
    NSString *group = _state.detailKind == UGItemUser ? r.name : _state.groupTitle;
    [self runCommands:@[ join ? [UGDirectoryCommands addMember:user toGroup:group]
                              : [UGDirectoryCommands removeMember:user fromGroup:group] ]
                input:nil
               select:_selection];
}

#pragma mark Changes

/* Runs dscli for each argument list in turn, stops at the first failure,
   then reads the accounts again and selects select. */
- (void)runCommands:(NSArray *)commands input:(NSArray *)inputs select:(UGSelection *)select
{
    if ([commands count] == 0) {
        _busy = NO;
        _selection = select;
        [self reloadDirectory];
        return;
    }
    _busy = YES;
    _message = nil;
    _messageIsError = NO;
    [self render];
    id input = [inputs count] > 0 ? [inputs objectAtIndex:0] : nil;
    NSArray *restInputs = [inputs count] > 1 ? [inputs subarrayWithRange:NSMakeRange(1, [inputs count] - 1)] : nil;
    NSArray *rest = [commands subarrayWithRange:NSMakeRange(1, [commands count] - 1)];
    __weak UGPaneController *weakSelf = self;
    [_service runDirectoryTool:[commands objectAtIndex:0]
                         input:(input == [NSNull null] ? nil : input)
                    completion:^(NSString *error) {
        UGPaneController *strongSelf = weakSelf;
        if (strongSelf == nil) {
            return;
        }
        if (error != nil) {
            strongSelf->_busy = NO;
            strongSelf->_message = error;
            strongSelf->_messageIsError = YES;
            [strongSelf reloadDirectory];
            return;
        }
        [strongSelf runCommands:rest input:restInputs select:select];
    }];
}

- (void)toggleLock:(id)sender
{
    if (_unlocked) {
        [_service lock];
        _unlocked = NO;
        _message = nil;
        [self render];
        return;
    }
    _busy = YES;
    _message = nil;
    [self render];
    __weak UGPaneController *weakSelf = self;
    [_service unlock:^(NSString *error) {
        UGPaneController *strongSelf = weakSelf;
        if (strongSelf == nil) {
            return;
        }
        strongSelf->_busy = NO;
        strongSelf->_unlocked = (error == nil);
        strongSelf->_message = error;
        strongSelf->_messageIsError = (error != nil);
        [strongSelf reloadDirectory];
    }];
}

- (void)add:(id)sender
{
    __weak UGDirectoryService *service = _service;
    UGNewAccountPanel *panel = [[UGNewAccountPanel alloc]
        initWithDirectory:_directory
            systemHasName:^BOOL(NSString *name) { return [service systemHasName:name]; }];
    if (![panel runModal]) {
        return;
    }
    if (panel.kind == UGNewGroup) {
        [self runCommands:@[ [UGDirectoryCommands addGroup:panel.name] ]
                    input:nil
                   select:[UGSelection groupNamed:panel.name]];
        return;
    }
    /* A new account has no password at all until one of these runs. */
    NSArray *passwordStep = panel.password != nil
        ? [UGDirectoryCommands setPasswordOfUser:panel.name]
        : [UGDirectoryCommands clearPasswordOfUser:panel.name];
    [self runCommands:@[ [UGDirectoryCommands addUser:panel.name
                                             realName:panel.realName
                                        administrator:panel.kind == UGNewAdministrator],
                         passwordStep ]
                input:@[ [NSNull null], panel.password ?: [NSNull null] ]
               select:[UGSelection userNamed:panel.name]];
}

- (void)remove:(id)sender
{
    if (_state.detailKind == UGItemGroup) {
        NSString *name = _state.groupTitle;
        NSInteger answer = NSRunAlertPanel(
            [NSString stringWithFormat:UGLocalized(@"Delete the group \"%@\"?"), name],
            @"%@", UGLocalized(@"Delete"), UGLocalized(@"Cancel"), nil,
            UGLocalized(@"Its members keep their accounts and files; only the group goes away."));
        if (answer == NSAlertDefaultReturn) {
            [self runCommands:@[ [UGDirectoryCommands deleteGroup:name] ] input:nil select:nil];
        }
        return;
    }
    NSString *name = _state.userName;
    NSString *home = [_service homeFolderOfUser:name];
    NSInteger answer = NSRunCriticalAlertPanel(
        [NSString stringWithFormat:UGLocalized(@"Delete the account \"%@\"?"), _state.userTitle],
        @"%@", UGLocalized(@"Keep Home Folder"), UGLocalized(@"Cancel"), UGLocalized(@"Delete Home Folder"),
        [NSString stringWithFormat:UGLocalized(@"Nobody can log in to the account afterwards. Its home folder %@ "
                                               @"holds its documents and settings: keep it, so an administrator "
                                               @"can still get at them, or delete it with everything in it. "
                                               @"Deleting cannot be undone."), home]);
    if (answer == NSAlertDefaultReturn || answer == NSAlertOtherReturn) {
        [self runCommands:@[ [UGDirectoryCommands deleteUser:name removeHome:(answer == NSAlertOtherReturn)] ]
                    input:nil
                   select:nil];
    }
}

- (void)commitRealName:(id)sender
{
    if (_state.detailKind != UGItemUser || !_state.canEditRealName) {
        return;
    }
    NSString *typed = [[_realNameField stringValue]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if ([typed isEqualToString:_state.realName]) {
        return;
    }
    [self runCommands:@[ [UGDirectoryCommands setRealName:typed ofUser:_state.userName] ]
                input:nil
               select:_selection];
}

- (void)controlTextDidEndEditing:(NSNotification *)note
{
    if ([note object] == _realNameField) {
        [self commitRealName:nil];
    }
}

- (void)setPassword:(id)sender
{
    NSString *password = [[[UGPasswordPanel alloc] initWithAccountTitle:_state.userTitle] runModal];
    if (password == nil) {
        return;
    }
    [self runCommands:@[ [UGDirectoryCommands setPasswordOfUser:_state.userName] ]
                input:@[ password ]
               select:_selection];
}

- (void)clearPassword:(id)sender
{
    NSString *who = _state.userTitle;
    NSMutableString *what = [NSMutableString stringWithFormat:
        UGLocalized(@"Anyone at this computer can then log in as \"%@\" without typing anything, and open, "
                    @"change or delete every file of the account. Nothing protects the account any more "
                    @"until a password is set again."), who];
    if (_state.isAdministrator) {
        [what appendString:@" "];
        [what appendString:UGLocalized(@"Because the account is an administrator, whoever logs in can also "
                                       @"change any setting of the computer, install software and read "
                                       @"the files of every other account.")];
    }
    NSInteger answer = NSRunCriticalAlertPanel(
        [NSString stringWithFormat:UGLocalized(@"Clear the password of \"%@\"?"), who],
        @"%@", UGLocalized(@"Cancel"), UGLocalized(@"Clear Password"), nil, what);
    if (answer == NSAlertAlternateReturn) {
        [self runCommands:@[ [UGDirectoryCommands clearPasswordOfUser:_state.userName] ]
                    input:nil
                   select:_selection];
    }
}

- (void)toggleAdministrator:(id)sender
{
    NSString *name = _state.userName;
    NSArray *command = _state.isAdministrator
        ? [UGDirectoryCommands removeMember:name fromGroup:UGAdminGroupName]
        : [UGDirectoryCommands addMember:name toGroup:UGAdminGroupName];
    [self runCommands:@[ command ] input:nil select:_selection];
}

#pragma mark Pane life

- (void)paneDidAppear
{
    _message = nil;
    [self reloadDirectory];
}

- (void)paneDidDisappear
{
    [self commitRealName:nil];
    if (_unlocked) {
        [_service lock];
        _unlocked = NO;
    }
}

@end
