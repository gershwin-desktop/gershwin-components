/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NextBSDBluetoothBackend.h"
#import "NextBSDBluetoothOutputParser.h"
#import "BluetoothCommand.h"
#include <sys/utsname.h>
#include <string.h>

static NSString * const NextBSDBluetoothToolPath = @"/usr/sbin/bluetooth";

/* bluetooth(8)'s exit status when a pairing needs an answer. */
static const int NextBSDBluetoothExitNeedsAnswer = 3;

/* How long to follow a pairing after answering it when the prompt line
   gave no expiry; bluetoothd fails an unanswered prompt after 60 s. */
static const NSTimeInterval NextBSDPairingWait = 60.0;

@interface NextBSDBluetoothBackend ()
- (BluetoothPairingStep *)waitForPairingWithDevice:(NSString *)address seconds:(NSTimeInterval)seconds;
- (void)completeNamesOfDevices:(NSArray *)devices;
@end

@implementation NextBSDBluetoothBackend

+ (BOOL)isSupportedSystem
{
    struct utsname name;
    if (uname(&name) == 0 && strcmp(name.sysname, "NextBSD") == 0) {
        return YES;
    }
#ifdef __linux__
    return NO;
#else
    /* NextBSD can report itself as FreeBSD, which has no bluetooth(8). */
    return [[NSFileManager defaultManager] isExecutableFileAtPath:NextBSDBluetoothToolPath];
#endif
}

- (id)init
{
    return [self initWithToolPath:NextBSDBluetoothToolPath];
}

