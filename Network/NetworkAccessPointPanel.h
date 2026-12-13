/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The Create Network dialog, the same from the Network pane and the WLAN
   menu extra. */
@interface NetworkAccessPointPanel : NSObject <NSTextFieldDelegate>
{
    NSPanel *panel;
    NSTextField *nameField;
    NSTextField *passwordField;
    NSButton *createButton;
}

/* Asks for the name and the password of the network to create, starting
   from NetworkAccessPointSettings; an empty password makes an open
   network.  leavingNetwork, when not nil, is the WLAN network this
   computer is on and will leave.  YES, with the settings stored, when
   the user chose Create. */
+ (BOOL)runWithLeavingNetwork:(NSString *)leavingNetwork;

@end
