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
/* Wide enough for "10" and the pop-up's arrows. */
static const CGFloat kKeepPopUpWidth = 64.0;

@interface MainView ()
{
    NSTextField *_keepLabel;
    NSTextField *_keepSuffix;
}
@end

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
@synthesize startOnceButton = _startOnceButton;
@synthesize keepPopUp = _keepPopUp;

- (NSTextField *)newLabelWithText:(NSString *)text
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:NSZeroRect];
    [label setStringValue:text];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [label sizeToFit];
    /* Whole points, so the text is not drawn between pixels. */
    NSRect frame = [label frame];
    [label setFrameSize:NSMakeSize(ceil(NSWidth(frame)), ceil(NSHeight(frame)))];
    [self addSubview:label];
    return label;
}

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
        _startOnceButton = [self newButtonWithTitle:PPLocalizedString(@"Start Once") square:NO];
        _setActiveButton = [self newButtonWithTitle:PPLocalizedString(@"Set Active") square:NO];

        _keepLabel = [self newLabelWithText:@"Keep the last"];
        _keepSuffix = [self newLabelWithText:@"versions NextBSD made"];
        _keepPopUp = [[NSPopUpButton alloc] initWithFrame:
            NSMakeRect(0, 0, kKeepPopUpWidth, METRICS_BUTTON_HEIGHT) pullsDown:NO];
        [self addSubview:_keepPopUp];
        [_keepLabel setHidden:YES];
        [_keepSuffix setHidden:YES];
        [_keepPopUp setHidden:YES];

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
    [_startOnceButton release];
    [_keepLabel release];
    [_keepSuffix release];
    [_keepPopUp release];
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

- (void)showNextBSDUpdateControls
{
    NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:@"madeBy"];
    [[col headerCell] setStringValue:PPLocalizedString(@"Made By")];
    [col setWidth:70];
    [col setMinWidth:40];
    [col setResizingMask:NSTableColumnAutoresizingMask];
    [col setEditable:NO];
    [_tableView addTableColumn:col];
    [col release];
    [_tableView sizeToFit];

    [_keepLabel setHidden:NO];
    [_keepSuffix setHidden:NO];
    [_keepPopUp setHidden:NO];
}

/* Rows of the list on top, its +/- directly under it, and the actions on the
   selected environment along the bottom right, Set Active rightmost because
   choosing what boots next is what the pane is for.  How many NextBSD
   versions are kept sits to the right of +/-, as it is about the list as a
   whole rather than the selected environment. */
- (void)layoutSubviewsForBounds:(NSRect)bounds
{
    const CGFloat side = METRICS_CONTENT_SIDE_MARGIN;
    const CGFloat right = NSWidth(bounds) - side;
    const CGFloat buttonY = METRICS_CONTENT_BOTTOM_MARGIN;
    const CGFloat squareY = buttonY + METRICS_BUTTON_HEIGHT + METRICS_SPACE_16;

    [_createButton setFrameOrigin:NSMakePoint(side, squareY)];
    [_deleteButton setFrameOrigin:NSMakePoint(side + kSquareButtonWidth - 1, squareY)];

    CGFloat x = right;
    NSArray *actions = @[ _setActiveButton, _startOnceButton, _unmountButton, _mountButton, _editButton ];
    for (NSButton *button in actions) {
        x -= NSWidth([button frame]);
        [button setFrameOrigin:NSMakePoint(x, buttonY)];
        x -= METRICS_BUTTON_HORIZ_INTERSPACE;
    }

    /* The labels are centered on the pop-up. */
    const CGFloat keepLabelY = squareY + floor((METRICS_BUTTON_HEIGHT - NSHeight([_keepLabel frame])) / 2);
    x = right - NSWidth([_keepSuffix frame]);
    [_keepSuffix setFrameOrigin:NSMakePoint(x, keepLabelY)];
    x -= METRICS_SPACE_8 + kKeepPopUpWidth;
    [_keepPopUp setFrameOrigin:NSMakePoint(x, squareY)];
    x -= METRICS_SPACE_8 + NSWidth([_keepLabel frame]);
    [_keepLabel setFrameOrigin:NSMakePoint(x, keepLabelY)];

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
