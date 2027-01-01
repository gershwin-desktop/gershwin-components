/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTLayeredStore.h"
#import "BTAdministrator.h"
#import "BTBundleKeys.h"
#import "BTFolderLock.h"
#import "BTLayeredPrefix.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* For the shell. */
static NSString *quoted(NSString *text)
{
    return [NSString stringWithFormat:@"'%@'", [text stringByReplacingOccurrencesOfString:@"'" withString:@"'\\''"]];
}

@implementation BTLayeredStore

- (id)initWithDirectory:(NSString *)directory systemDirectory:(NSString *)systemDirectory
                version:(NSString *)version libraries:(NSString *)libraries
{
    self = [super initWithDirectory:directory version:version];
    if (self != nil) {
        _libraries = [libraries copy];
        _systemDirectory = [systemDirectory copy];
        [self useDirectory:directory];
        if (![self isInstalled]) {
            [self useDirectory:systemDirectory];
            if (![self isInstalled]) {
                [self useDirectory:directory];
            }
        }
    }
    return self;
}

- (void)useDirectory:(NSString *)directory
{
    [_support autorelease];
    _support = [[[directory stringByAppendingPathComponent:@"Layers"]
        stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%@", _version, _libraries]] retain];
}

- (BOOL)isSystemwide
{
    return [_support hasPrefix:[_systemDirectory stringByAppendingString:@"/"]];
}

- (void)installWithAdministrator:(BTAdministrator *)administrator
{
    [_administrator autorelease];
    _administrator = [administrator retain];
    [self useDirectory:administrator != nil ? _systemDirectory : _directory];
}

/* The person's own comes first. */
- (NSString *)baseFolder
{
    for (NSString *directory in @[_directory, _systemDirectory]) {
        NSString *base = [self baseFolderInDirectory:directory];
        if ([[NSFileManager defaultManager] fileExistsAtPath:base]) {
            return base;
        }
    }
    return nil;
}

- (NSString *)baseFolderInDirectory:(NSString *)directory
{
    return [[directory stringByAppendingPathComponent:@"Base"] stringByAppendingPathComponent:_version];
}

- (BOOL)isReady
{
    return [super isReady] && [self baseFolder] != nil;
}

- (NSString *)newestLoader
{
    for (NSString *folder in _sourceFolders) {
        NSString *loader = [folder stringByAppendingPathComponent:@"loader"];
        if ([[NSFileManager defaultManager] fileExistsAtPath:loader]) {
            return loader;
        }
    }
    return nil;
}

- (BOOL)isOutdated
{
    NSString *loader = [self newestLoader];
    return loader != nil && ![[NSFileManager defaultManager]
        contentsEqualAtPath:loader andPath:[_support stringByAppendingPathComponent:@"loader"]];
}

- (NSArray *)partsWithError:(NSError **)error
{
    NSArray *wine = [super partsWithError:error];
    NSArray *packages = wine == nil ? nil
        : [self partsFromSourceNamed:@"Libraries.plist" version:_libraries key:@"Packages" error:error];
    return packages == nil ? nil : [wine arrayByAddingObjectsFromArray:packages];
}

- (NSArray *)sources
{
    NSString *list = [self sourceNamed:@"Libraries.plist" version:_libraries];
    return list == nil ? [super sources] : [[super sources] arrayByAddingObjectsFromArray:
        @[list, [[list stringByDeletingPathExtension] stringByAppendingPathExtension:@"sites"]]];
}

- (void)dealloc
{
    [_libraries release];
    [_support release];
    [_systemDirectory release];
    [_administrator release];
    [super dealloc];
}

- (NSString *)wineDirectory
{
    return [self wineFolderInFolder:_support];
}

- (NSString *)installedFolder
{
    return _support;
}

/* Without the loader, which a newer Bottler replaces. */
- (NSString *)recordedFolder
{
    return [_support stringByAppendingPathComponent:@"tree"];
}

- (NSString *)wineFolderInFolder:(NSString *)folder
{
    return [folder stringByAppendingPathComponent:@"tree/opt/wine"];
}

#pragma mark - Installation

/* A Debian package is an ar archive; its files are in one of the members. */
- (BOOL)unpackFiles:(NSArray *)names ofPackage:(NSString *)package intoFolder:(NSString *)folder error:(NSError **)error
{
    NSData *data = [NSData dataWithContentsOfFile:package options:NSDataReadingMappedAlways error:error];
    NSUInteger position = 8;
    if (data == nil) {
        return NO;
    }
    while (position + 60 <= [data length]) {
        char header[61] = { 0 };
        [data getBytes:header range:NSMakeRange(position, 60)];
        long long size = strtoll(header + 48, NULL, 10);
        position += 60;
        if (size < 0 || (unsigned long long)size > [data length] - position) {
            break;
        }
        if (strncmp(header, "data.tar.xz ", 12) == 0 || strncmp(header, "data.tar.xz/", 12) == 0) {
            NSString *archive = [folder stringByAppendingPathExtension:@"tar.xz"];
            NSMutableArray *members = [NSMutableArray array];
            for (NSString *name in names) {
                [members addObject:[@"./" stringByAppendingString:name]];
            }
            return [[data subdataWithRange:NSMakeRange(position, (NSUInteger)size)]
                       writeToFile:archive options:0 error:error]
                && [self unpackArchive:archive files:members intoFolder:folder error:error];
        }
        position += (NSUInteger)(size + size % 2);
    }
    if (error != NULL) {
        *error = [NSError errorWithDomain:BTWineStoreErrorDomain code:BTWineStoreErrorUnpack userInfo:
            @{ NSLocalizedDescriptionKey: [NSString stringWithFormat:
                NSLocalizedString(@"The archive \"%@\" does not hold what was expected.", @"Error with a file name"),
                [package lastPathComponent]] }];
    }
    return NO;
}

- (BOOL)checkResult:(int)result path:(NSString *)path error:(NSError **)error
{
    if (result == 0) {
        return YES;
    }
    if (error != NULL) {
        *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:
            @{ NSLocalizedDescriptionKey: [NSString stringWithFormat:@"%@: %s", path, strerror(errno)] }];
    }
    return NO;
}

- (BOOL)addPart:(NSDictionary *)part archive:(NSString *)archive toFolder:(NSString *)folder
      workFolder:(NSString *)work error:(NSError **)error
{
    NSArray *files = [part objectForKey:@"Files"];
    if (files == nil) {
        return [super addPart:part archive:archive toFolder:folder workFolder:work error:error];
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    NSDictionary *links = [part objectForKey:@"Links"];
    NSMutableDictionary *members = [NSMutableDictionary dictionaryWithObjects:files forKeys:files];
    [members addEntriesFromDictionary:links];
    NSString *unpacked = [work stringByAppendingPathComponent:@"package"];
    NSString *tree = [folder stringByAppendingPathComponent:@"tree"];
    BOOL ok = [self unpackFiles:[[NSSet setWithArray:[members allValues]] allObjects] ofPackage:archive
                     intoFolder:unpacked error:error];
    for (NSString *name in members) {
        NSString *path = [tree stringByAppendingPathComponent:name];
        /* One file with several names, because the languages have the same
           contents hundreds of times. */
        ok = ok && [fm createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                 withIntermediateDirectories:YES attributes:nil error:error]
            && [self checkResult:link([[unpacked stringByAppendingPathComponent:[members objectForKey:name]]
                                          fileSystemRepresentation], [path fileSystemRepresentation])
                            path:path error:error];
    }
    return ok && [fm removeItemAtPath:unpacked error:error] && [fm removeItemAtPath:archive error:error];
}

/* The start of every list of layers; Layers/Loader/layers.c says what it means. */
- (NSString *)layerSettings
{
    NSString *tree = [self recordedFolder];
    NSString *wine = [self wineDirectory];
    NSMutableString *text = [NSMutableString stringWithFormat:@"root %@\nsites %@/sites\n", tree, tree];
    for (NSString *path in @[@"/usr/share/libdrm", @"/usr/share/fontconfig", @"/usr/share/drirc.d", @"/usr/share/alsa",
                             @"/usr/share/X11", @"/lib", @"/lib64", @"/usr/lib", @"/usr/lib64", @"/usr/local/lib",
                             @"/etc/ld.so.cache", @"/etc/ld.so.preload", @"/etc/nsswitch.conf", @"/etc/vulkan",
                             @"/usr/share/vulkan", @"/usr/share/glvnd"]) {
        [text appendFormat:@"own %@\n", path];
    }
    [text appendFormat:@"programs %@\nstarter %@/lib/wine/x86_64-unix/wine-preloader\n", wine, wine];
    return text;
}

- (BOOL)copyLoaderToPath:(NSString *)path error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtPath:path error:NULL];
    return [fm copyItemAtPath:[self newestLoader] toPath:path error:error]
        && [fm setAttributes:@{ NSFilePosixPermissions: @0755 } ofItemAtPath:path error:error];
}

