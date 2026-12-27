/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "RDLoginPanel.h"

NSString * const RDLoginUsername = @"username";
NSString * const RDLoginPassword = @"password";

@implementation RDLoginPanel

- (void)addLabel:(NSString *)text frame:(NSRect)frame alignment:(NSTextAlignment)alignment
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:frame];
    [label setStringValue:text];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setAlignment:alignment];
    [[self contentView] addSubview:label];
    [label release];
}

- (NSButton *)addButton:(NSString *)title frame:(NSRect)frame
                 action:(SEL)action key:(NSString *)key
{
    NSButton *button = [[NSButton alloc] initWithFrame:frame];
    [button setTitle:title];
    [button setTarget:NSApp];
    [button setAction:action];
    [button setKeyEquivalent:key];
    [[self contentView] addSubview:button];
    [button release];
    return button;
}

- (id)initWithProtocol:(NSString *)protocol
              hostname:(NSString *)hostname
              username:(NSString *)username
{
    // The size and places of Workspace's own dialog for credentials
    self = [super initWithContentRect:NSMakeRect(0, 0, 400, 200)
                            styleMask:NSTitledWindowMask | NSClosableWindowMask
                              backing:NSBackingStoreBuffered
                                defer:NO];
    if (self) {
        BOOL wantsUsername = username != nil;
        NSString *wanted = wantsUsername ? @"credentials" : @"password";

        [self setReleasedWhenClosed:NO];
        [self setTitle:[NSString stringWithFormat:@"%@ %@ Required",
                           protocol, [wanted capitalizedString]]];
        [self addLabel:[NSString stringWithFormat:@"Enter %@ for %@:", wanted, hostname]
                 frame:NSMakeRect(20, 140, 360, 40)
             alignment:NSLeftTextAlignment];

        if (wantsUsername) {
            [self addLabel:@"Username:" frame:NSMakeRect(20, 110, 100, 17)
                 alignment:NSRightTextAlignment];
            _usernameField = [[NSTextField alloc] initWithFrame:NSMakeRect(130, 108, 250, 24)];
            [_usernameField setStringValue:username];
            [[self contentView] addSubview:_usernameField];
        }
        [self addLabel:@"Password:" frame:NSMakeRect(20, 75, 100, 17)
             alignment:NSRightTextAlignment];
        _passwordField = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(130, 73, 250, 24)];
        [[self contentView] addSubview:_passwordField];

        NSButton *connect = [self addButton:@"Connect" frame:NSMakeRect(290, 20, 90, 24)
                                     action:@selector(stopModal) key:@"\r"];
        NSButton *cancel = [self addButton:@"Cancel" frame:NSMakeRect(190, 20, 90, 24)
                                    action:@selector(abortModal) key:@"\e"];

        NSView *first = wantsUsername ? (NSView *)_usernameField : (NSView *)_passwordField;
        [_usernameField setNextKeyView:_passwordField];
        [_passwordField setNextKeyView:connect];
        [connect setNextKeyView:cancel];
        [cancel setNextKeyView:first];
        [self setInitialFirstResponder:first];
        [self makeFirstResponder:first];
        [self center];
    }
    return self;
}

- (void)dealloc
{
    [_usernameField release];
    [_passwordField release];
    [super dealloc];
}

- (NSDictionary *)runLogin
{
    NSMutableDictionary *login = nil;

    if ([NSApp runModalForWindow:self] == NSRunStoppedResponse) {
        login = [NSMutableDictionary dictionaryWithObject:[_passwordField stringValue]
                                                   forKey:RDLoginPassword];
        if (_usernameField != nil) {
            [login setObject:[_usernameField stringValue] forKey:RDLoginUsername];
        }
    }

    // The theme animates the default button with timers that would outlive it
    for (NSView *view in [[self contentView] subviews]) {
        if ([view isKindOfClass:[NSButton class]]) {
            [NSObject cancelPreviousPerformRequestsWithTarget:[(NSButton *)view cell]];
        }
    }
    [self orderOut:nil];
    return login;
}

// The title bar's close button would otherwise leave the modal session running
- (void)performClose:(id)sender
{
    [NSApp abortModal];
}

@end
