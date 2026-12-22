/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import "UGControls.h"
#import "AppearanceMetrics.h"

NSTextField *UGMakeLabel(NSString *text, NSTextAlignment alignment)
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:NSZeroRect];
    [label setStringValue:text ?: @""];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setAlignment:alignment];
    [label sizeToFit];
    return label;
}

NSTextField *UGMakeWrappingLabel(NSFont *font)
{
    NSTextField *label = UGMakeLabel(@"", NSLeftTextAlignment);
    [label setFont:font];
    [[label cell] setWraps:YES];
    [[label cell] setLineBreakMode:NSLineBreakByWordWrapping];
    return label;
}

NSButton *UGMakeButton(NSString *title, id target, SEL action)
{
    NSButton *button = [[NSButton alloc] initWithFrame:NSZeroRect];
    [button setTitle:title];
    [button setBezelStyle:NSRoundedBezelStyle];
    [button setTarget:target];
    [button setAction:action];
    [button sizeToFit];
    NSRect frame = [button frame];
    frame.size.width = MAX(NSWidth(frame), METRICS_BUTTON_MIN_WIDTH);
    frame.size.height = METRICS_BUTTON_HEIGHT;
    [button setFrame:frame];
    return button;
}

NSButton *UGMakeCheckbox(NSString *title, id target, SEL action)
{
    NSButton *box = [[NSButton alloc] initWithFrame:NSZeroRect];
    [box setButtonType:NSSwitchButton];
    [box setTitle:title];
    [box setTarget:target];
    [box setAction:action];
    return box;
}

NSBox *UGMakeBox(NSString *title)
{
    NSBox *box = [[NSBox alloc] initWithFrame:NSZeroRect];
    [box setTitle:title];
    [box setTitlePosition:NSAtTop];
    [box setBorderType:NSBezelBorder];
    [box setBoxType:NSBoxPrimary];
    return box;
}

CGFloat UGWidestLabel(NSArray *labels)
{
    CGFloat w = 0;
    for (NSTextField *l in labels) {
        w = MAX(w, ceil([[l cell] cellSize].width));
    }
    return w;
}

void UGPlaceLabel(NSTextField *label, CGFloat x, CGFloat rowY, CGFloat width)
{
    CGFloat h = ceil([[label cell] cellSize].height);
    [label setFrame:NSMakeRect(x, rowY + floor((METRICS_TEXT_INPUT_FIELD_HEIGHT - h) / 2), width, h)];
}
