/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

extern NSString * const RDLoginUsername;
extern NSString * const RDLoginPassword;

// Asks for what a computer wants before it lets anyone in: a password, or a
// user name and a password.
@interface RDLoginPanel : NSPanel
{
    NSTextField *_usernameField;
    NSSecureTextField *_passwordField;
}

// protocol is named in the title. A nil username asks for the password alone,
// any other is filled in to begin with.
- (id)initWithProtocol:(NSString *)protocol
              hostname:(NSString *)hostname
              username:(NSString *)username;

// RDLoginPassword and, if asked for, RDLoginUsername; nil when canceled.
- (NSDictionary *)runLogin;

@end
