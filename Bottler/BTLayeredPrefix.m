/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTLayeredPrefix.h"
#import "BTFolderLock.h"
#import "BTLayerFiles.h"
#include "registry.h"

#include <errno.h>
#include <string.h>
#include <unistd.h>

/* Installers write the name into files and settings, which another person has
   to be able to use. */
static NSString * const userName = @"User";

static NSArray *registries(void)
{
    return @[@"system", @"user", @"userdef"];
}

static BOOL fail(NSError **error, const char *reason)
{
    if (error != NULL) {
        *error = [NSError errorWithDomain:BTPrefixErrorDomain code:1 userInfo:@{ NSLocalizedDescriptionKey:
            [NSString stringWithFormat:
                NSLocalizedString(@"The settings of the Windows program cannot be used: %s.", @"Error with the reason"),
                reason] }];
    }
    return NO;
}

@implementation BTLayeredPrefix

- (id)initWithDirectory:(NSString *)directory layers:(NSArray *)layers support:(NSString *)support
{
    self = [super initWithDirectory:directory
                      wineDirectory:[support stringByAppendingPathComponent:@"tree/opt/wine"]];
    if (self != nil) {
        _layers = [layers copy];
        _support = [support copy];
    }
    return self;
}

- (void)dealloc
{
    [_layers release];
    [_support release];
    [super dealloc];
}

- (NSString *)winePath
{
    return [_support stringByAppendingPathComponent:@"bin/wine"];
}

- (NSString *)wineServerPath
{
    return [_support stringByAppendingPathComponent:@"bin/wineserver"];
}

- (NSString *)writableDirectory
{
    return [_layers objectAtIndex:0];
}

- (NSString *)userName
{
    return userName;
}

- (NSArray *)driveFolders
{
    NSMutableArray *folders = [NSMutableArray array];
    for (NSString *layer in _layers) {
        [folders addObject:[layer stringByAppendingPathComponent:@"drive_c"]];
    }
    return folders;
}

/* One layer in the place where Wine sees it: programs of this system see
   the same files there, and nothing is stacked. */
- (BOOL)isOrdinaryFolder
{
    return [_layers isEqual:@[[self directory]]];
}

- (NSString *)listPath
{
    return [[self directory] stringByAppendingPathExtension:@"layers"];
}

- (NSDictionary *)environmentWithBase:(NSDictionary *)base
{
    NSMutableDictionary *environment = [NSMutableDictionary dictionaryWithDictionary:[super environmentWithBase:base]];
    /* Those are scripts for programs outside; Wine finds its own beside it. */
    [environment removeObjectForKey:@"WINELOADER"];
    [environment removeObjectForKey:@"WINESERVER"];
    [environment removeObjectForKey:@"LD_LIBRARY_PATH"];
    [environment removeObjectForKey:@"LD_PRELOAD"];
    [environment setObject:[self listPath] forKey:@"LAYERED_FOLDERS"];
    [environment setObject:userName forKey:@"USER"];
    [environment setObject:NSUserName() forKey:@"LAYERED_FOLDERS_OUTSIDE_USER"];
    return environment;
}

#pragma mark - Registry

/* The registry of the layers from this one down; the caller frees it. */
- (lr_registry_t *)registryNamed:(NSString *)name fromLayer:(NSUInteger)first error:(NSError **)error
{
    const char *reason = NULL;
    NSUInteger number = [_layers count] - 1;
    NSString *path = [[_layers objectAtIndex:number] stringByAppendingPathComponent:name];
    lr_registry_t *whole = lr_read([[path stringByAppendingPathExtension:@"reg"] fileSystemRepresentation], &reason);
    while (whole != NULL && number > first) {
        number--;
        path = [[[_layers objectAtIndex:number] stringByAppendingPathComponent:name] stringByAppendingPathExtension:@"diff"];
        if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
            continue;
        }
        lr_registry_t *difference = lr_read([path fileSystemRepresentation], &reason);
        lr_registry_t *next = difference == NULL ? NULL : lr_apply(whole, difference, &reason);
        lr_free(difference);
        lr_free(whole);
        whole = next;
    }
    if (whole == NULL) {
        fail(error, reason);
    }
    return whole;
}

