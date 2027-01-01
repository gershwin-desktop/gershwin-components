/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <AppKit/AppKit.h>

@protocol TorrentSession;

/* The Preferences window with the same tabs, groups, labels and defaults as
 * Transmission-Qt. Every control writes its setting as soon as it changes, as
 * Transmission-Qt does. */
@interface TorrentPreferencesController : NSWindowController

- (instancetype)initWithSession: (id<TorrentSession>)session;

/* The control that shows the setting of this name. */
- (NSControl *)controlForKey: (NSString *)key;

@end
