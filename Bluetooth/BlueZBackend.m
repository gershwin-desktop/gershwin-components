/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BlueZBackend.h"
#import "BlueZOutputParser.h"
#import "BluetoothCommand.h"
#import <dispatch/dispatch.h>

@interface BlueZBackend ()
- (NSString *)tool;
- (NSString *)run:(NSString *)command timeout:(NSTimeInterval)timeout;
- (NSString *)runSession:(NSArray *)lines pauses:(NSArray *)pauses;
- (BOOL)sessionSucceeded:(NSString *)output;
@end

@implementation BlueZBackend

+ (BOOL)isInstalled
{
    return [BluetoothCommand pathForTool:@"bluetoothctl"] != nil;
}

- (void)dealloc
{
    [toolPath release];
    [super dealloc];
}

/* Looked up on use, so installing BlueZ while the pane is open works. */
- (NSString *)tool
{
    if (toolPath == nil) {
        toolPath = [[BluetoothCommand pathForTool:@"bluetoothctl"] retain];
    }
    return toolPath;
}

- (NSString *)run:(NSString *)command timeout:(NSTimeInterval)timeout
{
    NSString *tool = [self tool];
    if (tool == nil) {
        return nil;
    }
    NSMutableArray *args = [NSMutableArray arrayWithObject:@"--"];
    for (NSString *part in [command componentsSeparatedByString:@" "]) {
        if ([part length] > 0) {
            [args addObject:part];
        }
    }
    BluetoothCommandResult *result = [BluetoothCommand run:tool arguments:args timeout:timeout];
    if (![result launched] || [result timedOut]) {
        return nil;
    }
    return [[result outputString] stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

/* Some bluetoothctl commands only work while the session that started them
   lives (a scan, an agent answering a pairing), so they are typed into one
   interactive session, each line followed by its pause in seconds. */
- (NSString *)runSession:(NSArray *)lines pauses:(NSArray *)pauses
{
    NSString *tool = [self tool];
    if (tool == nil) {
        return nil;
    }
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:tool];
    NSPipe *inPipe = [NSPipe pipe];
    NSPipe *outPipe = [NSPipe pipe];
    [task setStandardInput:inPipe];
    [task setStandardOutput:outPipe];
    [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    @try {
        [task launch];
    }
    @catch (NSException *e) {
        NSLog(@"Bluetooth: cannot run %@: %@", tool, [e reason]);
        [task release];
        return nil;
    }

    /* Read while typing: a long scan prints more than a pipe holds. */
    __block NSData *outData = nil;
    NSFileHandle *outRead = [outPipe fileHandleForReading];
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        outData = [[outRead readDataToEndOfFile] retain];
        dispatch_semaphore_signal(done);
    });

    NSFileHandle *inWrite = [inPipe fileHandleForWriting];
    @try {
        for (NSUInteger i = 0; i < [lines count]; i++) {
            NSString *line = [[lines objectAtIndex:i] stringByAppendingString:@"\n"];
            [inWrite writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
            if (i < [pauses count]) {
                [NSThread sleepForTimeInterval:[[pauses objectAtIndex:i] doubleValue]];
            }
        }
        [inWrite writeData:[@"quit\n" dataUsingEncoding:NSUTF8StringEncoding]];
    }
    @catch (NSException *e) {
        /* bluetoothctl quit early; what it printed is still read below. */
        NSLog(@"Bluetooth: bluetoothctl session ended early: %@", [e reason]);
    }
    [inWrite closeFile];

    if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 15LL * NSEC_PER_SEC)) != 0) {
        [task terminate];
        dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    }
    [task waitUntilExit];
    dispatch_release(done);
    [task release];
    NSString *output = [BluetoothCommand stringFromData:outData];
    [outData release];
    return [BlueZOutputParser stringByRemovingTerminalEscapes:output];
}

- (BOOL)sessionSucceeded:(NSString *)output
{
    return output != nil
        && [output rangeOfString:@"Failed" options:NSCaseInsensitiveSearch].location == NSNotFound
        && [output rangeOfString:@"Error" options:NSCaseInsensitiveSearch].location == NSNotFound
        && [output rangeOfString:@"Invalid" options:NSCaseInsensitiveSearch].location == NSNotFound;
}

#pragma mark - BluetoothBackend

- (BOOL)toolsInstalled
{
    return [self tool] != nil;
}

- (BOOL)toolsInstallable
{
    return YES;
}

- (NSString *)trustSettingName
{
    return @"Trusted";
}

- (NSString *)trustActionTitleForTrusted:(BOOL)trusted
{
    return trusted ? @"Untrust" : @"Trust";
}

- (BluetoothAdapterState *)adapterState
{
    return [BlueZOutputParser adapterStateFromShowOutput:[self run:@"show" timeout:5.0]];
}

- (NSArray *)knownDevices
{
    NSArray *devices = [BlueZOutputParser devicesFromDeviceLines:[self run:@"devices" timeout:10.0]];
    for (BluetoothDevice *device in devices) {
        NSString *info = [self run:[NSString stringWithFormat:@"info %@", [device address]] timeout:8.0];
        [BlueZOutputParser applyInfoProperties:[BlueZOutputParser propertiesFromInfoOutput:info]
                                      toDevice:device];
    }
    return devices;
}