/* In one step, since programs may be running. */
- (BOOL)replaceLoaderWithError:(NSError **)error
{
    NSString *path = [_support stringByAppendingPathComponent:@"loader"];
    if (_administrator != nil) {
        NSString *copy = [_directory stringByAppendingPathComponent:@".loader"];
        return [[NSFileManager defaultManager] createDirectoryAtPath:_directory withIntermediateDirectories:YES
                                                          attributes:nil error:error]
            && [self copyLoaderToPath:copy error:error]
            && [_administrator moveItemAtPath:copy toPath:path error:error];
    }
    NSString *partial = [path stringByAppendingPathExtension:@"new"];
    return [self copyLoaderToPath:partial error:error]
        && [self checkResult:rename([partial fileSystemRepresentation], [path fileSystemRepresentation])
                        path:path error:error];
}

- (BOOL)completeFolder:(NSString *)folder error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *source = [self sourceNamed:@"Libraries.plist" version:_libraries];
    NSDictionary *list = [NSDictionary dictionaryWithContentsOfFile:source];
    NSMutableDictionary *files = [NSMutableDictionary dictionary];
    for (NSString *name in [list objectForKey:@"Settings"]) {
        [files setObject:[[list objectForKey:@"Settings"] objectForKey:name]
                  forKey:[@"tree" stringByAppendingPathComponent:name]];
    }
    [files setObject:[self layerSettings] forKey:@"layers.conf"];
    for (NSString *name in @[@"wine", @"wineserver"]) {
        NSString *program = [[self wineDirectory] stringByAppendingFormat:@"/bin/%@", name];
        [files setObject:[NSString stringWithFormat:@"#!/bin/sh\nexec %@ %@ \"$@\"\n",
                             quoted([_support stringByAppendingPathComponent:@"loader"]), quoted(program)]
                  forKey:[@"bin" stringByAppendingPathComponent:name]];
    }
    for (NSString *name in files) {
        NSString *path = [folder stringByAppendingPathComponent:name];
        if (![fm createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                 withIntermediateDirectories:YES attributes:nil error:error]
            || ![[files objectForKey:name] writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:error]
            || ([name hasPrefix:@"bin/"]
                && ![fm setAttributes:@{ NSFilePosixPermissions: @0755 } ofItemAtPath:path error:error])) {
            return NO;
        }
    }
    return [fm copyItemAtPath:[[source stringByDeletingPathExtension] stringByAppendingPathExtension:@"sites"]
                       toPath:[folder stringByAppendingPathComponent:@"tree/sites"] error:error]
        && [self copyLoaderToPath:[folder stringByAppendingPathComponent:@"loader"] error:error];
}

