/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLPrompt.h"
#import "SLLayout.h"

@interface SLPromptButtons : NSObject
@end

@implementation SLPromptButtons
- (void)end:(id)sender
{
    [NSApp stopModalWithCode:[sender tag]];
}
@end

static NSArray *addButtons(NSView *content, SLPromptButtons *target, NSString *okTitle)
{
    NSButton *cancel = SLMakePushButton(NSLocalizedString(@"Cancel", nil), target, @selector(end:));
    [cancel setTag:NSModalResponseCancel];
    [cancel setKeyEquivalent:@"\e"];
    NSButton *ok = SLMakePushButton(okTitle, target, @selector(end:));
    [ok setTag:NSModalResponseOK];
    [ok setKeyEquivalent:@"\r"];
    NSArray *buttons = @[cancel, ok];
    for (NSButton *button in buttons) {
        [content addSubview:button];
    }
    SLPlaceButtonsAtLowerRight(buttons, NSWidth([content bounds]));
    return buttons;
}

// Below a dialog's controls: the gap, the buttons and the bottom margin
static CGFloat buttonRowHeight(void)
{
    return METRICS_SPACE_16 + METRICS_BUTTON_HEIGHT + METRICS_CONTENT_BOTTOM_MARGIN;
}

static NSInteger runPanel(NSPanel *panel, NSWindow *over)
{
    NSRect parent = over ? [over frame] : [[NSScreen mainScreen] visibleFrame];
    // Where an alert comes down: centered, a little below the top
    [panel setFrameOrigin:NSMakePoint(NSMidX(parent) - NSWidth([panel frame]) / 2,
                                      NSMaxY(parent) - METRICS_ICON_SIDE - NSHeight([panel frame]))];
    NSInteger answer = [NSApp runModalForWindow:panel];
    [panel orderOut:nil];
    return answer;
}

static NSPanel *makePanel(NSString *title, CGFloat height)
{
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, METRICS_ALERT_MIN_WIDTH, height)
                                                styleMask:NSTitledWindowMask
                                                  backing:NSBackingStoreBuffered defer:NO];
    [panel setTitle:title];
    return panel;
}

CGFloat SLDialogButtonRowHeight(void)
{
    return buttonRowHeight();
}

BOOL SLRunDialog(NSPanel *panel, NSWindow *over, NSString *okTitle)
{
    SLPromptButtons *target = [[SLPromptButtons alloc] init];
    addButtons([panel contentView], target, okTitle);
    NSInteger answer = runPanel(panel, over);
    (void)target;
    return answer == NSModalResponseOK;
}

BOOL SLAskForChoices(NSWindow *over, NSString *title, NSString *message,
                     NSArray *choices, NSMutableArray *checked, NSString *okTitle)
{
    CGFloat inner = METRICS_ALERT_MIN_WIDTH - 2 * METRICS_CONTENT_SIDE_MARGIN;
    NSTextField *label = SLMakeLabel(message, nil);
    CGFloat textHeight = SLLabelHeight(label, inner);
    CGFloat boxesHeight = [choices count] > 0
        ? ([choices count] - 1) * METRICS_RADIO_BUTTON_LINE_SPACING + METRICS_RADIO_BUTTON_SIZE : 0;
    CGFloat height = METRICS_CONTENT_TOP_MARGIN + textHeight + METRICS_SPACE_16 + boxesHeight
        + buttonRowHeight();
    NSPanel *panel = makePanel(title, height);
    NSView *content = [panel contentView];
    CGFloat y = height - METRICS_CONTENT_TOP_MARGIN - textHeight;
    [label setFrame:NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y, inner, textHeight)];
    [content addSubview:label];
    y -= METRICS_SPACE_16;
    NSMutableArray *boxes = [NSMutableArray array];
    for (NSUInteger i = 0; i < [choices count]; i++) {
        NSButton *box = SLMakeCheckbox(choices[i], nil, NULL);
        [box setFrame:NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y - METRICS_RADIO_BUTTON_SIZE, inner,
                                 METRICS_RADIO_BUTTON_SIZE)];
        [box setState:[checked[i] boolValue] ? NSOnState : NSOffState];
        [content addSubview:box];
        [boxes addObject:box];
        y -= METRICS_RADIO_BUTTON_LINE_SPACING;
    }
    SLPromptButtons *target = [[SLPromptButtons alloc] init];
    addButtons(content, target, okTitle);
    NSInteger answer = runPanel(panel, over);
    (void)target;
    if (answer != NSModalResponseOK) {
        return NO;
    }
    for (NSUInteger i = 0; i < [boxes count]; i++) {
        checked[i] = @([boxes[i] state] == NSOnState);
    }
    return YES;
}

NSString *SLAskForText(NSWindow *over, NSString *title, NSString *prompt,
                       NSString *placeholder, NSString *initial, NSString *okTitle)
{
    CGFloat inner = METRICS_ALERT_MIN_WIDTH - 2 * METRICS_CONTENT_SIDE_MARGIN;
    NSTextField *label = SLMakeLabel(prompt, nil);
    CGFloat textHeight = SLLabelHeight(label, inner);
    CGFloat height = METRICS_CONTENT_TOP_MARGIN + textHeight + METRICS_SPACE_8
        + METRICS_TEXT_INPUT_FIELD_HEIGHT + buttonRowHeight();
    NSPanel *panel = makePanel(title, height);
    NSView *content = [panel contentView];
    CGFloat y = height - METRICS_CONTENT_TOP_MARGIN - textHeight;
    [label setFrame:NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y, inner, textHeight)];
    [content addSubview:label];
    y -= METRICS_SPACE_8 + METRICS_TEXT_INPUT_FIELD_HEIGHT;
    NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y, inner,
                                                                       METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    if (placeholder) {
        [[field cell] setPlaceholderString:placeholder];
    }
    if (initial) {
        [field setStringValue:initial];
    }
    [content addSubview:field];
    // Buttons do not keep their target; this does until the answer
    SLPromptButtons *target = [[SLPromptButtons alloc] init];
    addButtons(content, target, okTitle);
    [panel makeFirstResponder:field];
    NSInteger answer = runPanel(panel, over);
    (void)target;
    if (answer != NSModalResponseOK) {
        return nil;
    }
    return [[field stringValue] stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}
