/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BlueZSession.h"
#import "BlueZOutputParser.h"
#import "BluetoothCommand.h"

@interface BlueZSession ()
- (void)readLoop:(NSFileHandle *)output;
- (void)pushLineFromData:(NSData *)data;
@end

@implementation BlueZSession

+ (BOOL)isPromptText:(NSString *)text
{
    return [text rangeOfString:@"(yes/no):"].location != NSNotFound
        || [text rangeOfString:@"Enter PIN code:"].location != NSNotFound
        || [text rangeOfString:@"Enter passkey"].location != NSNotFound;
}

- (id)initWithToolPath:(NSString *)path
{
    self = [super init];
    if (self) {
        toolPath = [path copy];
        condition = [[NSCondition alloc] init];
        lines = [[NSMutableArray alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [self close];
    [toolPath release];
    [task release];
    [input release];
    [condition release];
    [lines release];
    [super dealloc];
}

- (BOOL)start
{
    if (task != nil || toolPath == nil) {
        return NO;
    }
    task = [[NSTask alloc] init];
    [task setLaunchPath:toolPath];
    NSPipe *inPipe = [NSPipe pipe];
    NSPipe *outPipe = [NSPipe pipe];
    [task setStandardInput:inPipe];
    [task setStandardOutput:outPipe];
    [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    NSMutableDictionary *env = [[[NSProcessInfo processInfo] environment] mutableCopy];
    [env setObject:@"C" forKey:@"LC_ALL"];
    [task setEnvironment:env];
    [env release];
    @try {
        [task launch];
    }
    @catch (NSException *e) {
        NSLog(@"Bluetooth: cannot run %@: %@", toolPath, [e reason]);
        [task release];
        task = nil;
        ended = YES;
        return NO;
    }
    input = [[inPipe fileHandleForWriting] retain];
    [NSThread detachNewThreadSelector:@selector(readLoop:) toTarget:self
                           withObject:[outPipe fileHandleForReading]];
    return YES;
}

- (void)readLoop:(NSFileHandle *)output
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSMutableData *pending = [NSMutableData data];
    for (;;) {
        NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init];
        NSData *chunk = nil;
        @try {
            chunk = [output availableData];
        }
        @catch (NSException *e) {
            chunk = nil;
        }
        if ([chunk length] == 0) {
            [inner release];
            break;
        }
        [pending appendData:chunk];
        const char *bytes = [pending bytes];
        NSUInteger length = [pending length];
        NSUInteger start = 0;
        for (NSUInteger i = 0; i < length; i++) {
            if (bytes[i] == '\n') {
                [self pushLineFromData:[NSData dataWithBytes:bytes + start length:i - start]];
                start = i + 1;
            }
        }
        [pending replaceBytesInRange:NSMakeRange(0, start) withBytes:NULL length:0];
        /* A prompt waits for its answer on its own line, without a newline. */
        if ([pending length] > 0) {
            NSString *tail = [BlueZOutputParser stringByRemovingTerminalEscapes:
                              [BluetoothCommand stringFromData:pending]];
            if ([[self class] isPromptText:tail]) {
                [self pushLineFromData:pending];
                [pending setLength:0];
            }
        }
        [inner release];
    }
    if ([pending length] > 0) {
        [self pushLineFromData:pending];
    }
    [condition lock];
    ended = YES;
    [condition broadcast];
    [condition unlock];
    [pool release];
}

- (void)pushLineFromData:(NSData *)data
{
    NSString *line = [BlueZOutputParser stringByRemovingTerminalEscapes:[BluetoothCommand stringFromData:data]];
    line = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if ([line length] == 0) {
        return;
    }
    NSDebugLLog(@"gwcomp", @"Bluetooth: bluetoothctl: %@", line);
    [condition lock];
    [lines addObject:line];
    [condition broadcast];
    [condition unlock];
}

- (void)send:(NSString *)line
{
    [condition lock];
    BOOL gone = ended;
    [condition unlock];
    /* Writing to a bluetoothctl that has exited would raise SIGPIPE. */
    if (input == nil || gone) {
        return;
    }
    @try {
        [input writeData:[[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
    }
    @catch (NSException *e) {
        /* bluetoothctl is gone; the reader sees the end. */
        NSLog(@"Bluetooth: bluetoothctl session ended: %@", [e reason]);
    }
}

- (NSString *)nextLineWithin:(NSTimeInterval)timeout
{
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];
    NSString *line = nil;
    [condition lock];
    while ([lines count] == 0 && !ended) {
        if (![condition waitUntilDate:deadline]) {
            break;
        }
    }
    if ([lines count] > 0) {
        line = [[[lines objectAtIndex:0] retain] autorelease];
        [lines removeObjectAtIndex:0];
    }
    [condition unlock];
    return line;
}

- (NSString *)waitForLineContaining:(NSArray *)texts within:(NSTimeInterval)timeout
{
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];
    while ([deadline timeIntervalSinceNow] > 0) {
        NSString *line = [self nextLineWithin:[deadline timeIntervalSinceNow]];
        if (line == nil) {
            return nil;
        }
        for (NSString *text in texts) {
            if ([line rangeOfString:text].location != NSNotFound) {
                return line;
            }
        }
    }
    return nil;
}

- (BOOL)hasEnded
{
    [condition lock];
    BOOL result = ended && [lines count] == 0;
    [condition unlock];
    return result;
}

- (void)close
{
    if (task == nil) {
        return;
    }
    /* End of input, not "quit": while an agent prompt waits, the next
       line typed is its answer, and "quit" would go to the device as a
       PIN. At the end of its input bluetoothctl quits like on Ctrl-D. */
    @try {
        [input closeFile];
    }
    @catch (NSException *e) {
        /* Already closed by a failed write. */
    }
    [input release];
    input = nil;

    /* bluetoothctl quits on "quit" or at the end of its input; one that
       does not is stopped. */
    [condition lock];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3.0];
    while (!ended) {
        if (![condition waitUntilDate:deadline]) {
            break;
        }
    }
    BOOL quit = ended;
    [condition unlock];
    if (!quit) {
        [task terminate];
    }
    [task waitUntilExit];
    [task release];
    task = nil;
}

@end
