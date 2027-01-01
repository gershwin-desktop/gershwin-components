/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <AppKit/AppKit.h>

@class TorrentAddRequest;
@protocol TorrentSession;

/* The options window shown before a torrent is added: source, destination,
 * files, priority and whether to start it. */
@interface TorrentAddController : NSWindowController

- (instancetype)initWithSession: (id<TorrentSession>)session
                        request: (TorrentAddRequest *)request
                          trash: (BOOL)trash;

/* Called when the window is closed, added or not. */
@property (nonatomic, copy) void (^finished)(void);

/* Moves an added .torrent file to the trash when the user asked for that. */
+ (void)trashSourceOfRequest: (TorrentAddRequest *)request if: (BOOL)trash;

@end
