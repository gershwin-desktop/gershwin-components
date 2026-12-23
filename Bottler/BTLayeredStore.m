/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTLayeredStore.h"
#import "BTBundleKeys.h"
#import "BTFolderLock.h"
#import "BTLayeredPrefix.h"

@implementation BTLayeredStore

- (id)initWithDirectory:(NSString *)directory version:(NSString *)version support:(NSString *)support
{
    self = [super initWithDirectory:directory version:version];
    if (self != nil) {
        _support = [support copy];
    }
    return self;
}

- (void)dealloc
{
    [_support release];
    [super dealloc];
}

- (NSString *)wineDirectory
{
    return [_support stringByAppendingPathComponent:@"tree/opt/wine"];
}

- (BOOL)isInstalled
{
    for (NSString *name in @[@"loader", @"layers.conf", @"bin/wine", @"bin/wineserver", @"tree/opt/wine/bin/wine"]) {
        if (![[NSFileManager defaultManager] fileExistsAtPath:[_support stringByAppendingPathComponent:name]]) {
            return NO;
        }
    }
    return YES;
}

/* The programs cannot change it. */
- (NSArray *)changedFiles
{
    return @[];
}

- (BOOL)installParts:(NSArray *)parts progress:(BTDownloadProgress)progress error:(NSError **)error
{
    (void)parts;
    (void)progress;
    if (error != NULL) {
        *error = [NSError errorWithDomain:BTWineStoreErrorDomain code:BTWineStoreErrorFile userInfo:
            @{ NSLocalizedDescriptionKey: [NSString stringWithFormat:
                NSLocalizedString(@"The software needed for Windows programs is not in \"%@\".", @"Error with a path"),
                _support] }];
    }
    return NO;
}

- (NSString *)baseFolderWithError:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *all = [_directory stringByAppendingPathComponent:@"Base"];
    NSString *base = [all stringByAppendingPathComponent:_version];
    BTFolderLock *lock = [BTFolderLock lockForFolder:all keepWaiting:nil error:error];
    if (lock == nil) {
        return nil;
    }
    BOOL ok = [fm fileExistsAtPath:base];
    if (!ok) {
        NSString *work = [all stringByAppendingPathComponent:@".making"];
        NSString *layer = [work stringByAppendingPathComponent:@"Windows"];
        BTLayeredPrefix *prefix = [[[BTLayeredPrefix alloc] initWithDirectory:[work stringByAppendingPathComponent:@"Run"]
                                                                       layers:@[layer] support:_support] autorelease];
        /* What an interrupted one left. */
        [fm removeItemAtPath:work error:NULL];
        /* What waits for the next start would otherwise be done again in
           every layer above. */
        ok = [prefix createWithError:error] && [prefix restartWithError:error] && [prefix sealWithError:error]
            && [fm moveItemAtPath:layer toPath:base error:error];
        [fm removeItemAtPath:work error:NULL];
    }
    [lock unlock];
    return ok ? base : nil;
}

- (BTPrefix *)freshPrefixInDirectory:(NSString *)directory error:(NSError **)error
{
    NSString *base = [self baseFolderWithError:error];
    if (base == nil) {
        return nil;
    }
    BTLayeredPrefix *prefix = [[[BTLayeredPrefix alloc]
        initWithDirectory:[[directory stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"Run"]
                   layers:@[directory, base] support:_support] autorelease];
    return [prefix joinLayersWithError:error] ? prefix : nil;
}

- (NSDictionary *)infoForNewApplication
{
    return @{ BTWineVersionKey: _version, BTLayerSupportKey: _support,
              BTLayerIdentifierKey: [[NSUUID UUID] UUIDString] };
}

- (BTPrefix *)prefixInResources:(NSString *)resources info:(NSDictionary *)info error:(NSError **)error
{
    NSString *base = [self baseFolderWithError:error];
    if (base == nil) {
        return nil;
    }
    NSString *personal = [[_directory stringByAppendingPathComponent:@"Personal"]
        stringByAppendingPathComponent:[info objectForKey:BTLayerIdentifierKey]];
    return [[[BTLayeredPrefix alloc]
        initWithDirectory:[personal stringByAppendingPathComponent:@"Windows"]
                   layers:@[[personal stringByAppendingPathComponent:@"Changes"],
                            [resources stringByAppendingPathComponent:BTWindowsFolderName], base]
                  support:_support] autorelease];
}

@end
