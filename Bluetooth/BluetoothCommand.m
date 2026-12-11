/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BluetoothCommand.h"
#import <dispatch/dispatch.h>

@implementation BluetoothCommandResult

@synthesize status;
@synthesize timedOut;
@synthesize launched;
@synthesize output;
@synthesize errorOutput;

- (void)dealloc
{
    [output release];
    [errorOutput release];
    [super dealloc];
}

- (BOOL)succeeded
{
    return launched && !timedOut && status == 0;
}

- (NSString *)outputString
{
    return [BluetoothCommand stringFromData:output];
}

- (NSString *)errorString
{
    return [BluetoothCommand stringFromData:errorOutput];
}

@end

@implementation BluetoothCommand

+ (NSString *)stringFromData:(NSData *)data
{
    if (data == nil) {
        return @"";
    }
    NSUInteger length = [data length];
    /* A UTF-8 sequence is at most four bytes, so a cut one ends within the
       last three; anything else is not UTF-8 at all. */
    for (NSUInteger drop = 0; drop <= 3 && drop <= length; drop++) {
        NSString *text = [[NSString alloc] initWithBytes:[data bytes]
                                                  length:length - drop
                                                encoding:NSUTF8StringEncoding];
        if (text != nil) {
            return [text autorelease];
        }
    }
    return [[[NSString alloc] initWithData:data
                                  encoding:NSISOLatin1StringEncoding] autorelease];
}

+ (NSString *)pathForTool:(NSString *)name
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *dirs = [NSMutableArray array];
    NSString *pathEnv = [[[NSProcessInfo processInfo] environment] objectForKey:@"PATH"];
    if ([pathEnv length] > 0) {
        [dirs addObjectsFromArray:[pathEnv componentsSeparatedByString:@":"]];
    }
    [dirs addObjectsFromArray:[NSArray arrayWithObjects:@"/usr/bin", @"/usr/sbin",
                               @"/usr/local/bin", @"/usr/local/sbin", @"/bin", @"/sbin", nil]];
    for (NSString *dir in dirs) {
        if ([dir length] == 0) {
            continue;
        }
        NSString *path = [dir stringByAppendingPathComponent:name];
        if ([fm isExecutableFileAtPath:path]) {
            return path;
        }
    }
    return nil;
}

+ (BluetoothCommandResult *)run:(NSString *)path
                      arguments:(NSArray *)arguments
                        timeout:(NSTimeInterval)timeout
{
    BluetoothCommandResult *result = [[[BluetoothCommandResult alloc] init] autorelease];
    [result setStatus:-1];
    if (path == nil) {
        return result;
    }

    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:path];
    [task setArguments:arguments ?: [NSArray array]];
    NSPipe *outPipe = [NSPipe pipe];
    NSPipe *errPipe = [NSPipe pipe];
    [task setStandardOutput:outPipe];
    [task setStandardError:errPipe];
    [task setStandardInput:[NSFileHandle fileHandleWithNullDevice]];

    NSMutableDictionary *env = [[[NSProcessInfo processInfo] environment] mutableCopy];
    [env setObject:@"C" forKey:@"LC_ALL"];
    [task setEnvironment:env];
    [env release];

    @try {
        [task launch];
    }
    @catch (NSException *e) {
        NSLog(@"Bluetooth: cannot run %@: %@", path, [e reason]);
        [task release];
        return result;
    }
    [result setLaunched:YES];

    /* Both pipes are drained while the tool runs: one waiting for the
       other to be read would block a tool that prints more than a pipe
       holds. They reach end of file when the tool exits or is killed. */
    __block NSData *outData = nil;
    __block NSData *errData = nil;
    dispatch_group_t group = dispatch_group_create();
    dispatch_queue_t bg = dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0);
    NSFileHandle *outRead = [outPipe fileHandleForReading];
    NSFileHandle *errRead = [errPipe fileHandleForReading];
    dispatch_group_async(group, bg, ^{
        outData = [[outRead readDataToEndOfFile] retain];
    });
    dispatch_group_async(group, bg, ^{
        errData = [[errRead readDataToEndOfFile] retain];
    });

    long waited = dispatch_group_wait(group,
        dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout * NSEC_PER_SEC)));
    if (waited != 0) {
        NSLog(@"Bluetooth: %@ %@ did not finish within %.0f s",
              [path lastPathComponent], [arguments componentsJoinedByString:@" "], timeout);
        [result setTimedOut:YES];
        [task terminate];
        /* A child the tool left behind can hold the pipes open; give up on
           the output rather than hang the caller's queue. */
        if (dispatch_group_wait(group, dispatch_time(DISPATCH_TIME_NOW, 5LL * NSEC_PER_SEC)) != 0) {
            [task waitUntilExit];
            [result setStatus:[task terminationStatus]];
            dispatch_release(group);
            [task release];
            return result;
        }
    }
    [task waitUntilExit];
    [result setStatus:[task terminationStatus]];
    [result setOutput:outData];
    [result setErrorOutput:errData];
    [outData release];
    [errData release];
    dispatch_release(group);
    [task release];
    return result;
}

@end