- (id)initWithToolPath:(NSString *)path
{
    self = [super init];
    if (self) {
        toolPath = [path copy];
        fullNames = [[NSMutableDictionary alloc] init];
        lastBatteries = [[NSDictionary alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [toolPath release];
    [fullNames release];
    [lastBatteries release];
    [super dealloc];
}

- (BluetoothCommandResult *)runToolAtPath:(NSString *)path
                                arguments:(NSArray *)arguments
                                  timeout:(NSTimeInterval)timeout
{
    return [BluetoothCommand run:path arguments:arguments timeout:timeout];
}

- (BluetoothCommandResult *)run:(NSArray *)arguments timeout:(NSTimeInterval)timeout
{
    BluetoothCommandResult *result = [self runToolAtPath:toolPath arguments:arguments timeout:timeout];
    if (![result succeeded]) {
        NSDebugLLog(@"gwcomp", @"Bluetooth: bluetooth %@: status %d: %@",
                    [arguments componentsJoinedByString:@" "], [result status], [result errorString]);
    }
    return result;
}

- (NSString *)errorOf:(BluetoothCommandResult *)result fallback:(NSString *)fallback
{
    if ([result succeeded]) {
        return nil;
    }
    if ([result timedOut]) {
        return @"Bluetooth did not answer in time";
    }
    return [NextBSDBluetoothOutputParser messageFromErrorOutput:[result errorString]] ?: fallback;
}

#pragma mark - BluetoothBackend

- (BOOL)toolsInstalled
{
    return [[NSFileManager defaultManager] isExecutableFileAtPath:toolPath];
}

/* bluetoothd and bluetooth(8) are part of NextBSD's base system. */
- (BOOL)toolsInstallable
{
    return NO;
}

- (NSString *)trustSettingName
{
    return @"Auto-connect";
}

- (NSString *)trustActionTitleForTrusted:(BOOL)trusted
{
    return trusted ? @"Don't Auto-connect" : @"Auto-connect";
}

- (BluetoothAdapterState *)adapterState
{
    BluetoothCommandResult *result = [self run:[NSArray arrayWithObject:@"status"] timeout:10.0];
    if (![result succeeded]) {
        /* A daemon that hangs is as unusable as one that is gone. */
        if ([result timedOut]
            || ([result launched]
                && [NextBSDBluetoothOutputParser errorOutputMeansServiceDown:[result errorString]])) {
            return [BluetoothAdapterState unavailableStateWithReason:
                    @"The Bluetooth service is not running.\nIt is started with the system (bluetoothd)."];
        }
        return nil;
    }
    /* The pane reads the devices right after the adapter, so the
       batteries "status" prints come for free. */
    [lastBatteries release];
    lastBatteries = [[NextBSDBluetoothOutputParser batteriesFromStatusOutput:[result outputString]] retain];
    return [NextBSDBluetoothOutputParser adapterStateFromStatusOutput:[result outputString]];
}

/* A cached whole name stays good while the table still shows its start:
   a device renamed to something else gets asked again. */
- (void)completeNamesOfDevices:(NSArray *)devices
{
    for (BluetoothDevice *device in devices) {
        if (![device nameTruncated]) {
            continue;
        }
        NSString *address = [device address];
        NSString *whole = [fullNames objectForKey:address];
        if (whole == nil || ![whole hasPrefix:[device name]]) {
            BluetoothCommandResult *one = [self run:[NSArray arrayWithObjects:@"device", address, nil]
                                            timeout:10.0];
            if (![one succeeded]) {
                /* Shown marked as cut, and asked again next time. */
                continue;
            }
            BluetoothDevice *probe = [[[BluetoothDevice alloc] init] autorelease];
            [NextBSDBluetoothOutputParser applyDeviceOutput:[one outputString] toDevice:probe];
            whole = [probe name];
            if (whole == nil) {
                continue;
            }
            [fullNames setObject:whole forKey:address];
        }
        [device setName:whole];
        [device setNameTruncated:NO];
    }
}

- (NSArray *)knownDevices
{
    BluetoothCommandResult *result = [self run:[NSArray arrayWithObject:@"list"] timeout:10.0];
    if (![result succeeded]) {
        return [NSArray array];
    }
    NSArray *devices = [NextBSDBluetoothOutputParser devicesFromListOutput:[result output]];
    [self completeNamesOfDevices:devices];
    for (BluetoothDevice *device in devices) {
        NSNumber *battery = [lastBatteries objectForKey:[device address]];
        if (battery != nil && [device connected]) {
            [device setBatteryPercent:[battery integerValue]];
        }
    }
    return devices;
}

- (BOOL)setPowered:(BOOL)powered
{
    return [[self run:[NSArray arrayWithObjects:@"power", powered ? @"on" : @"off", nil]
              timeout:15.0] succeeded];
}

- (BOOL)setDiscoverable:(BOOL)discoverable
{
    return [[self run:[NSArray arrayWithObjects:@"discoverable", discoverable ? @"on" : @"off", nil]
              timeout:10.0] succeeded];
}

- (NSArray *)scanForDevices:(NSTimeInterval)seconds
{
    /* bluetooth(8) scans at most 60 s, and then waits up to 20 s more for
       the names. */
    int wanted = (int)seconds;
    if (wanted < 1) {
        wanted = 1;
    } else if (wanted > 60) {
        wanted = 60;
    }
    BluetoothCommandResult *result = [self run:[NSArray arrayWithObjects:@"scan", @"-t",
                                                [NSString stringWithFormat:@"%d", wanted], nil]
                                       timeout:wanted + 30.0];
    if (![result succeeded]) {
        return [NSArray array];
    }
    NSArray *devices = [NextBSDBluetoothOutputParser devicesFromScanOutput:[result output]];
    [self completeNamesOfDevices:devices];
    return devices;
}

- (BluetoothPairingStep *)pairDevice:(NSString *)address
{
    /* bluetooth(8) follows a pairing for up to 150 s; a device that needs
       nothing to be compared pairs inside that call. */
    BluetoothCommandResult *result = [self run:[NSArray arrayWithObjects:@"pair", address, @"--no-prompt", nil]
                                       timeout:170.0];
    if ([result succeeded]) {
        return [BluetoothPairingStep stepWithState:BluetoothPairingSucceeded];
    }
    if (![result timedOut] && [result status] == NextBSDBluetoothExitNeedsAnswer) {
        BluetoothPairingStep *step =
            [NextBSDBluetoothOutputParser pairingStepFromPromptLine:[result outputString]];
        if (step != nil) {
            return step;
        }
        return [BluetoothPairingStep failureWithMessage:@"The device asked for an answer the pane does not know"];
    }
    return [BluetoothPairingStep failureWithMessage:[self errorOf:result fallback:@"Pairing failed"]];
}

- (BluetoothPairingStep *)continuePairingWithDevice:(NSString *)address
                                               step:(BluetoothPairingStep *)step
                                              reply:(NSString *)reply
{
    NSTimeInterval wait = [step answerTimeout];
    if (wait <= 0) {
        wait = NextBSDPairingWait;
    }
    if (reply != nil) {
        BluetoothCommandResult *result = [self run:[NSArray arrayWithObjects:@"confirm", address, reply, nil]
                                           timeout:15.0];
        if (![result succeeded]) {
            return [BluetoothPairingStep failureWithMessage:[self errorOf:result fallback:@"Pairing failed"]];
        }
    }
    /* The answer only lets the daemon go on; the pairing is done when the
       device shows up as paired. */
    return [self waitForPairingWithDevice:address seconds:wait + 10.0];
}

/* bluetooth(8) "confirm <device> no" refuses any prompt, a PIN or
   passkey included, so the device is not left waiting. */
- (BluetoothPairingStep *)cancelPairingWithDevice:(NSString *)address step:(BluetoothPairingStep *)step
{
    if ([step state] == BluetoothPairingNeedsAnswer) {
        [self run:[NSArray arrayWithObjects:@"confirm", address, @"no", nil] timeout:15.0];
    }
    return [BluetoothPairingStep failureWithMessage:@"Pairing cancelled"];
}

/* Nothing runs between calls: bluetoothd owns every pairing. */
- (void)shutdown
{
}

- (BluetoothPairingStep *)waitForPairingWithDevice:(NSString *)address seconds:(NSTimeInterval)seconds
{
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([deadline timeIntervalSinceNow] > 0) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        BluetoothCommandResult *result = [self run:[NSArray arrayWithObjects:@"device", address, nil]
                                           timeout:10.0];
        BOOL paired = NO;
        if ([result succeeded]) {
            BluetoothDevice *device = [[[BluetoothDevice alloc] init] autorelease];
            [NextBSDBluetoothOutputParser applyDeviceOutput:[result outputString] toDevice:device];
            paired = [device paired];
        }
        [pool release];
        if (paired) {
            return [BluetoothPairingStep stepWithState:BluetoothPairingSucceeded];
        }
        [NSThread sleepForTimeInterval:1.0];
    }
    return [BluetoothPairingStep failureWithMessage:@"Pairing timed out"];
}

- (NSString *)connectDevice:(NSString *)address
{
    /* bluetooth(8) waits up to 30 s for the link. */
    return [self errorOf:[self run:[NSArray arrayWithObjects:@"connect", address, nil] timeout:45.0]
                fallback:@"Connection failed"];
}

- (NSString *)disconnectDevice:(NSString *)address
{
    return [self errorOf:[self run:[NSArray arrayWithObjects:@"disconnect", address, nil] timeout:15.0]
                fallback:@"Disconnecting failed"];
}

- (NSString *)removeDevice:(NSString *)address
{
    [fullNames removeObjectForKey:address];
    return [self errorOf:[self run:[NSArray arrayWithObjects:@"unpair", address, nil] timeout:15.0]
                fallback:@"Removing failed"];
}

- (NSString *)setDevice:(NSString *)address trusted:(BOOL)trusted
{
    return [self errorOf:[self run:[NSArray arrayWithObjects:@"autoconnect", address,
                                    trusted ? @"on" : @"off", nil] timeout:10.0]
                fallback:@"Changing auto-connect failed"];
}

@end
