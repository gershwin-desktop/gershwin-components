/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLLayout.h"

/* The width a checkbox is made with, before its caller places it: wide
 * enough that no title is cut off meanwhile.  METRICS_WIN_MIN_WIDTH, which
 * it was, is only a few points now, so that a user can shrink any window. */
static const CGFloat kCheckboxStartWidth = 500.0;

NSButton *SLMakePushButton(NSString *title, id target, SEL action)
{
    NSButton *button = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, METRICS_BUTTON_MIN_WIDTH,
                                                                  METRICS_BUTTON_HEIGHT)];
    [button setTitle:title];
    [button setBezelStyle:NSRoundedBezelStyle];
    [button setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [button setTarget:target];
    [button setAction:action];
    CGFloat text = [title sizeWithAttributes:@{NSFontAttributeName: METRICS_FONT_SYSTEM_REGULAR_13}].width;
    // An even width keeps the spacing in multiples of 2
    CGFloat width = MAX(METRICS_BUTTON_MIN_WIDTH, 2 * ceil((text + 2 * METRICS_SPACE_24) / 2));
    [button setFrameSize:NSMakeSize(width, METRICS_BUTTON_HEIGHT)];
    return button;
}

void SLPlaceButtonsAtLowerRight(NSArray *buttons, CGFloat width)
{
    CGFloat x = width - METRICS_CONTENT_SIDE_MARGIN;
    for (NSButton *button in [buttons reverseObjectEnumerator]) {
        x -= NSWidth([button frame]);
        [button setFrameOrigin:NSMakePoint(x, METRICS_CONTENT_BOTTOM_MARGIN)];
        x -= METRICS_BUTTON_HORIZ_INTERSPACE;
    }
}

NSTextField *SLMakeLabel(NSString *text, NSFont *font)
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:NSZeroRect];
    [label setStringValue:text ?: @""];
    [label setFont:font ?: METRICS_FONT_SYSTEM_REGULAR_13];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setBordered:NO];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [[label cell] setWraps:YES];
    [label sizeToFit];
    return label;
}

CGFloat SLLabelHeight(NSTextField *label, CGFloat width)
{
    // The cell does not wrap when asked for its size, so measure the text
    // in the width the cell leaves it and add back what the cell takes
    NSRect bounds = NSMakeRect(0, 0, width, METRICS_WIN_MAX_HEIGHT);
    NSRect title = [[label cell] titleRectForBounds:bounds];
    NSDictionary *attributes = @{NSFontAttributeName: [label font]};
    NSRect text = [[label stringValue] boundingRectWithSize:NSMakeSize(NSWidth(title), METRICS_WIN_MAX_HEIGHT)
                                                    options:NSStringDrawingUsesLineFragmentOrigin
                                                 attributes:attributes];
    CGFloat height = ceil(NSHeight(text)) + NSHeight(bounds) - NSHeight(title);
    return 2 * ceil(height / 2);
}

NSButton *SLMakeCheckbox(NSString *title, id target, SEL action)
{
    NSButton *box = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, kCheckboxStartWidth,
                                                               METRICS_RADIO_BUTTON_SIZE)];
    [box setButtonType:NSSwitchButton];
    [box setTitle:title];
    [box setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [box setTarget:target];
    [box setAction:action];
    [box sizeToFit];
    [box setFrameSize:NSMakeSize(NSWidth([box frame]), METRICS_RADIO_BUTTON_SIZE)];
    return box;
}

void SLFitWindowKeepingPlace(NSWindow *window, NSSize size)
{
    NSRect saved = [window frame];
    NSRect fitted = [window frameRectForContentRect:NSMakeRect(0, 0, size.width, size.height)];
    fitted.origin = NSMakePoint(NSMinX(saved), NSMaxY(saved) - NSHeight(fitted));
    [window setFrame:fitted display:NO];
}

NSPopUpButton *SLMakePopUp(NSArray *titles, CGFloat width, id target, SEL action)
{
    NSPopUpButton *popUp = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, width, METRICS_BUTTON_HEIGHT)
                                                      pullsDown:NO];
    [popUp setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [popUp addItemsWithTitles:titles];
    [popUp setTarget:target];
    [popUp setAction:action];
    return popUp;
}

