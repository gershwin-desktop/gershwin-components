/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLPrompt.h"

@interface SLPromptButtons : NSObject
@end

@implementation SLPromptButtons
- (void)end:(id)sender
{
    [NSApp stopModalWithCode:[sender tag]];
}
@end

static void addButtons(NSView *content, SLPromptButtons *target, NSString *okTitle)
{
    NSArray *buttons = @[@[@"Cancel", @(NSModalResponseCancel), @"\e", @228],
                         @[okTitle, @(NSModalResponseOK), @"\r", @328]];
    for (NSArray *b in buttons) {
        NSButton *button = [[NSButton alloc] initWithFrame:NSMakeRect([b[3] doubleValue], 12, 96, 28)];
        [button setTitle:b[0]];
        [button setBezelStyle:NSRoundedBezelStyle];
        [button setTag:[b[1] integerValue]];
        [button setKeyEquivalent:b[2]];
        [button setTarget:target];
        [button setAction:@selector(end:)];
        [content addSubview:button];
    }
}

static NSInteger runPanel(NSPanel *panel, NSWindow *over)
{
    NSRect parent = over ? [over frame] : [[NSScreen mainScreen] visibleFrame];
    [panel setFrameOrigin:NSMakePoint(NSMidX(parent) - NSWidth([panel frame]) / 2,
                                      NSMaxY(parent) - 100 - NSHeight([panel frame]))];
    NSInteger answer = [NSApp runModalForWindow:panel];
    [panel orderOut:nil];
    return answer;
}

BOOL SLAskForChoices(NSWindow *over, NSString *title, NSString *message,
                     NSArray *choices, NSMutableArray *checked, NSString *okTitle)
{
    CGFloat height = 104 + 26 * [choices count];
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 440, height)
                                                styleMask:NSTitledWindowMask
                                                  backing:NSBackingStoreBuffered defer:NO];
    [panel setTitle:title];
    NSView *content = [panel contentView];
    NSTextField *label = [[NSTextField alloc] initWithFrame:NSMakeRect(16, height - 52, 408, 36)];
    [label setStringValue:message];
    [label setEditable:NO];
    [label setBordered:NO];
    [label setDrawsBackground:NO];
    [label setSelectable:NO];
    [[label cell] setWraps:YES];
    [content addSubview:label];
    NSMutableArray *boxes = [NSMutableArray array];
    CGFloat y = height - 84;
    for (NSUInteger i = 0; i < [choices count]; i++) {
        NSButton *box = [[NSButton alloc] initWithFrame:NSMakeRect(16, y, 408, 22)];
        [box setButtonType:NSSwitchButton];
        [box setTitle:choices[i]];
        [box setState:[checked[i] boolValue] ? NSOnState : NSOffState];
        [content addSubview:box];
        [boxes addObject:box];
        y -= 26;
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
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 440, 120)
                                                styleMask:NSTitledWindowMask
                                                  backing:NSBackingStoreBuffered defer:NO];
    [panel setTitle:title];
    NSView *content = [panel contentView];
    NSTextField *label = [[NSTextField alloc] initWithFrame:NSMakeRect(16, 84, 408, 18)];
    [label setStringValue:prompt];
    [label setEditable:NO];
    [label setBordered:NO];
    [label setDrawsBackground:NO];
    [content addSubview:label];
    NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(16, 56, 408, 22)];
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
