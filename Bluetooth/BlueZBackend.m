/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BlueZBackend.h"
#import "BlueZOutputParser.h"
#import "BluetoothCommand.h"
#import "BlueZSession.h"

/* How long one bluetoothctl command may take to answer. */
static const NSTimeInterval BlueZCommandWait = 10.0;
/* How long a pairing may go without a word from BlueZ: the device and
   bluetoothd time out their own questions well before. */
static const NSTimeInterval BlueZPairingWait = 90.0;

@interface BlueZBackend ()
- (NSString *)tool;
- (NSString *)run:(NSString *)command timeout:(NSTimeInterval)timeout;
- (BluetoothPairingStep *)followPairing;
- (void)endPairing;
@end

@implementation BlueZBackend

+ (BOOL)isInstalled
{
    return [BluetoothCommand pathForTool:@"bluetoothctl"] != nil;
}

- (id)initWithToolPath:(NSString *)path
{
    self = [super init];
    if (self) {
        toolPath = [path copy];
    }
    return self;
}

- (void)dealloc
{
    [self endPairing];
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
    /* A scan lives as long as the session that started it. Everything the
       session prints is kept: "[NEW]" lines name what was found, and
       "devices" at the end lists it with the names resolved meanwhile. */
    BlueZSession *session = [[[BlueZSession alloc] initWithToolPath:[self tool]] autorelease];
    if (![session start]) {
        return [NSArray array];
    }
    NSMutableArray *seen = [NSMutableArray array];
    [session send:@"scan on"];
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([end timeIntervalSinceNow] > 0 && ![session hasEnded]) {
        NSString *line = [session nextLineWithin:[end timeIntervalSinceNow]];
        if (line != nil) {
            [seen addObject:line];
        }
    }
    [session send:@"devices"];
    [session send:@"scan off"];
    for (;;) {
        NSString *line = [session nextLineWithin:BlueZCommandWait];
        if (line == nil) {
            break;
        }
        [seen addObject:line];
        if ([line rangeOfString:@"Discovery stopped"].location != NSNotFound
            || [line rangeOfString:@"Failed to stop discovery"].location != NSNotFound) {
            break;
        }
    }
    [session close];

    NSArray *found = [BlueZOutputParser devicesFromDeviceLines:[seen componentsJoinedByString:@"\n"]];
    for (BluetoothDevice *device in found) {
        NSString *info = [self run:[NSString stringWithFormat:@"info %@", [device address]] timeout:8.0];
        [BlueZOutputParser applyInfoProperties:[BlueZOutputParser propertiesFromInfoOutput:info]
                                      toDevice:device];
    }
    return found;
}

/* Pairing runs in one bluetoothctl whose agent stays registered for the
   whole pairing, so every question BlueZ asks reaches the pane, and the
   answer goes back into the same session. */
- (BluetoothPairingStep *)pairDevice:(NSString *)address
{
    [self endPairing];
    NSString *tool = [self tool];
    if (tool == nil) {
        return [BluetoothPairingStep failureWithMessage:@"The Bluetooth tools are not installed"];
    }
    pairing = [[BlueZSession alloc] initWithToolPath:tool];
    if (![pairing start]) {
        [self endPairing];
        return [BluetoothPairingStep failureWithMessage:@"bluetoothctl could not be started"];
    }
    pairingAddress = [address copy];

    [pairing send:@"agent KeyboardDisplay"];
    if ([pairing waitForLineContaining:[NSArray arrayWithObjects:@"Agent registered",
                                        @"Agent is already registered", nil]
                                within:BlueZCommandWait] == nil) {
        [self endPairing];
        return [BluetoothPairingStep failureWithMessage:@"The pairing agent could not be registered"];
    }
    [pairing send:@"default-agent"];
    if ([pairing waitForLineContaining:[NSArray arrayWithObject:@"Default agent request successful"]
                                within:BlueZCommandWait] == nil) {
        [self endPairing];
        return [BluetoothPairingStep failureWithMessage:@"The pairing agent could not be registered"];
    }
    [pairing send:[NSString stringWithFormat:@"pair %@", address]];
    return [self followPairing];
}

/* Reads the session until the pairing ends or needs the user. */
- (BluetoothPairingStep *)followPairing
{
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:BlueZPairingWait];
    for (;;) {
        NSTimeInterval left = [deadline timeIntervalSinceNow];
        NSString *line = left > 0 ? [pairing nextLineWithin:left] : nil;
        if (line == nil) {
            NSString *why = [pairing hasEnded] ? @"bluetoothctl quit during the pairing" : @"Pairing timed out";
            [pairing send:[NSString stringWithFormat:@"cancel-pairing %@", pairingAddress]];
            [self endPairing];
            return [BluetoothPairingStep failureWithMessage:why];
        }
        BluetoothPairingStep *step = [BlueZOutputParser pairingStepFromSessionLine:line device:pairingAddress];
        if (step == nil) {
            continue;
        }
        switch ([step state]) {
        case BluetoothPairingSucceeded:
            /* Trusted, so the device can reconnect by itself later, as the
               pane did before. */
            [pairing send:[NSString stringWithFormat:@"trust %@", pairingAddress]];
            [pairing waitForLineContaining:[NSArray arrayWithObjects:@"trust succeeded", @"trust failed", nil]
                                    within:BlueZCommandWait];
            [self endPairing];
            return step;
        case BluetoothPairingFailed:
            [self endPairing];
            return step;
        case BluetoothPairingWaitingForDevice:
            /* bluetoothctl prints the passkey again for every key typed on
               the device; the pane only needs it once. */
            if ([[step passkey] isEqualToString:shownPasskey]) {
                continue;
            }
            [shownPasskey release];
            shownPasskey = [[step passkey] copy];
            return step;
        case BluetoothPairingNeedsAnswer:
            return step;
        }
    }
}

- (BluetoothPairingStep *)continuePairingWithDevice:(NSString *)address
                                               step:(BluetoothPairingStep *)step
                                              reply:(NSString *)reply
{
    (void)step;
    if (pairing == nil || ![pairingAddress isEqualToString:address]) {
        return [BluetoothPairingStep failureWithMessage:@"The pairing was interrupted"];
    }
    if (reply != nil) {
        [pairing send:reply];
    }
    return [self followPairing];
}

- (BluetoothPairingStep *)cancelPairingWithDevice:(NSString *)address step:(BluetoothPairingStep *)step
{
    if (pairing != nil && [pairingAddress isEqualToString:address]) {
        /* A yes/no question is answered no; a PIN or passkey has no way to
           say no, but quitting unregisters the agent, and BlueZ cancels
           the request it was waiting on. */
        if ([step method] == BluetoothPairingMethodNumericComparison
            || [step method] == BluetoothPairingMethodAuthorization) {
            [pairing send:@"no"];
        }
    }
    [self endPairing];
    return [BluetoothPairingStep failureWithMessage:@"Pairing cancelled"];
}

- (void)endPairing
{
    [pairing close];
    [pairing release];
    pairing = nil;
    [pairingAddress release];
    pairingAddress = nil;
    [shownPasskey release];
    shownPasskey = nil;
}

- (void)shutdown
{
    [self endPairing];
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
