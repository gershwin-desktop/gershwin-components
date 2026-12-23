/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTNativePrograms.h"

@implementation BTNativePrograms

+ (NSString *)defaultPath
{
    NSString *caches = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory,
                                                            NSUserDomainMask, YES) objectAtIndex:0];
    return [caches stringByAppendingPathComponent:@"io.github.gershwin-desktop.AppGarden/feed.json"];
}

- (id)initWithPath:(NSString *)path
{
    self = [super init];
    if (self != nil) {
        NSMutableDictionary *names = [NSMutableDictionary dictionary];
        NSData *data = [NSData dataWithContentsOfFile:path];
        id list = data == nil ? nil : [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        id items = [list isKindOfClass:[NSDictionary class]] ? [list objectForKey:@"items"] : nil;
        for (id item in [items isKindOfClass:[NSArray class]] ? items : nil) {
            id name = [item isKindOfClass:[NSDictionary class]] ? [item objectForKey:@"name"] : nil;
            id links = [name isKindOfClass:[NSString class]] ? [item objectForKey:@"links"] : nil;
            for (id link in [links isKindOfClass:[NSArray class]] ? links : nil) {
                if (![link isKindOfClass:[NSDictionary class]] || ![[link objectForKey:@"type"] isEqual:@"GitHub"]
                    || ![[link objectForKey:@"url"] isKindOfClass:[NSString class]]) {
                    continue;
                }
                NSString *repository = [[link objectForKey:@"url"] lowercaseString];
                if ([names objectForKey:repository] == nil) {
                    [names setObject:[name stringByReplacingOccurrencesOfString:@"_" withString:@" "]
                              forKey:repository];
                }
            }
        }
        _names = [names copy];
    }
    return self;
}

- (void)dealloc
{
    [_names release];
    [super dealloc];
}

/* nil for an address that does not lead into a repository on GitHub. */
static NSString *RepositoryOfURL(NSURL *address)
{
    NSString *host = [[address host] lowercaseString];
    NSArray *parts = [[address path] pathComponents];
    if ((![host isEqualToString:@"github.com"] && ![host isEqualToString:@"www.github.com"]) || [parts count] < 3) {
        return nil;
    }
    return [[NSString stringWithFormat:@"%@/%@", [parts objectAtIndex:1], [parts objectAtIndex:2]] lowercaseString];
}

+ (NSArray *)repositoriesOfManifest:(BTManifest *)manifest
{
    NSMutableArray *addresses = [NSMutableArray array];
    NSURL *homepage = [manifest homepage] != nil ? [NSURL URLWithString:[manifest homepage]] : nil;
    if (homepage != nil) {
        [addresses addObject:homepage];
    }
    for (BTInstaller *installer in [manifest installers]) {
        if ([installer URL] != nil) {
            [addresses addObject:[installer URL]];
        }
    }
    NSMutableArray *repositories = [NSMutableArray array];
    for (NSURL *address in addresses) {
        NSString *repository = RepositoryOfURL(address);
        if (repository != nil && ![repositories containsObject:repository]) {
            [repositories addObject:repository];
        }
    }
    return repositories;
}

- (NSString *)nameForRepositories:(NSArray *)repositories
{
    for (NSString *repository in repositories) {
        NSString *name = [_names objectForKey:repository];
        if (name != nil) {
            return name;
        }
    }
    return nil;
}

@end
