/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <Foundation/Foundation.h>

/* How requests of Transmission's RPC protocol reach a session: to the
 * libtransmission in this process, or over HTTP to a daemon. */
@protocol TorrentTransport <NSObject>

/* "host:port" for a remote session, nil for the local one. */
- (NSString *)remoteName;

/* The response dictionary, or nil and an error. Blocks until it is there. */
- (NSDictionary *)responseToRequest: (NSDictionary *)request error: (NSError **)error;

- (void)shutdown;

@optional

/* Settings the protocol cannot reach, as the remote access ones: a remote
 * program cannot change how it is reached. Keyed as in settings.json. */
- (NSDictionary *)localSettings;
- (void)setLocalSetting: (id)value forKey: (NSString *)key;

@end