- (NSString *)wholeRegistryNamed:(NSString *)name
{
    return [[[self writableDirectory] stringByAppendingPathComponent:name] stringByAppendingPathExtension:@"reg"];
}

/* A whole one is also what a crash of the computer left behind. */
- (BOOL)takeRegistryApartWithError:(NSError **)error
{
    if ([_layers count] == 1) {
        return YES;
    }
    for (NSString *name in registries()) {
        NSString *path = [self wholeRegistryNamed:name];
        if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
            continue;
        }
        NSString *kept = [[path stringByDeletingPathExtension] stringByAppendingPathExtension:@"diff"];
        lr_registry_t *lower = [self registryNamed:name fromLayer:1 error:error];
        if (lower == NULL) {
            return NO;
        }
        const char *reason = NULL;
        lr_registry_t *whole = lr_read([path fileSystemRepresentation], &reason);
        lr_registry_t *difference = whole == NULL ? NULL : lr_difference(lower, whole, &reason);
        BOOL ok = difference != NULL && lr_write(difference, [kept fileSystemRepresentation], &reason) == 0;
        if (ok && unlink([path fileSystemRepresentation]) != 0) {
            reason = strerror(errno);
            ok = NO;
        }
        lr_free(difference);
        lr_free(whole);
        lr_free(lower);
        if (!ok) {
            return fail(error, reason);
        }
    }
    return YES;
}

- (BOOL)putRegistryTogetherWithError:(NSError **)error
{
    if ([_layers count] == 1) {
        return YES;
    }
    for (NSString *name in registries()) {
        lr_registry_t *whole = [self registryNamed:name fromLayer:0 error:error];
        const char *reason = NULL;
        BOOL ok = whole != NULL;
        if (ok && lr_write(whole, [[self wholeRegistryNamed:name] fileSystemRepresentation], &reason) != 0) {
            ok = fail(error, reason);
        }
        lr_free(whole);
        if (!ok) {
            return NO;
        }
    }
    return YES;
}

#pragma mark - Layers

/* The drives are layers of their own, named first because the first match
   counts: a link that leads out of the layers would not lead back into them. */
- (BOOL)prepareDrivesWithError:(NSError **)error
{
    NSMutableString *list = [NSMutableString stringWithContentsOfFile:[_support stringByAppendingPathComponent:@"layers.conf"]
                                                             encoding:NSUTF8StringEncoding error:error];
    if (list == nil) {
        return NO;
    }
    if ([self isOrdinaryFolder]) {
        if (![super prepareDrivesWithError:error]) {
            return NO;
        }
    } else {
        NSString *drives = [self drivesFolderWithError:error];
        if (drives == nil) {
            return NO;
        }
        [list appendFormat:@"folder %@/dosdevices\nlayer %@\nfolder %@\n", [self directory], drives, [self directory]];
        for (NSString *layer in _layers) {
            [list appendFormat:@"layer %@\n", layer];
        }
    }
    return [list writeToFile:[self listPath] atomically:YES encoding:NSUTF8StringEncoding error:error];
}

- (BOOL)joinLayersWithError:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    return [fm createDirectoryAtPath:[self directory] withIntermediateDirectories:YES attributes:nil error:error]
        && [fm createDirectoryAtPath:[[self writableDirectory] stringByAppendingPathComponent:@"drive_c"]
         withIntermediateDirectories:YES attributes:nil error:error]
        && [self takeRegistryApartWithError:error]
        && [self putRegistryTogetherWithError:error]
        && [self prepareDrivesWithError:error];
}

- (BOOL)sealWithError:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    return [self takeRegistryApartWithError:error]
        && [fm removeItemAtPath:[self directory] error:error]
        && [fm removeItemAtPath:[self listPath] error:error];
}

#pragma mark - Programs of this system

