/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NetworkAccessPointPanel.h"
#import "NetworkAccessPointSettings.h"
#import "AppearanceMetrics.h"

static const CGFloat kWidth = 440;
static const CGFloat kLabelInset = 3.0;    // baseline of a 13 pt label beside a field
static const CGFloat kLineHeight = 14.0;   // one line of 11 pt

static NSTextField *Label(NSString *text, NSFont *font, NSTextAlignment alignment, NSRect frame)
{
    NSTextField *label = [[[NSTextField alloc] initWithFrame:frame] autorelease];
    [label setStringValue:text];
    [label setFont:font];
    [label setAlignment:alignment];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    [[label cell] setWraps:YES];
    return label;
}

static NSButton *Button(NSString *title, id target, SEL action, NSString *key)
{
    NSButton *button = [[[NSButton alloc] initWithFrame:NSZeroRect] autorelease];
    [button setBezelStyle:NSRoundedBezelStyle];
    [button setTitle:title];
    [button setTarget:target];
    [button setAction:action];
    [button setKeyEquivalent:key];
    [button sizeToFit];
    NSRect frame = [button frame];
    frame.size.width = MAX(NSWidth(frame), METRICS_BUTTON_MIN_WIDTH);
    frame.size.height = METRICS_BUTTON_HEIGHT;
    [button setFrame:frame];
    return button;
}

@implementation NetworkAccessPointPanel

- (id)initWithLeavingNetwork:(NSString *)leavingNetwork
{
    self = [super init];
    if (!self) {
        return nil;
    }
    NSFont *font = [NSFont systemFontOfSize:13];
    NSFont *small = [NSFont systemFontOfSize:11];
    NSString *info = @"Phones and other computers that join this network share this "
                     @"computer's connection.";
    if (leavingNetwork) {
        info = [info stringByAppendingFormat:@" While it is on, this computer is not "
                                             @"connected to \"%@\".", leavingNetwork];
    }
    NSString *hint = @"8 to 63 characters. Leave it empty for an open network anyone can join.";

    CGFloat labelWidth = 0;
    for (NSString *text in @[@"Network name:", @"Password:"]) {
        labelWidth = MAX(labelWidth, ceil([text sizeWithAttributes:@{NSFontAttributeName: font}].width));
    }
    const CGFloat left = METRICS_CONTENT_SIDE_MARGIN;
    const CGFloat right = kWidth - METRICS_CONTENT_SIDE_MARGIN;
    const CGFloat fieldLeft = left + labelWidth + METRICS_SPACE_8;
    const CGFloat infoHeight = 3 * kLineHeight;
    const CGFloat hintHeight = 2 * kLineHeight;
    // Explanation, two fields with a hint under the password, buttons:
    // 20 px at the top, 16 px between rows, 20 px above the buttons.
    const CGFloat height = METRICS_SPACE_20 + infoHeight
        + METRICS_SPACE_16 + METRICS_TEXT_INPUT_FIELD_HEIGHT
        + METRICS_SPACE_16 + METRICS_TEXT_INPUT_FIELD_HEIGHT
        + METRICS_SPACE_8 + hintHeight + METRICS_SPACE_20
        + METRICS_BUTTON_HEIGHT + METRICS_CONTENT_BOTTOM_MARGIN;

    panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, kWidth, height)
                                       styleMask:NSTitledWindowMask
                                         backing:NSBackingStoreBuffered
                                           defer:YES];
    [panel setTitle:@"Create Network"];
    NSView *content = [panel contentView];

    CGFloat y = height - METRICS_SPACE_20 - infoHeight;
    [content addSubview:Label(info, small, NSLeftTextAlignment,
                              NSMakeRect(left, y, right - left, infoHeight))];

    y -= METRICS_SPACE_16 + METRICS_TEXT_INPUT_FIELD_HEIGHT;
    [content addSubview:Label(@"Network name:", font, NSRightTextAlignment,
                              NSMakeRect(left, y + kLabelInset, labelWidth, kLineHeight + 3))];
    nameField = [[[NSTextField alloc] initWithFrame:
        NSMakeRect(fieldLeft, y, right - fieldLeft, METRICS_TEXT_INPUT_FIELD_HEIGHT)] autorelease];
    [nameField setStringValue:[NetworkAccessPointSettings name]];
    [nameField setDelegate:self];
    [content addSubview:nameField];

    y -= METRICS_SPACE_16 + METRICS_TEXT_INPUT_FIELD_HEIGHT;
    [content addSubview:Label(@"Password:", font, NSRightTextAlignment,
                              NSMakeRect(left, y + kLabelInset, labelWidth, kLineHeight + 3))];
    // In plain text: it is there to be read out to whoever joins.
    passwordField = [[[NSTextField alloc] initWithFrame:
        NSMakeRect(fieldLeft, y, right - fieldLeft, METRICS_TEXT_INPUT_FIELD_HEIGHT)] autorelease];
    [passwordField setStringValue:[NetworkAccessPointSettings password]];
    [passwordField setDelegate:self];
    [content addSubview:passwordField];

    y -= METRICS_SPACE_8 + hintHeight;
    [content addSubview:Label(hint, small, NSLeftTextAlignment,
                              NSMakeRect(fieldLeft, y, right - fieldLeft, hintHeight))];

    NSButton *cancel = Button(@"Cancel", self, @selector(cancel:), @"\033");
    createButton = Button(@"Create", self, @selector(create:), @"\r");
    CGFloat x = right;
    for (NSButton *button in @[createButton, cancel]) {
        NSRect frame = [button frame];
        frame.origin = NSMakePoint(x - NSWidth(frame), METRICS_CONTENT_BOTTOM_MARGIN);
        [button setFrame:frame];
        [content addSubview:button];
        x = NSMinX(frame) - METRICS_BUTTON_HORIZ_INTERSPACE;
    }
    [panel setDefaultButtonCell:[createButton cell]];

    [panel setInitialFirstResponder:nameField];
    [nameField setNextKeyView:passwordField];
    [passwordField setNextKeyView:cancel];
    [cancel setNextKeyView:createButton];
    [createButton setNextKeyView:nameField];
    [self controlTextDidChange:nil];
    return self;
}

- (void)dealloc
{
    /* The pulse of a default button must not outlive the button. */
    [panel setDefaultButtonCell:nil];
    [panel release];
    [super dealloc];
}

- (void)controlTextDidChange:(NSNotification *)notification
{
    [createButton setEnabled:[NetworkAccessPointSettings isValidName:[nameField stringValue]]
        && [NetworkAccessPointSettings isAcceptablePassword:[passwordField stringValue]]];
}

- (void)create:(id)sender
{
    [NSApp stopModalWithCode:NSAlertDefaultReturn];
}

- (void)cancel:(id)sender
{
    [NSApp stopModalWithCode:NSAlertAlternateReturn];
}

- (BOOL)run
{
    [panel center];
    /* The menu extra runs in Menu, which is not the active application;
       the dialog must still take the keyboard. */
    [NSApp activateIgnoringOtherApps:YES];
    [panel makeKeyAndOrderFront:nil];
    NSInteger code = [NSApp runModalForWindow:panel];
    [panel orderOut:nil];
    if (code != NSAlertDefaultReturn) {
        return NO;
    }
    [NetworkAccessPointSettings setName:[nameField stringValue] password:[passwordField stringValue]];
    return YES;
}

+ (BOOL)runWithLeavingNetwork:(NSString *)leavingNetwork
{
    NetworkAccessPointPanel *dialog = [[self alloc] initWithLeavingNetwork:leavingNetwork];
    BOOL created = [dialog run];
    [dialog release];
    return created;
}

@end
