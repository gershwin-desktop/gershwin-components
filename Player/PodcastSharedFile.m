/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PodcastSharedFile.h"

static NSString *storageDirectory = nil;

NSString *PodcastStorageDirectory(void)
{
    if (storageDirectory) {
        return storageDirectory;
    }
    NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
    NSString *base = [dirs count] > 0 ? [dirs objectAtIndex:0]
        : [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support"];
    return [base stringByAppendingPathComponent:@"Podcasts"];
}

void PodcastSetStorageDirectory(NSString *directory)
{
    [storageDirectory release];
    storageDirectory = [directory copy];
}

NSString *PodcastStorageFile(NSString *name)
{
    return [PodcastStorageDirectory() stringByAppendingPathComponent:name];
}

NSString *PodcastStorageFileAdopting(NSString *name, NSString *oldPath)
{
    NSString *path = PodcastStorageFile(name);
    NSFileManager *fm = [NSFileManager defaultManager];
    if (oldPath && ![fm fileExistsAtPath:path] && [fm fileExistsAtPath:oldPath]) {
        [fm createDirectoryAtPath:PodcastStorageDirectory() withIntermediateDirectories:YES
                       attributes:nil error:NULL];
        [fm copyItemAtPath:oldPath toPath:path error:NULL];
    }
    return path;
}

id PodcastMergeChanges(id base, id mine, id theirs)
{
    BOOL lists = [mine isKindOfClass:[NSDictionary class]] && [theirs isKindOfClass:[NSDictionary class]];
    if (!lists) {
        // A value changed here wins; else what the other left
        BOOL changedHere = !(mine == base || [mine isEqual:base]);
        return changedHere ? mine : theirs;
    }
    NSDictionary *was = [base isKindOfClass:[NSDictionary class]] ? base : nil;
    NSMutableDictionary *merged = [NSMutableDictionary dictionaryWithDictionary:theirs];
    NSMutableSet *keys = [NSMutableSet setWithArray:[mine allKeys]];
    [keys addObjectsFromArray:[was allKeys]];
    for (id key in keys) {
        id b = [was objectForKey:key];
        id m = [mine objectForKey:key];
        id t = [theirs objectForKey:key];
        if (m == nil) {
            if (b != nil) {
                // Removed here: gone, unless the other changed it since
                if (t == nil || [t isEqual:b]) {
                    [merged removeObjectForKey:key];
                }
            }
            continue;
        }
        id value = t ? PodcastMergeChanges(b, m, t) : ((b == nil || ![m isEqual:b]) ? m : nil);
        if (value) {
            [merged setObject:value forKey:key];
        }
    }
    return merged;
}

static NSDictionary *stampOfFile(NSString *path)
{
    NSDictionary *a = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
    if (a == nil) {
        return [NSDictionary dictionary];
    }
    NSMutableDictionary *s = [NSMutableDictionary dictionary];
    [s setValue:[a fileModificationDate] forKey:@"date"];
    [s setValue:[NSNumber numberWithUnsignedLongLong:[a fileSize]] forKey:@"size"];
    [s setValue:[a objectForKey:NSFileSystemFileNumber] forKey:@"inode"];
    return s;
}

static id parse(NSData *data)
{
    if (data == nil) {
        return nil;
    }
    id plist = [NSPropertyListSerialization propertyListWithData:data
                                                         options:NSPropertyListMutableContainersAndLeaves
                                                          format:NULL error:NULL];
    return [plist isKindOfClass:[NSDictionary class]] || [plist isKindOfClass:[NSArray class]] ? plist : nil;
}

@implementation PodcastSharedFile

@synthesize path = _path;
@synthesize format = _format;

- (instancetype)initWithPath:(NSString *)path
{
    if ((self = [super init])) {
        _path = [path copy];
        _format = NSPropertyListXMLFormat_v1_0;
    }
    return self;
}

- (void)dealloc
{
    [_path release];
    [_base release];
    [_stamp release];
    [super dealloc];
}

- (id)read
{
    // The stamp first: a write meanwhile is then noticed next time
    NSDictionary *stamp = stampOfFile(_path);
    NSData *data = [NSData dataWithContentsOfFile:_path];
    id plist = parse(data);
    [_stamp release];
    _stamp = [stamp retain];
    [_base release];
    _base = plist ? [data retain] : nil;
    return plist;
}

- (id)save:(id)mine
{
    id written = mine;
    if ([self changedOnDisk]) {
        id theirs = parse([NSData dataWithContentsOfFile:_path]);
        if (theirs) {
            written = PodcastMergeChanges(parse(_base), mine, theirs);
        }
    }
    [[NSFileManager defaultManager] createDirectoryAtPath:[_path stringByDeletingLastPathComponent]
                              withIntermediateDirectories:YES attributes:nil error:NULL];
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:written
                                                              format:_format
                                                             options:0 error:NULL];
    if (data == nil || ![data writeToFile:_path atomically:YES]) {
        return nil;
    }
    [_stamp release];
    _stamp = [stampOfFile(_path) retain];
    [_base release];
    _base = [data retain];
    // Objects of the caller's own, apart from what is merged next time
    return parse(data);
}

- (BOOL)changedOnDisk
{
    return ![stampOfFile(_path) isEqual:_stamp ?: [NSDictionary dictionary]];
}

@end
