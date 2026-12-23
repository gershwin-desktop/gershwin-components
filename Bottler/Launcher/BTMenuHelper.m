/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTMenuHelper.h"
#import "BTMenuStream.h"

#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

NSString * const BTMenuHelperAnswerMode = @"BTMenuHelperAnswerMode";

@implementation BTMenuHelper

static BOOL makePipes(int *input, int *output)
{
    if (pipe(input) != 0) {
        return NO;
    }
    if (pipe(output) != 0) {
        int reason = errno;
        close(input[0]);
        close(input[1]);
        errno = reason;
        return NO;
    }
    return YES;
}

/* A C array for execve; the strings live as long as the array given. */
static const char **cArray(NSArray *strings)
{
    const char **result = calloc([strings count] + 1, sizeof(char *));
    NSUInteger i = 0;
    for (NSString *string in strings) {
        result[i++] = [string UTF8String];
    }
    return result;
}

- (id)initWithPrefix:(BTPrefix *)prefix program:(NSString *)path owner:(id <BTMenuHelperOwner>)owner
               error:(NSError **)error
{
    self = [super init];
    if (self == nil) {
        return nil;
    }
    _input = -1;
    _output = -1;
    NSDictionary *environment = [prefix environmentWithBase:[[NSProcessInfo processInfo] environment]];
    NSMutableArray *variables = [NSMutableArray array];
    for (NSString *name in environment) {
        [variables addObject:[NSString stringWithFormat:@"%@=%@", name, [environment objectForKey:name]]];
    }
    int input[2];
    int output[2];
    pid_t child = -1;
    if (makePipes(input, output)) {
        const char **arguments = cArray(@[[prefix winePath], path]);
        const char **cEnvironment = cArray(variables);
        child = fork();
        if (child == 0) {
            if (dup2(input[0], STDIN_FILENO) >= 0 && dup2(output[1], STDOUT_FILENO) >= 0) {
                /* Among them the ends of the pipes kept here, without which
                   it would not notice the end of the launcher. */
                closefrom(3);
                execve(arguments[0], (char **)arguments, (char **)cEnvironment);
            }
            _exit(127);
        }
        free(arguments);
        free(cEnvironment);
        close(input[0]);
        close(output[1]);
        _input = input[1];
        _output = output[0];
    }
    if (child < 0 || fcntl(_input, F_SETFL, O_NONBLOCK) != 0 || fcntl(_output, F_SETFL, O_NONBLOCK) != 0) {
        if (error != NULL) {
            *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:
                @{ NSLocalizedDescriptionKey: [NSString stringWithUTF8String:strerror(errno)] }];
        }
        [self release];
        return nil;
    }
    _owner = owner;
    _stream = [[BTMenuStream alloc] init];
    NSRunLoop *loop = [NSRunLoop currentRunLoop];
    for (NSString *mode in @[NSDefaultRunLoopMode, BTMenuHelperAnswerMode]) {
        [loop addEvent:(void *)(intptr_t)_output type:ET_RDESC watcher:self forMode:mode];
    }
    return self;
}

- (void)dealloc
{
    [self end];
    [_stream release];
    [super dealloc];
}

- (void)end
{
    _owner = nil;
    if (_output >= 0) {
        NSRunLoop *loop = [NSRunLoop currentRunLoop];
        for (NSString *mode in @[NSDefaultRunLoopMode, BTMenuHelperAnswerMode]) {
            [loop removeEvent:(void *)(intptr_t)_output type:ET_RDESC forMode:mode all:YES];
        }
        close(_output);
        _output = -1;
    }
    if (_input >= 0) {
        close(_input);
        _input = -1;
    }
}

- (void)giveUp
{
    id <BTMenuHelperOwner> owner = _owner;
    [self end];
    [owner helperDidEnd:self];
}

- (void)send:(NSString *)line
{
    NSData *data = [[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding];
    /* It reads all the time, so a full pipe means that it hangs. */
    if (_input >= 0 && write(_input, [data bytes], [data length]) != (ssize_t)[data length]) {
        [self giveUp];
    }
}

- (void)receivedEvent:(void *)data type:(RunLoopEventType)type extra:(void *)extra forMode:(NSString *)mode
{
    (void)data;
    (void)type;
    (void)extra;
    (void)mode;
    char bytes[65536];
    ssize_t count = read(_output, bytes, sizeof(bytes));
    if (count < 0 && (errno == EAGAIN || errno == EINTR)) {
        return;
    }
    /* The owner may let go of it while it is told. */
    [[self retain] autorelease];
    NSArray *events = count > 0 ? [_stream eventsFromBytes:bytes length:(NSUInteger)count] : nil;
    if (events == nil) {
        [self giveUp];
    } else if ([events count] > 0) {
        [_owner helper:self didSend:events];
    }
}

@end
