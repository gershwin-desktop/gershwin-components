/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#if defined(__linux__)

#import "DULinuxEjectedDisks.h"

#import "DUParsing.h"

#import <sys/stat.h>

static NSString *const kEjectedDisksKey = @"EjectedDisks";
static NSMutableDictionary<NSString *, NSString *> *gEmptyDisks = nil;

@implementation DULinuxEjectedDisks

+ (void)initialize
{
    if (self == [DULinuxEjectedDisks class]) {
        gEmptyDisks = [[NSMutableDictionary alloc] init];
    }
}

+ (void)noteEmpty:(NSString *)devicePath
{
    NSString *mark = [self markOf:devicePath];
    @synchronized(self) {
        gEmptyDisks[devicePath] = mark ?: @"";
    }
}

+ (void)noteContent:(NSString *)devicePath
{
    if (devicePath.length == 0) {
        return;
    }
    @synchronized(self) {
        [gEmptyDisks removeObjectForKey:devicePath];
    }
}

+ (BOOL)isEmpty:(NSString *)devicePath
{
    if (devicePath.length == 0) {
        return NO;
    }
    NSString *mark = [self markOf:devicePath];
    @synchronized(self) {
        return mark != nil && [gEmptyDisks[devicePath] isEqual:mark];
    }
}

// The kernel makes a new directory each time a disk is plugged in, while the
// name of the disk may be the same as before.
+ (NSString *)markOf:(NSString *)devicePath
{
    NSString *directory = [NSString stringWithFormat:@"/sys/block/%@/",
        devicePath.lastPathComponent];
    struct stat info;
    if (stat(directory.fileSystemRepresentation, &info) != 0) {
        return nil;
    }
    NSString *boot = [NSString
        stringWithContentsOfFile:@"/proc/sys/kernel/random/boot_id"
                        encoding:NSUTF8StringEncoding
                           error:NULL];
    return [NSString stringWithFormat:@"%@ %llu",
        [DUParsing trimmedString:boot], (unsigned long long)info.st_ino];
}

+ (void)setMark:(NSString *)mark of:(NSString *)devicePath
{
    @synchronized(self) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        NSMutableDictionary *marks = [NSMutableDictionary dictionary];
        NSDictionary *stored = [defaults dictionaryForKey:kEjectedDisksKey];
        // Those of disks unplugged since would only pile up.
        for (NSString *path in stored) {
            if ([stored[path] isEqual:[self markOf:path]]) {
                marks[path] = stored[path];
            }
        }
        if (mark != nil) {
            marks[devicePath] = mark;
        } else {
            [marks removeObjectForKey:devicePath];
        }
        [defaults setObject:marks forKey:kEjectedDisksKey];
        [defaults synchronize];
    }
}

+ (void)noteEjected:(NSString *)devicePath
{
    [self noteContent:devicePath];
    [self setMark:[self markOf:devicePath] of:devicePath];
}

+ (void)noteStarted:(NSString *)devicePath
{
    [self setMark:nil of:devicePath];
}

+ (BOOL)isEjected:(NSString *)devicePath
{
    if (devicePath.length == 0) {
        return NO;
    }
    NSString *stored = [[NSUserDefaults standardUserDefaults]
        dictionaryForKey:kEjectedDisksKey][devicePath];
    return stored != nil && [stored isEqual:[self markOf:devicePath]];
}

@end

#endif /* defined(__linux__) */
