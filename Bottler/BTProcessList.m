/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTProcessList.h"

#include <string.h>
#include <sys/stat.h>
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
        struct stat info;
        if ([name intValue] > 0 && stat([[@"/proc" stringByAppendingPathComponent:name] fileSystemRepresentation], &info) == 0
            && info.st_uid == getuid()) {
            [numbers addObject:name];
        }
    }
    return numbers;
}

/* These files say that they are empty, so they are read to their end. */
static NSData *processFile(NSString *number, NSString *name)
{
    NSString *path = [NSString stringWithFormat:@"/proc/%@/%@", number, name];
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

static NSData *processData(NSString *number, BOOL environment)
{
    return processFile(number, environment ? @"environ" : @"cmdline");
}

static NSString *executable(NSString *number)
{
    char path[4096];
    ssize_t length = readlink([[NSString stringWithFormat:@"/proc/%@/exe", number] UTF8String], path, sizeof(path));
    return length <= 0 ? nil : [[NSFileManager defaultManager] stringWithFileSystemRepresentation:path
                                                                                           length:(NSUInteger)length];
}

static BTProcessWork *workOfProcess(NSString *number)
{
    NSString *state = lineOfArguments(processFile(number, @"stat"));
    NSString *files = lineOfArguments(processFile(number, @"io"));
    /* The name of the program comes first and may hold anything. */
    NSRange name = [state rangeOfString:@") " options:NSBackwardsSearch];
    NSRange written = [files rangeOfString:@"\nwrite_bytes: "];
    NSArray *values = name.length == 0 ? nil
        : [[state substringFromIndex:NSMaxRange(name)] componentsSeparatedByString:@" "];
    if ([values count] < 13 || written.length == 0) {
        return nil;
    }
    BTProcessWork *work = [[[BTProcessWork alloc] init] autorelease];
    [work setSeconds:([[values objectAtIndex:11] doubleValue] + [[values objectAtIndex:12] doubleValue])
        / (double)sysconf(_SC_CLK_TCK)];
    [work setWritten:[[files substringFromIndex:NSMaxRange(written)] longLongValue]];
    return work;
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

static NSString *executable(NSString *number)
{
    int name[4] = { CTL_KERN, KERN_PROC, KERN_PROC_PATHNAME, [number intValue] };
    return lineOfArguments(systemValue(name, 4));
}

static BTProcessWork *workOfProcess(NSString *number)
{
    int name[4] = { CTL_KERN, KERN_PROC, KERN_PROC_PID, [number intValue] };
    NSData *data = systemValue(name, 4);
    if ([data length] < sizeof(struct kinfo_proc)) {
        return nil;
    }
    const struct kinfo_proc *process = [data bytes];
    BTProcessWork *work = [[[BTProcessWork alloc] init] autorelease];
    [work setSeconds:(double)process->ki_runtime / 1000000];
    [work setWritten:process->ki_rusage.ru_oublock];
    return work;
}

#endif

@implementation BTProcessWork

@synthesize seconds = _seconds;
@synthesize written = _written;

@end

@implementation BTProcessList

/* Command lines by process number, as the system writes that. */
static NSDictionary *processesInPrefix(NSString *directory)
{
    NSMutableDictionary *lines = [NSMutableDictionary dictionary];
    const char *entry = [[@"WINEPREFIX=" stringByAppendingString:directory] fileSystemRepresentation];
    for (NSString *number in processNumbers()) {
        if (hasEntry(processData(number, YES), entry)) {
            NSString *line = lineOfArguments(processData(number, NO));
            if ([line length] > 0) {
                [lines setObject:line forKey:number];
            }
        }
    }
    return lines;
}

+ (NSArray *)processes
{
    NSMutableArray *numbers = [NSMutableArray array];
    for (NSString *number in processNumbers()) {
        [numbers addObject:@([number intValue])];
    }
    return numbers;
}

+ (NSString *)executableOfProcess:(NSNumber *)process
{
    return executable([process stringValue]);
}

+ (NSString *)commandLineOfProcess:(NSNumber *)process
{
    return lineOfArguments(processData([process stringValue], NO));
}

+ (NSArray *)commandLinesInPrefix:(NSString *)directory
{
    return [processesInPrefix(directory) allValues];
}

+ (NSDictionary *)workInPrefix:(NSString *)directory
{
    NSMutableDictionary *found = [NSMutableDictionary dictionary];
    NSDictionary *lines = processesInPrefix(directory);
    for (NSString *number in lines) {
        NSString *program = [[[lines objectForKey:number] componentsSeparatedByString:@"/"] lastObject];
        BTProcessWork *work = [program hasPrefix:@"wineserver"] ? nil : workOfProcess(number);
        if (work != nil) {
            [found setObject:work forKey:@([number intValue])];
        }
    }
    return found;
}

@end
