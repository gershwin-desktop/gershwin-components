/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What a program and Menu say to each other about status items.  Foundation
 * only: the toolkit modules of Menu speak it from programs without AppKit. */

#ifndef STATUSBAR_SBREMOTEPROTOCOLS_H
#define STATUSBAR_SBREMOTEPROTOCOLS_H

#import <Foundation/Foundation.h>
#include <stdlib.h>

/* Posted (distributed, object: the server's name) when Menu starts
   serving, so a program that outlived the Menu it knew registers again. */
extern NSString *const SBRemoteHostStartedNotification;

/* The name Menu serves under: scoped to the user and the display. */
static inline NSString *SBRemoteScopedServerName(void)
{
    NSMutableString *display = [NSMutableString string];
    const char *env = getenv("DISPLAY");
    for (const char *c = env != NULL ? env : ""; *c != 0; c++) {
        BOOL plain = (*c >= '0' && *c <= '9') || (*c >= 'a' && *c <= 'z') || (*c >= 'A' && *c <= 'Z');
        [display appendFormat:@"%c", plain ? *c : '_'];
    }
    return [NSString stringWithFormat:@"io.github.gershwin-desktop.StatusItems.%@.%@",
                                      NSUserName(), display];
}

/* What Menu sends back to the program.  item is the id the program gave
   the item in its state. */
@protocol SBRemoteClient <NSObject>
- (oneway void)clickItem:(bycopy NSString *)item count:(NSInteger)count;
/* path: the indexes of the entries from the item's menu down. */
- (oneway void)chooseMenuItemOf:(bycopy NSString *)item path:(bycopy NSArray *)path;
- (oneway void)menuOf:(bycopy NSString *)item opened:(BOOL)opened;
- (oneway void)setVisible:(BOOL)visible ofItem:(bycopy NSString *)item;
@end

/* What the program sends: every time anything changed, the state of all
   its items (a dictionary each: id, title, image, alternateImage,
   toolTip, length, visible, enabled, name, behavior, mask, doubleAction,
   menu), so an item missing from the list is gone. */
@protocol SBRemoteHostProtocol <NSObject>
- (oneway void)updateItems:(bycopy NSArray *)items
                    client:(bycopy NSString *)identifier
          bundleIdentifier:(bycopy NSString *)bundleIdentifier
                     proxy:(byref id<SBRemoteClient>)client;
@end

#endif
