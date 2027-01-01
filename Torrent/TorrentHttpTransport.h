/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <Foundation/Foundation.h>
#import "TorrentTransport.h"

/* Requests to a Transmission daemon over HTTP. */
@interface TorrentHttpTransport : NSObject <TorrentTransport>

- (instancetype)initWithHost: (NSString *)host
                        port: (NSInteger)port
                    username: (NSString *)username
                    password: (NSString *)password;

@end
