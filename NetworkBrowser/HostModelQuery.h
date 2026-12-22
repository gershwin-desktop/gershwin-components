/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Asks the network for the computer model a host publishes in its
 * _device-info._tcp record. The record is named after the computer and has no
 * service behind it (no port, nothing to resolve), so neither browsing nor
 * NSNetService can reach it: it is a plain TXT record query on the DNS-SD
 * client library. */
@interface HostModelQuery : NSObject

/* Blocks up to timeout seconds; the model such as "Macmini4,1", or nil when
 * the host publishes none. Call it from a thread of its own. */
+ (NSString *)modelOfHostNamed:(NSString *)name timeout:(NSTimeInterval)timeout;

@end
