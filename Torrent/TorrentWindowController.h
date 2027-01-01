/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@protocol TorrentSession;

/* The main window: toolbar, filter bar, torrent list and status bar, and the
 * actions of the menus. */
@interface TorrentWindowController : NSWindowController <NSMenuValidation>

- (instancetype)initWithSession: (id<TorrentSession>)session;

/* Adds .torrent files, magnet links and web addresses, asking first in the
 * options window unless that is turned off. */
- (void)addSources: (NSArray<NSString *> *)sources;

- (void)setContextMenu: (NSMenu *)menu;

/* The session changed from local to remote or back. */
- (void)useSession: (id<TorrentSession>)session;

@end
