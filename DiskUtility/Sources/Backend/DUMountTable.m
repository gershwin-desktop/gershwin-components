/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUMountTable.h"
#import "DUErrors.h"
#import "DUProcessRunner.h"
#import "DUStorageObject.h"

#if !defined(__linux__)
#include <sys/param.h>
#include <sys/mount.h>
#if defined(__NetBSD__)
#include <sys/types.h>
#include <sys/statvfs.h>
#endif
#endif

@implementation DUMount
@end

// /proc/self/mounts escapes space, tab, newline and backslash as octal.
#if defined(__linux__)
static NSString *Unescape(NSString *field)
{
    NSMutableData *bytes = [NSMutableData data];
    const char *in = field.UTF8String;
    for (size_t i = 0; in[i] != '\0'; i++) {
        char c = in[i];
        if (c == '\\' && in[i + 1] && in[i + 2] && in[i + 3]) {
            c = (char)(((in[i + 1] - '0') << 6) | ((in[i + 2] - '0') << 3) |
                       (in[i + 3] - '0'));
            i += 3;
        }
        [bytes appendBytes:&c length:1];
    }
    return [[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding];
}
#endif

static BOOL Matches(NSString *pattern, NSString *text)
{
    return [text rangeOfString:pattern
                       options:NSRegularExpressionSearch].location !=
        NSNotFound;
}

// Whether device is node or one of its partitions. A disk name ending in a
// digit needs a separator or a letter, so that da1 never takes da10.
static BOOL DeviceIsOnNode(NSString *device, NSString *node)
{
    if ([device isEqualToString:node]) {
        return YES;
    }
    if (node.length == 0 || ![device hasPrefix:node]) {
        return NO;
    }
    NSString *rest = [device substringFromIndex:node.length];
    BOOL digitName = Matches(@"[0-9]$", node);
    return Matches(digitName ? @"^([ps][0-9]+[a-z]?|[a-p])$" : @"^[0-9]+$",
                   rest);
}

static BOOL IsInside(NSString *path, NSString *directory)
{
    return [path hasPrefix:[directory isEqualToString:@"/"]
                               ? directory
                               : [directory stringByAppendingString:@"/"]];
}

@implementation DUMountTable

+ (NSArray<NSString *> *)devicesForSource:(NSString *)source
                               mountPoint:(NSString *)mountPoint
                           filesystemType:(NSString *)filesystemType
                                  aliases:(NSDictionary<NSString *,
                                                        NSArray *> *)aliases
                             commandLines:(NSArray<NSString *> *)commandLines
{
    if ([source hasPrefix:@"/dev/"] &&
        ![source isEqualToString:@"/dev/fuse"]) {
        NSString *node = [source stringByResolvingSymlinksInPath];
        return aliases[source] ?: aliases[node] ?: @[ node ];
    }
    NSString *type = filesystemType.lowercaseString;
    if ([type rangeOfString:@"fuse"].location == NSNotFound &&
        [type rangeOfString:@"puffs"].location == NSNotFound) {
        return @[];
    }
    // Where FUSE names no device, only the daemon's command line does. ps
    // quotes nothing, so the mount point has to be followed by the options
    // or the end, or "/media/My" would also match "/media/My Disk".
    NSString *word = [@" " stringByAppendingString:mountPoint];
    for (NSString *line in commandLines) {
        NSString *padded = [line stringByAppendingString:@" -"];
        if ([padded rangeOfString:[word stringByAppendingString:@" -"]]
                .location == NSNotFound) {
            continue;
        }
        for (NSString *token in [line componentsSeparatedByString:@" "]) {
            if ([token hasPrefix:@"/dev/"] &&
                ![token isEqualToString:@"/dev/fuse"]) {
                return aliases[token] ?: @[ token ];
            }
        }
    }
    return @[];
}

// Names that stand for other device nodes.
+ (NSDictionary<NSString *, NSArray *> *)currentAliases:
    (NSArray<DUMount *> *)table
{
    NSMutableDictionary<NSString *, NSArray *> *aliases =
        [NSMutableDictionary dictionary];
#if defined(__linux__)
    // A mapped (LUKS, LVM) device holds the partitions below it.
    for (DUMount *mount in table) {
        NSString *node = [mount.source stringByResolvingSymlinksInPath];
        NSString *slaves = [NSString stringWithFormat:
            @"/sys/class/block/%@/slaves", node.lastPathComponent];
        NSArray *names = [NSFileManager.defaultManager
            contentsOfDirectoryAtPath:slaves error:NULL];
        if (names.count == 0) {
            continue;
        }
        NSMutableArray *devices = [NSMutableArray arrayWithObject:node];
        for (NSString *name in names) {
            [devices addObject:[@"/dev/" stringByAppendingString:name]];
        }
        aliases[node] = devices;
    }
#elif defined(__FreeBSD__)
    // GEOM labels (gpt/x, ufs/x) are device nodes of their own.
    DUProcessResult *result = [DUProcessRunner
        runExecutable:@"/sbin/glabel"
            arguments:@[ @"status", @"-s" ]
                error:NULL];
    for (NSString *line in
         [result.standardOutput componentsSeparatedByString:@"\n"]) {
        NSArray *words = [[line componentsSeparatedByCharactersInSet:
            NSCharacterSet.whitespaceCharacterSet]
            filteredArrayUsingPredicate:
                [NSPredicate predicateWithFormat:@"length > 0"]];
        if (words.count >= 3) {
            aliases[[@"/dev/" stringByAppendingString:words[0]]] =
                @[ [@"/dev/" stringByAppendingString:words.lastObject] ];
        }
    }
#endif
    return aliases;
}

+ (NSArray<DUMount *> *)currentMounts:(NSError **)error
{
    NSMutableArray<DUMount *> *table = [NSMutableArray array];
    void (^add)(NSString *, NSString *, NSString *) =
        ^(NSString *source, NSString *point, NSString *type) {
            DUMount *mount = [[DUMount alloc] init];
            mount.source = source;
            mount.mountPoint = point;
            mount.filesystemType = type;
            [table addObject:mount];
        };
#if defined(__linux__)
    NSString *text = [NSString stringWithContentsOfFile:@"/proc/self/mounts"
                                               encoding:NSUTF8StringEncoding
                                                  error:NULL];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSArray<NSString *> *fields = [line componentsSeparatedByString:@" "];
        if (fields.count >= 3) {
            add(Unescape(fields[0]), Unescape(fields[1]), fields[2]);
        }
    }
#else
#if defined(__NetBSD__)
    struct statvfs *entries = NULL;
#else
    struct statfs *entries = NULL;
#endif
    // getmntinfo(3) returns a static buffer.
    @synchronized(self) {
        int count = getmntinfo(&entries, MNT_NOWAIT);
        for (int i = 0; i < count; i++) {
            add(@(entries[i].f_mntfromname), @(entries[i].f_mntonname),
                @(entries[i].f_fstypename));
        }
    }
#endif
    if (table.count == 0) {
        if (error != NULL) {
            *error = DUErrorMake(DUErrorUnmountError,
                                 NSLocalizedString(@"The list of mounted "
                                                   @"volumes could not be "
                                                   @"read.", nil));
        }
        return nil;
    }

    NSArray<NSString *> *commandLines = @[];
    for (DUMount *mount in table) {
        if ([mount.filesystemType rangeOfString:@"fuse"].location !=
                NSNotFound &&
            ![mount.source hasPrefix:@"/dev/da"] &&
            ![mount.source hasPrefix:@"/dev/sd"]) {
            DUProcessResult *ps = [DUProcessRunner
                runExecutable:@"/bin/ps"
                    arguments:@[ @"-axww", @"-o", @"command" ]
                        error:NULL];
            commandLines =
                [ps.standardOutput componentsSeparatedByString:@"\n"] ?: @[];
            break;
        }
    }
    NSDictionary *aliases = [self currentAliases:table];
    for (DUMount *mount in table) {
        mount.devices = [self devicesForSource:mount.source
                                    mountPoint:mount.mountPoint
                                filesystemType:mount.filesystemType
                                       aliases:aliases
                                  commandLines:commandLines];
    }
    return table;
}

