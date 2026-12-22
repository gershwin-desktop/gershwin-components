/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The address block of the details pane: IPv4 and IPv6 apart, with the
 * addresses that only work on this link marked. Foundation only. */
@interface ServiceAddresses : NSObject

/* "192.168.0.180", "fe80::1%eth0" or nil for data that is no socket
 * address of either family. */
+ (NSString *)textForAddressData:(NSData *)data;

/* YES for 169.254.0.0/16 and fe80::/10, which no other link can reach. */
+ (BOOL)isLinkLocalAddressData:(NSData *)data;

/* Lines for the details pane, "" for no addresses:
 * "Addresses:\n  IPv4:\n    a.b.c.d\n  IPv6:\n    ... (link-local)\n". */
+ (NSString *)blockForAddressDatas:(NSArray *)datas;

@end