- (BOOL)placeFolder:(NSString *)folder error:(NSError **)error
{
    if (_administrator == nil) {
        return [super placeFolder:folder error:error];
    }
    /* Sizes and times stay the same on the way. */
    return [self recordFolder:[folder stringByAppendingPathComponent:@"tree"]
                       inFile:[folder stringByAppendingPathComponent:@"tree.files"] error:error]
        && [_administrator moveItemAtPath:folder toPath:_support error:error];
}

#pragma mark - Applications

/* Made in the person's folder, wherever it goes from there. */
- (BOOL)makeBaseFolderWithError:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *all = [_directory stringByAppendingPathComponent:@"Base"];
    BTFolderLock *lock = [BTFolderLock lockForFolder:all keepWaiting:nil error:error];
    if (lock == nil) {
        return NO;
    }
    BOOL ok = [self baseFolder] != nil;
    if (!ok) {
        NSString *work = [all stringByAppendingPathComponent:@".making"];
        NSString *layer = [work stringByAppendingPathComponent:@"Windows"];
        NSString *base = [self baseFolderInDirectory:_administrator != nil ? _systemDirectory : _directory];
        BTLayeredPrefix *prefix = [[[BTLayeredPrefix alloc] initWithDirectory:[work stringByAppendingPathComponent:@"Run"]
                                                                       layers:@[layer] support:_support] autorelease];
        /* What an interrupted one left. */
        [fm removeItemAtPath:work error:NULL];
        /* What waits for the next start would otherwise be done again in
           every layer above. */
        ok = [prefix createWithError:error] && [prefix restartWithError:error] && [prefix sealWithError:error]
            && (_administrator != nil ? [_administrator moveItemAtPath:layer toPath:base error:error]
                : [fm moveItemAtPath:layer toPath:base error:error]);
        [fm removeItemAtPath:work error:NULL];
    }
    [lock unlock];
    return ok;
}

- (BOOL)prepareWithError:(NSError **)error
{
    return (![self isOutdated] || [self replaceLoaderWithError:error])
        && ([self baseFolder] != nil || [self makeBaseFolderWithError:error]);
}

- (BTPrefix *)freshPrefixInDirectory:(NSString *)directory error:(NSError **)error
{
    BTLayeredPrefix *prefix = [[[BTLayeredPrefix alloc]
        initWithDirectory:[[directory stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"Run"]
                   layers:@[directory, [self baseFolder]] support:_support] autorelease];
    return [prefix joinLayersWithError:error] ? prefix : nil;
}

- (NSDictionary *)infoForNewApplication
{
    return @{ BTWineVersionKey: _version, BTLibrariesVersionKey: _libraries,
              BTLayerIdentifierKey: [[NSUUID UUID] UUIDString] };
}

- (BTPrefix *)prefixInResources:(NSString *)resources info:(NSDictionary *)info error:(NSError **)error
{
    (void)error;
    NSString *personal = [[_directory stringByAppendingPathComponent:@"Personal"]
        stringByAppendingPathComponent:[info objectForKey:BTLayerIdentifierKey]];
    return [[[BTLayeredPrefix alloc]
        initWithDirectory:[personal stringByAppendingPathComponent:@"Windows"]
                   layers:@[[personal stringByAppendingPathComponent:@"Changes"],
                            [resources stringByAppendingPathComponent:BTWindowsFolderName], [self baseFolder]]
                  support:_support] autorelease];
}

@end