+ (NSDictionary<NSString *, NSDictionary *> *)currentTableByDevice
{
    NSMutableDictionary<NSString *, NSDictionary *> *byDevice =
        [NSMutableDictionary dictionary];
    for (DUMount *mount in [self currentMounts:NULL]) {
        for (NSString *device in mount.devices) {
            byDevice[device] = @{ @"mountPoint" : mount.mountPoint,
                                  @"fstype" : mount.filesystemType };
        }
    }
    return byDevice;
}

+ (NSArray<NSString *> *)nodesOfObject:(DUStorageObject *)object
{
    NSMutableArray<NSString *> *nodes = [NSMutableArray array];
    if (object.backendPath.length > 0) {
        [nodes addObject:object.backendPath];
    }
    for (DUStorageObject *child in object.children) {
        [nodes addObjectsFromArray:[self nodesOfObject:child]];
    }
    return nodes;
}

+ (NSArray<DUMount *> *)mountsOfNodes:(NSArray<NSString *> *)nodes
                              inTable:(NSArray<DUMount *> *)table
{
    NSMutableArray<NSString *> *points = [NSMutableArray array];
    for (DUMount *mount in table) {
        for (NSString *device in mount.devices) {
            for (NSString *node in nodes) {
                if (DeviceIsOnNode(device, node)) {
                    [points addObject:mount.mountPoint];
                }
            }
        }
    }
    NSMutableArray<DUMount *> *found = [NSMutableArray array];
    // Backwards, so that the later of two mounts on one point comes first.
    for (DUMount *mount in table.reverseObjectEnumerator) {
        for (NSString *point in points) {
            if ([mount.mountPoint isEqualToString:point] ||
                IsInside(mount.mountPoint, point)) {
                [found addObject:mount];
                break;
            }
        }
    }
    [found sortWithOptions:NSSortStable
           usingComparator:^NSComparisonResult(DUMount *a, DUMount *b) {
        NSUInteger la = a.mountPoint.length, lb = b.mountPoint.length;
        return la == lb ? NSOrderedSame
                        : (la > lb ? NSOrderedAscending : NSOrderedDescending);
    }];
    return found;
}

