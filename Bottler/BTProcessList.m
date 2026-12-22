/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTProcessList.h"

#include <string.h>
#include <sys/types.h>
#include <unistd.h>
#ifndef __linux__
#include <sys/param.h>
#include <sys/sysctl.h>
#include <sys/user.h>
#endif

/* Texts that each end with a zero, as the system keeps them. */
static BOOL hasEntry(NSData *data, const char *entry)
{
    const char *place = [data bytes];
    const char *end = place + [data length];
    size_t length = strlen(entry);
    while (place < end) {
        size_t size = strnlen(place, (size_t)(end - place));
        if (size == length && memcmp(place, entry, length) == 0) {
            return YES;
        }
        place += size + 1;
    }
    return NO;
}

static NSString *lineOfArguments(NSData *data)
{
    NSMutableData *line = [NSMutableData dataWithData:data];
    char *bytes = [line mutableBytes];
    for (NSUInteger i = 0; i < [line length]; i++) {
        if (bytes[i] == '\0') {
            bytes[i] = ' ';
        }
    }
    NSString *text = [[[NSString alloc] initWithData:line encoding:NSUTF8StringEncoding] autorelease];
    if (text == nil) {
        text = [[[NSString alloc] initWithData:line encoding:NSISOLatin1StringEncoding] autorelease];
    }
    return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
}

#ifdef __linux__

static NSArray *processNumbers(void)
{
    NSMutableArray *numbers = [NSMutableArray array];
    for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:@"/proc" error:NULL]) {
        if ([name intValue] > 0) {
            [numbers addObject:name];
        }
    }
    return numbers;
}

/* These files say that they are empty, so they are read to their end. */
static NSData *processData(NSString *number, BOOL environment)
{
    NSString *path = [NSString stringWithFormat:@"/proc/%@/%s", number, environment ? "environ" : "cmdline"];
    NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
    NSData *data = nil;
    @try {
        data = [file readDataToEndOfFile];
    } @catch (NSException *exception) {
        /* It ended meanwhile. */
        data = nil;
    }
    [file closeFile];
    return data;
}

#else

static NSData *systemValue(int *name, u_int count)
{
    size_t size = 0;
    if (sysctl(name, count, NULL, &size, NULL, 0) != 0 || size == 0) {
        return nil;
    }
    /* More may be there at the second call. */
    size += size / 4;
    NSMutableData *data = [NSMutableData dataWithLength:size];
    if (sysctl(name, count, [data mutableBytes], &size, NULL, 0) != 0) {
        return nil;
    }
    [data setLength:size];
    return data;
}

static NSArray *processNumbers(void)
{
    int name[4] = { CTL_KERN, KERN_PROC, KERN_PROC_UID, (int)getuid() };
    NSData *data = systemValue(name, 4);
    const struct kinfo_proc *processes = [data bytes];
    NSMutableArray *numbers = [NSMutableArray array];
    for (NSUInteger i = 0; i < [data length] / sizeof(struct kinfo_proc); i++) {
        [numbers addObject:[NSString stringWithFormat:@"%d", (int)processes[i].ki_pid]];
    }
    return numbers;
}

static NSData *processData(NSString *number, BOOL environment)
{
    int name[4] = { CTL_KERN, KERN_PROC, environment ? KERN_PROC_ENV : KERN_PROC_ARGS, [number intValue] };
    return systemValue(name, 4);
}

#endif

@implementation BTProcessList

+ (NSArray *)commandLinesInPrefix:(NSString *)directory
{
    NSMutableArray *lines = [NSMutableArray array];
    const char *entry = [[@"WINEPREFIX=" stringByAppendingString:directory] fileSystemRepresentation];
    for (NSString *number in processNumbers()) {
        if (hasEntry(processData(number, YES), entry)) {
            NSString *line = lineOfArguments(processData(number, NO));
            if ([line length] > 0) {
                [lines addObject:line];
            }
        }
    }
    return lines;
}

@end