- (BOOL)setPowered:(BOOL)powered
{
    return [self run:powered ? @"power on" : @"power off" timeout:10.0] != nil;
}

- (BOOL)setDiscoverable:(BOOL)discoverable
{
    return [self run:discoverable ? @"discoverable on" : @"discoverable off" timeout:5.0] != nil;
}

- (NSArray *)scanForDevices:(NSTimeInterval)seconds
{
    /* "devices" at the end lists what the scan found under the names
       resolved meanwhile, which the "[NEW]" lines may lack. */
    NSString *output = [self runSession:[NSArray arrayWithObjects:@"scan on", @"devices", @"scan off", nil]
                                 pauses:[NSArray arrayWithObjects:[NSNumber numberWithDouble:seconds],
                                         [NSNumber numberWithDouble:0.5], nil]];
    NSArray *found = [BlueZOutputParser devicesFromDeviceLines:output];
    for (BluetoothDevice *device in found) {
        NSString *info = [self run:[NSString stringWithFormat:@"info %@", [device address]] timeout:8.0];
        [BlueZOutputParser applyInfoProperties:[BlueZOutputParser propertiesFromInfoOutput:info]
                                      toDevice:device];
    }
    return found;
}

/* bluetoothctl has no way to report what a pairing needs, so the agents
   that need no input are tried first, and only then the user is asked for
   a PIN. */
- (BluetoothPairingStep *)pairDevice:(NSString *)address
{
    NSString *pair = [NSString stringWithFormat:@"pair %@", address];
    NSString *trust = [NSString stringWithFormat:@"trust %@", address];
    NSNumber *settle = [NSNumber numberWithDouble:0.3];

    NSString *output = [self runSession:[NSArray arrayWithObjects:@"agent NoInputNoOutput", pair, trust, nil]
                                 pauses:[NSArray arrayWithObjects:settle,
                                         [NSNumber numberWithDouble:5.0], settle, nil]];
    if ([self sessionSucceeded:output]) {
        return [BluetoothPairingStep stepWithState:BluetoothPairingSucceeded];
    }
    output = [self runSession:[NSArray arrayWithObjects:@"agent DisplayYesNo", pair, @"yes", trust, nil]
                       pauses:[NSArray arrayWithObjects:settle, [NSNumber numberWithDouble:3.0],
                               [NSNumber numberWithDouble:2.0], settle, nil]];
    if ([self sessionSucceeded:output]) {
        return [BluetoothPairingStep stepWithState:BluetoothPairingSucceeded];
    }
    BluetoothPairingStep *step = [BluetoothPairingStep stepWithState:BluetoothPairingNeedsAnswer];
    [step setMethod:BluetoothPairingMethodPIN];
    return step;
}

- (BluetoothPairingStep *)continuePairingWithDevice:(NSString *)address
                                               step:(BluetoothPairingStep *)step
                                              reply:(NSString *)reply
{
    (void)step;
    if ([reply length] == 0 || [reply isEqualToString:@"no"]) {
        return [BluetoothPairingStep failureWithMessage:@"Pairing cancelled"];
    }
    NSNumber *settle = [NSNumber numberWithDouble:0.3];
    NSNumber *second = [NSNumber numberWithDouble:1.0];
    NSString *output = [self runSession:[NSArray arrayWithObjects:@"agent KeyboardDisplay",
                                         [NSString stringWithFormat:@"pair %@", address],
                                         reply, @"yes",
                                         [NSString stringWithFormat:@"trust %@", address], nil]
                                 pauses:[NSArray arrayWithObjects:settle, [NSNumber numberWithDouble:3.0],
                                         second, second, settle, nil]];
    if ([self sessionSucceeded:output]) {
        return [BluetoothPairingStep stepWithState:BluetoothPairingSucceeded];
    }
    return [BluetoothPairingStep failureWithMessage:@"Pairing failed"];
}

- (NSString *)connectDevice:(NSString *)address
{
    NSString *result = [self run:[NSString stringWithFormat:@"connect %@", address] timeout:30.0];
    if (result == nil
        || [result rangeOfString:@"Failed" options:NSCaseInsensitiveSearch].location != NSNotFound
        || [result rangeOfString:@"Unable" options:NSCaseInsensitiveSearch].location != NSNotFound) {
        return @"Connection failed";
    }
    return nil;
}

- (NSString *)disconnectDevice:(NSString *)address
{
    if ([self run:[NSString stringWithFormat:@"disconnect %@", address] timeout:10.0] == nil) {
        return @"Disconnecting failed";
    }
    return nil;
}

- (NSString *)removeDevice:(NSString *)address
{
    if ([self run:[NSString stringWithFormat:@"remove %@", address] timeout:10.0] == nil) {
        return @"Removing failed";
    }
    return nil;
}

- (NSString *)setDevice:(NSString *)address trusted:(BOOL)trusted
{
    NSString *command = [NSString stringWithFormat:trusted ? @"trust %@" : @"untrust %@", address];
    if ([self run:command timeout:5.0] == nil) {
        return trusted ? @"Trusting failed" : @"Untrusting failed";
    }
    return nil;
}

@end