+ (NSError *)failureForMount:(DUMount *)mount result:(DUProcessResult *)result
{
    BOOL busy = [result.standardError
        rangeOfString:@"busy" options:NSCaseInsensitiveSearch].location !=
        NSNotFound;
    NSString *message = [NSString stringWithFormat:
        busy ? NSLocalizedString(@"The volume \"%@\" is in use. Close the "
                                 @"files and applications using it and try "
                                 @"again.", nil)
             : NSLocalizedString(@"The volume \"%@\" could not be unmounted.",
                                 nil),
        mount.mountPoint.lastPathComponent];
    return [NSError errorWithDomain:DUStorageErrorDomain
                               code:busy ? DUErrorDeviceBusy
                                         : DUErrorUnmountError
                           userInfo:@{
        NSLocalizedDescriptionKey : message,
        kDUBackendDetailKey : result.standardError ?: @"",
    }];
}

+ (NSError *)unmountNodes:(NSArray<NSString *> *)nodes
                   reader:(DUMountReader)reader
                unmounter:(DUUnmounter)unmounter
{
    NSUInteger before = NSUIntegerMax;
    DUProcessResult *last = nil;
    for (;;) {
        NSError *error = nil;
        NSArray<DUMount *> *table = reader(&error);
        if (table == nil) {
            return error;
        }
        NSArray<DUMount *> *targets = [self mountsOfNodes:nodes inTable:table];
        if (targets.count == 0) {
            return nil;
        }
        // Refused before anything else is detached from under the system.
        for (DUMount *mount in targets) {
            if ([mount.mountPoint isEqualToString:@"/"]) {
                return DUErrorMake(DUErrorDeviceBusy,
                                   NSLocalizedString(@"The disk the system "
                                                     @"runs from cannot be "
                                                     @"unmounted.", nil));
            }
        }
        // A tool that reports success without detaching would loop forever.
        if (targets.count >= before) {
            return [self failureForMount:targets.firstObject result:last];
        }
        before = targets.count;
        for (DUMount *mount in targets) {
            last = unmounter(mount);
            if (last == nil || !last.exitedNormally ||
                ![last exitedWithStatus:0] || last.timedOut) {
                // It may have gone on its own (an automounter, a pulled
                // stick); only what is still there is a failure.
                NSArray *now = reader(&error);
                if (now == nil) {
                    return error;
                }
                for (DUMount *still in [self mountsOfNodes:nodes
                                                   inTable:now]) {
                    if ([still.mountPoint
                            isEqualToString:mount.mountPoint]) {
                        return [self failureForMount:mount result:last];
                    }
                }
                break;
            }
        }
    }
}

@end