/* The same place with nothing stacked in it. */
- (BTLayeredPrefix *)ordinaryFolder
{
    BTLayeredPrefix *folder = [[[BTLayeredPrefix alloc] initWithDirectory:[self directory] layers:@[[self directory]]
                                                                  support:_support] autorelease];
    [folder setHiddenLibraries:[self hiddenLibraries]];
    return folder;
}

- (BTPrefix *)ordinaryFolderWithError:(NSError **)error
{
    if ([self isOrdinaryFolder]) {
        return self;
    }
    /* Wine writes the registry when its server ends. */
    [self stop];
    BTLayeredPrefix *folder = [self ordinaryFolder];
    return ([[NSFileManager defaultManager] removeItemAtPath:[self directory] error:error]
            && [BTLayerFiles copyLayers:_layers toFolder:[self directory] error:error]
            && [folder joinLayersWithError:error]) ? folder : nil;
}

- (BOOL)leaveOrdinaryFolderKeepingChanges:(BOOL)keepsChanges error:(NSError **)error
{
    if ([self isOrdinaryFolder]) {
        return YES;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *layer = [self writableDirectory];
    NSString *changed = [layer stringByAppendingPathExtension:@"changed"];
    NSArray *below = [_layers subarrayWithRange:NSMakeRange(1, [_layers count] - 1)];
    /* What an interrupted one left. */
    [fm removeItemAtPath:changed error:NULL];
    /* The drives are named after the folder they belong to, and both
       folders go. */
    return (!keepsChanges
            || ([BTLayerFiles moveChangesOfFolder:[self directory] fromLayers:below toLayer:changed error:error]
                && [self removeDrivesWithError:error]
                && [fm removeItemAtPath:layer error:error]
                && [fm moveItemAtPath:changed toPath:layer error:error]))
        && [[self ordinaryFolder] removeDrivesWithError:error]
        && [fm removeItemAtPath:[self directory] error:error]
        && [self joinLayersWithError:error];
}

- (BOOL)createWithError:(NSError **)error
{
    return [self joinLayersWithError:error] && [super createWithError:error];
}

- (BOOL)finishWithPersonalFolders:(NSDictionary *)pathsByName error:(NSError **)error
{
    NSString *home = [[[self driveFolders] objectAtIndex:0] stringByAppendingPathComponent:
        [@"users" stringByAppendingPathComponent:userName]];
    for (NSString *name in pathsByName) {
        NSString *folder = [home stringByAppendingPathComponent:name];
        if ([[NSFileManager defaultManager] fileExistsAtPath:folder]
            && ![self emptyFolder:folder into:[pathsByName objectForKey:name] error:error]) {
            return NO;
        }
    }
    return [self sealWithError:error];
}

- (BTFolderLock *)lockWithError:(NSError **)error
{
    return [BTFolderLock lockForFolder:[[self directory] stringByDeletingLastPathComponent] keepWaiting:nil error:error];
}

- (BOOL)prepareForStartWithError:(NSError **)error
{
    BTFolderLock *lock = [self lockWithError:error];
    if (lock == nil) {
        return NO;
    }
    NSString *home = [[self writableDirectory] stringByAppendingPathComponent:
        [@"drive_c/users" stringByAppendingPathComponent:userName]];
    BOOL ok = [self isRunning]
        || ([self joinLayersWithError:error]
            && [self useScreenScaleWithError:error]
            && [[NSFileManager defaultManager] createDirectoryAtPath:home withIntermediateDirectories:YES
                                                          attributes:nil error:error]
            && [self linkPersonalFolders:[BTPrefix personalFolders] error:error]);
    [lock unlock];
    return ok;
}

- (BOOL)finishAfterEndWithError:(NSError **)error
{
    BTFolderLock *lock = [self lockWithError:error];
    if (lock == nil) {
        return NO;
    }
    /* Another start of the same application goes on: it will do this. */
    BOOL ok = [self isRunning] || [self takeRegistryApartWithError:error];
    [lock unlock];
    return ok;
}

@end
