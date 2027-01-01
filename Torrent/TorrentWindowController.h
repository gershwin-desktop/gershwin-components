/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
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

/* Adds the torrents that files, addresses or text on the pasteboard name. */
- (void)addSourcesFromPasteboard: (NSPasteboard *)pasteboard;

@end
