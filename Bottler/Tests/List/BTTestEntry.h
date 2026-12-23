/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTCatalog.h"

@interface BTCatalogEntry (Tests)
- (id)initWithIdentifier:(NSString *)identifier name:(NSString *)name version:(NSString *)version
                 moniker:(NSString *)moniker tags:(NSArray *)tags sha256:(NSString *)sha256;
@end

/* An entry of the list; tags are separated by spaces. */
static inline BTCatalogEntry *Entry(NSString *identifier, NSString *name, NSString *moniker, NSString *tags)
{
    NSString *checksum = [@"" stringByPaddingToLength:64 withString:@"0123456789abcdef" startingAtIndex:0];
    return [[[BTCatalogEntry alloc] initWithIdentifier:identifier name:name version:@"1.0" moniker:moniker
        tags:[tags length] > 0 ? [tags componentsSeparatedByString:@" "] : [NSArray array]
        sha256:checksum] autorelease];
}
