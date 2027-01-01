/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTLog.h"
#include <errno.h>
#include <fcntl.h>
#include <string.h>
#include <unistd.h>

static NSString *const currentLogKey = @"BTCurrentLog";

@implementation BTLog

+ (NSString *)defaultFolder
{
    NSString *library = [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES)
        objectAtIndex:0];
    return [library stringByAppendingPathComponent:@"Logs/Bottler"];
}

+ (BTLog *)current
{
    return [[[NSThread currentThread] threadDictionary] objectForKey:currentLogKey];
}

- (id)initWithPath:(NSString *)path descriptor:(int)descriptor
{
    if ((self = [super init]) != nil) {
        _path = [path copy];
        _file = [[NSFileHandle alloc] initWithFileDescriptor:descriptor closeOnDealloc:YES];
    }
    return self;
}

- (void)dealloc
{
    [_path release];
    [_file release];
    [super dealloc];
}

+ (BTLog *)beginInFolder:(NSString *)folder name:(NSString *)name error:(NSError **)error
{
    if (![[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES
                                                    attributes:nil error:error]) {
        return nil;
    }
    NSString *date = [[NSDate date] descriptionWithCalendarFormat:@"%Y-%m-%d %H-%M-%S" timeZone:nil locale:nil];
    NSString *path = [folder stringByAppendingPathComponent:
        [NSString stringWithFormat:@"%@ %@.log", date, name]];
    /* Appending, so that what programs print and our lines keep their order. */
    int descriptor = open([path fileSystemRepresentation], O_WRONLY | O_CREAT | O_APPEND, 0600);
    if (descriptor < 0) {
        if (error != NULL) {
            *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:
                @{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"%@: %s", path, strerror(errno)]}];
        }
        return nil;
    }
    BTLog *log = [[[BTLog alloc] initWithPath:path descriptor:descriptor] autorelease];
    [log useOnThisThread];
    return log;
}

static NSData *lineOf(NSString *text)
{
    NSString *time = [[NSDate date] descriptionWithCalendarFormat:@"%H:%M:%S" timeZone:nil locale:nil];
    return [[NSString stringWithFormat:@"%@ %@\n", time, text] dataUsingEncoding:NSUTF8StringEncoding];
}

- (void)write:(NSString *)text
{
    [_file writeData:lineOf(text)];
}

+ (void)append:(NSString *)text toPath:(NSString *)path
{
    int descriptor = open([path fileSystemRepresentation], O_WRONLY | O_APPEND);
    if (descriptor >= 0) {
        NSData *data = lineOf(text);
        if (write(descriptor, [data bytes], [data length]) < 0) {
            NSLog(@"%@: %s", path, strerror(errno));
        }
        close(descriptor);
    } else {
        NSLog(@"%@: %s", path, strerror(errno));
    }
}

+ (void)note:(NSString *)text
{
    [[BTLog current] write:text];
}

+ (void)launch:(NSTask *)task collectingOutput:(BOOL)collects
{
    BTLog *log = [BTLog current];
    if (log != nil) {
        /* One line for one program, also where an argument has several. */
        NSString *arguments = [[[task arguments] componentsJoinedByString:@" "]
            stringByReplacingOccurrencesOfString:@"\n" withString:@"\\n"];
        [log write:[NSString stringWithFormat:@"starting %@ %@", [task launchPath],
            arguments != nil ? arguments : @""]];
        if (collects) {
            [task setStandardOutput:log->_file];
            [task setStandardError:log->_file];
        }
    }
    [task launch];
}

+ (void)ended:(NSTask *)task
{
    [[BTLog current] write:[NSString stringWithFormat:@"%@ ended with status %d",
        [[task launchPath] lastPathComponent], [task terminationStatus]]];
}

- (NSString *)path
{
    return _path;
}

- (void)useOnThisThread
{
    [[[NSThread currentThread] threadDictionary] setObject:self forKey:currentLogKey];
}

- (void)end
{
    [[[NSThread currentThread] threadDictionary] removeObjectForKey:currentLogKey];
}

@end

@implementation BTLogTail

- (id)initWithPath:(NSString *)path
{
    if ((self = [super init]) != nil) {
        _file = [[NSFileHandle fileHandleForReadingAtPath:path] retain];
    }
    return self;
}

- (void)dealloc
{
    [_file release];
    [super dealloc];
}

- (NSString *)newText
{
    unsigned long long start = [_file offsetInFile];
    NSData *data = [_file readDataToEndOfFile];
    const char *bytes = [data bytes];
    NSUInteger length = [data length];
    /* Programs write in pieces, which may cut a letter in two. */
    while (length > 0 && bytes[length - 1] != '\n') {
        length--;
    }
    [_file seekToFileOffset:start + length];
    if (length == 0) {
        return nil;
    }
    NSData *lines = [data subdataWithRange:NSMakeRange(0, length)];
    NSString *text = [[[NSString alloc] initWithData:lines encoding:NSUTF8StringEncoding] autorelease];
    /* Windows programs also print in the code page of their language. */
    return text != nil ? text
        : [[[NSString alloc] initWithData:lines encoding:NSISOLatin1StringEncoding] autorelease];
}

@end
