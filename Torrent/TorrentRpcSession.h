/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <Foundation/Foundation.h>
#import "TorrentSession.h"
#import "TorrentTransport.h"

/* A session spoken to in Transmission's RPC protocol, through whichever
 * transport: the local library answers the same requests as a daemon. The
 * keys are the protocol's older spelling, which daemons before 4.1 know too.
 *
 * Client-only preferences, which no session knows, live in the defaults. */
@interface TorrentRpcSession : NSObject <TorrentSession>

- (instancetype)initWithTransport: (id<TorrentTransport>)transport;

/* The error of the last request that failed, or nil. */
@property (atomic, readonly) NSError *lastError;

/* The settings a session is asked about by their settings.json names, which
 * Transmission-Qt keeps in its client preferences instead. */
+ (NSDictionary *)clientDefaults;

/* Whether the blocklist is in use but empty, or old while automatic updates
 * are on. */
- (BOOL)isBlocklistUpdateDueAt: (NSDate *)date;

@end
