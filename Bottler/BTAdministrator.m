/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTAdministrator.h"

/* Two lines per request, from and to; one line per answer.  Owner and rights
   are set before the last step, so the place never holds what somebody else
   could still change. */
static NSString * const script =
    @"umask 022\n"
    @"put() {\n"
    @"    mkdir -p \"$(dirname \"$2\")\" && rm -rf \"$2.new\" && mv \"$1\" \"$2.new\" && chown -hR 0:0 \"$2.new\" &&\n"
    @"    chmod -R go-w,a+rX \"$2.new\" && rm -rf \"$2\" && mv \"$2.new\" \"$2\"\n"
    @"}\n"
    @"echo ready\n"
    @"while IFS= read -r from && IFS= read -r to; do\n"
    @"    if problem=$(put \"$from\" \"$to\" 2>&1); then\n"
    @"        echo done\n"
    @"    else\n"
    @"        rm -rf \"$to.new\"\n"
    @"        echo \"$problem\" | tail -n 1\n"
    @"    fi\n"
    @"done\n";

@implementation BTAdministrator

- (id)initWithSudo:(NSString *)sudo
{
    self = [super init];
    if (self == nil) {
        return nil;
    }
    if (sudo == nil) {
        [self release];
        return nil;
    }
    NSPipe *requests = [NSPipe pipe];
    NSPipe *answers = [NSPipe pipe];
    _requests = [[requests fileHandleForWriting] retain];
    _answers = [[answers fileHandleForReading] retain];
    _task = [[NSTask alloc] init];
    [_task setLaunchPath:sudo];
    [_task setArguments:@[@"-A", @"/bin/sh", @"-c", script]];
    [_task setStandardInput:requests];
    [_task setStandardOutput:answers];
    [_task launch];
    if (![[self nextAnswer] isEqual:@"ready"]) {
        [self release];
        return nil;
    }
    return self;
}

- (void)dealloc
{
    [self end];
    [_task release];
    [_requests release];
    [_answers release];
    [super dealloc];
}

/* Nil when the process is gone. */
- (NSString *)nextAnswer
{
    NSMutableData *line = [NSMutableData data];
    for (;;) {
        NSData *byte = [_answers readDataOfLength:1];
        if ([byte length] == 0) {
            return nil;
        }
        if (*(const char *)[byte bytes] == '\n') {
            return [[[NSString alloc] initWithData:line encoding:NSUTF8StringEncoding] autorelease];
        }
        [line appendData:byte];
    }
}

- (BOOL)moveItemAtPath:(NSString *)path toPath:(NSString *)destination error:(NSError **)error
{
    NSString *answer = nil;
    if ([_task isRunning]) {
        [_requests writeData:[[NSString stringWithFormat:@"%@\n%@\n", path, destination]
            dataUsingEncoding:NSUTF8StringEncoding]];
        answer = [self nextAnswer];
    }
    if ([answer isEqual:@"done"]) {
        return YES;
    }
    if (error != NULL) {
        *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError userInfo:
            @{ NSLocalizedDescriptionKey: [NSString stringWithFormat:
                NSLocalizedString(@"\"%@\" could not be installed for all users: %@.", @"Error with a folder and the reason"),
                destination, answer ?: NSLocalizedString(@"the administrator's permission ended", @"Reason in an error")] }];
    }
    return NO;
}

- (void)end
{
    if (_requests != nil) {
        [_requests closeFile];
        [_requests release];
        _requests = nil;
        [_task waitUntilExit];
    }
}

@end
