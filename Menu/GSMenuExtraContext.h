/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class MenuExtraManager;

@interface GSMenuExtraContext : NSObject

@property (nonatomic, weak) MenuExtraManager *manager;
@property (nonatomic, copy) NSString *identifier;

- (instancetype)initWithManager:(MenuExtraManager *)manager
                     identifier:(NSString *)identifier;

- (void)invalidatePresentation;

/* Tells the manager that the width measured for this extra is stale, so that
   the next time the bar is laid out it is measured again.  An extra that
   changes shape - appearing, disappearing, growing a title - calls this
   alongside -invalidatePresentation; one that does not need never does. */
- (void)invalidateWidth;

/* The last item of an extra's menu, worded the same in every extra:
   "Open <label> Preferences...". paneName is the pane's bundle name, which
   System Preferences opens when given it as its argument; label is the name
   System Preferences shows for it. */
- (NSMenuItem *)preferencesItemForPane:(NSString *)paneName label:(NSString *)label;

/* Opens the pane in System Preferences, for an extra that offers it from
   other items as well. */
- (void)openPreferencePane:(NSString *)paneName;

/* Opens a web page in the user's browser; returns at once. */
- (void)openURLInBrowser:(NSURL *)url;

@end