void SLFitPopUpToTitles(NSPopUpButton *popUp)
{
    // The cell's size holds the longest title, the arrows and the bezel;
    // an even width keeps the spacing in multiples of 2
    CGFloat needed = 2 * ceil(ceil([[popUp cell] cellSize].width) / 2);
    if (needed > NSWidth([popUp frame])) {
        [popUp setFrameSize:NSMakeSize(needed, METRICS_BUTTON_HEIGHT)];
    }
}

NSTabView *SLMakeTabView(NSArray *titles, NSArray *panes)
{
    NSSize largest = NSZeroSize;
    for (NSView *pane in panes) {
        largest.width = MAX(largest.width, NSWidth([pane frame]));
        largest.height = MAX(largest.height, NSHeight([pane frame]));
    }
    NSTabView *tabs = [[NSTabView alloc] initWithFrame:NSMakeRect(0, 0, largest.width, largest.height)];
    [tabs setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    // The theme decides how much the tabs and the border take; measure it
    NSRect inside = [tabs contentRect];
    [tabs setFrameSize:NSMakeSize(2 * largest.width - NSWidth(inside), 2 * largest.height - NSHeight(inside))];
    for (NSUInteger i = 0; i < [panes count]; i++) {
        NSTabViewItem *item = [[NSTabViewItem alloc] initWithIdentifier:titles[i]];
        [item setLabel:titles[i]];
        [item setView:panes[i]];
        [tabs addTabViewItem:item];
    }
    return tabs;
}

@implementation SLFormView
{
    CGFloat _margin;
}

- (instancetype)initWithWidth:(CGFloat)width margin:(CGFloat)margin
{
    self = [super initWithFrame:NSMakeRect(0, 0, width, 2 * margin)];
    if (self) {
        _margin = margin;
        _y = margin;
    }
    return self;
}

// Rows are placed from the top, whatever height the view ends up with
- (BOOL)isFlipped
{
    return YES;
}

- (CGFloat)rowWidth
{
    return NSWidth([self frame]) - 2 * _margin;
}

- (CGFloat)xOf:(NSView *)view
{
    return NSMinX([view frame]) - _margin;
}

- (void)addSpace:(CGFloat)space
{
    _y += space;
}

- (void)addView:(NSView *)view x:(CGFloat)x
{
    [view setFrameOrigin:NSMakePoint(_margin + x, _y)];
    [self addSubview:view];
    _y += NSHeight([view frame]);
}

- (NSTextField *)addLabel:(NSString *)text controls:(NSArray *)controls
{
    NSTextField *label = SLMakeLabel(text, nil);
    CGFloat height = NSHeight([label frame]);
    for (NSView *control in controls) {
        height = MAX(height, NSHeight([control frame]));
    }
    if (_labelWidth > 0) {
        [label setAlignment:NSRightTextAlignment];
        [label setFrameSize:NSMakeSize(_labelWidth, NSHeight([label frame]))];
    }
    [label setFrameOrigin:NSMakePoint(_margin, _y + floor((height - NSHeight([label frame])) / 2))];
    [self addSubview:label];
    CGFloat x = NSMaxX([label frame]) + METRICS_SPACE_8;
    for (NSView *control in controls) {
        [control setFrameOrigin:NSMakePoint(x, _y + floor((height - NSHeight([control frame])) / 2))];
        [self addSubview:control];
        x = NSMaxX([control frame]) + METRICS_SPACE_12;
    }
    _y += height;
    return label;
}

- (NSTextField *)addNote:(NSString *)text x:(CGFloat)x
{
    NSTextField *note = SLMakeLabel(text, METRICS_FONT_SYSTEM_REGULAR_11);
    [note setTextColor:[NSColor darkGrayColor]];
    CGFloat width = [self rowWidth] - x;
    _y += METRICS_NOTE_GAP;
    [note setFrame:NSMakeRect(_margin + x, _y, width, SLLabelHeight(note, width))];
    [self addSubview:note];
    _y += NSHeight([note frame]);
    return note;
}

- (CGFloat)finish
{
    CGFloat height = 2 * ceil((_y + _margin) / 2);
    // The rows are where they belong already; only a later change of size,
    // such as a tab view's, should stretch those that grow with the view
    [self setAutoresizesSubviews:NO];
    [self setFrameSize:NSMakeSize(NSWidth([self frame]), height)];
    [self setAutoresizesSubviews:YES];
    return height;
}

@end
