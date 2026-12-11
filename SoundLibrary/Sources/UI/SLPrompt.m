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
    SLPromptButtons *target = [[SLPromptButtons alloc] init];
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
    NSRect parent = over ? [over frame] : [[NSScreen mainScreen] visibleFrame];
    [panel setFrameOrigin:NSMakePoint(NSMidX(parent) - 220, NSMaxY(parent) - 220)];
    [panel makeFirstResponder:field];
    NSInteger answer = [NSApp runModalForWindow:panel];
    [panel orderOut:nil];
    if (answer != NSModalResponseOK) {
        return nil;
    }
    return [[field stringValue] stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}
