/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PaneL10n.h"
#import "MainView.h"
#import "AppearanceMetrics.h"

/* The +/- buttons are square and narrower than push buttons; they share
   their touching edge so they read as one control under the list. */
static const CGFloat kSquareButtonWidth = 28.0;

@implementation MainView

@synthesize statusLabel = _statusLabel;
@synthesize tableScrollView = _tableScrollView;
@synthesize tableView = _tableView;
@synthesize createButton = _createButton;
@synthesize editButton = _editButton;
@synthesize deleteButton = _deleteButton;
@synthesize setActiveButton = _setActiveButton;
@synthesize mountButton = _mountButton;
@synthesize unmountButton = _unmountButton;

- (NSButton *)newButtonWithTitle:(NSString *)title square:(BOOL)square
{
    NSButton *button = [[NSButton alloc] initWithFrame:NSZeroRect];
    [button setTitle:title];
    [button setButtonType:NSMomentaryPushInButton];
    [button setBezelStyle:square ? NSRegularSquareBezelStyle : NSRoundedBezelStyle];
    [button sizeToFit];
    NSRect frame = [button frame];
    frame.size.width = square ? kSquareButtonWidth
                              : MAX(NSWidth(frame), METRICS_BUTTON_MIN_WIDTH);
    frame.size.height = METRICS_BUTTON_HEIGHT;
    [button setFrame:frame];
    [self addSubview:button];
    return button;
}

- (instancetype)initWithFrame:(NSRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        /* What the list means, or why it is empty. */
        _statusLabel = [[NSTextField alloc] initWithFrame:NSZeroRect];
        [_statusLabel setBezeled:NO];
        [_statusLabel setDrawsBackground:NO];
        [_statusLabel setEditable:NO];
        [_statusLabel setSelectable:NO];
        [_statusLabel setFont:METRICS_FONT_SYSTEM_REGULAR_13];
        [self addSubview:_statusLabel];

        _tableScrollView = [[NSScrollView alloc] initWithFrame:NSZeroRect];
        [_tableScrollView setHasVerticalScroller:YES];
        [_tableScrollView setBorderType:NSBezelBorder];

        _tableView = [[NSTableView alloc] initWithFrame:NSZeroRect];
        [_tableScrollView setDocumentView:_tableView];
        [self addSubview:_tableScrollView];

        _createButton = [self newButtonWithTitle:@"+" square:YES];
        _deleteButton = [self newButtonWithTitle:@"-" square:YES];
        _editButton = [self newButtonWithTitle:PPLocalizedString(@"Rename...") square:NO];
        _mountButton = [self newButtonWithTitle:PPLocalizedString(@"Mount") square:NO];
        _unmountButton = [self newButtonWithTitle:PPLocalizedString(@"Unmount") square:NO];
        _setActiveButton = [self newButtonWithTitle:PPLocalizedString(@"Set Active") square:NO];

        [self setupTableView];
        [self layoutSubviewsForBounds:[self bounds]];
    }
    return self;
}

- (void)dealloc
{
    [_statusLabel release];
    [_tableScrollView release];
    [_tableView release];
    [_createButton release];
    [_editButton release];
    [_deleteButton release];
    [_setActiveButton release];
    [_mountButton release];
    [_unmountButton release];
    [super dealloc];
}

- (void)setupTableView
{
    NSArray *columnInfo = @[ @[@"name", PPLocalizedString(@"Name"), @130],
                             @[@"status", PPLocalizedString(@"Status"), @150],
                             @[@"mountPoint", PPLocalizedString(@"Mounted At"), @110],
                             @[@"size", PPLocalizedString(@"Size"), @60],
                             @[@"created", PPLocalizedString(@"Created"), @110] ];
    for (NSArray *info in columnInfo) {
        NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:info[0]];
        [[col headerCell] setStringValue:info[1]];
        [col setWidth:[info[2] floatValue]];
        [col setMinWidth:40];
        [col setResizingMask:NSTableColumnAutoresizingMask];
        [col setEditable:NO];
        [_tableView addTableColumn:col];
        [col release];
    }
    [_tableView setColumnAutoresizingStyle:NSTableViewUniformColumnAutoresizingStyle];
    [_tableView setUsesAlternatingRowBackgroundColors:YES];
    [_tableView setRowHeight:METRICS_TEXT_INPUT_FIELD_HEIGHT];
    [_tableView setFont:METRICS_FONT_SYSTEM_REGULAR_13];
}

/* Rows of the list on top, its +/- directly under it, and the actions on the
   selected environment along the bottom right, Set Active rightmost because
   choosing what boots next is what the pane is for. */
- (void)layoutSubviewsForBounds:(NSRect)bounds
{
    const CGFloat side = METRICS_CONTENT_SIDE_MARGIN;
    const CGFloat right = NSWidth(bounds) - side;
    const CGFloat buttonY = METRICS_CONTENT_BOTTOM_MARGIN;
    const CGFloat squareY = buttonY + METRICS_BUTTON_HEIGHT + METRICS_SPACE_16;

    [_createButton setFrameOrigin:NSMakePoint(side, squareY)];
    [_deleteButton setFrameOrigin:NSMakePoint(side + kSquareButtonWidth - 1, squareY)];

    CGFloat x = right;
    NSArray *actions = @[ _setActiveButton, _unmountButton, _mountButton, _editButton ];
    for (NSButton *button in actions) {
        x -= NSWidth([button frame]);
        [button setFrameOrigin:NSMakePoint(x, buttonY)];
        x -= METRICS_BUTTON_HORIZ_INTERSPACE;
    }

    const CGFloat labelH = 17;
    CGFloat labelY = NSHeight(bounds) - METRICS_SPACE_16 - labelH;
    [_statusLabel setFrame:NSMakeRect(side, labelY, right - side, labelH)];

    CGFloat tableBottom = squareY + METRICS_BUTTON_HEIGHT - 1;
    CGFloat tableTop = labelY - METRICS_SPACE_8;
    [_tableScrollView setFrame:NSMakeRect(side, tableBottom, right - side,
                                          MAX(tableTop - tableBottom, 0))];
}

- (void)resizeSubviewsWithOldSize:(NSSize)oldSize
{
    [self layoutSubviewsForBounds:[self bounds]];
}

@end
