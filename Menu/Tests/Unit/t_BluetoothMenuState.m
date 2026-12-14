/* t_BluetoothMenuState.m - what the Bluetooth menu extra shows for one
 * reading of the stack (adapter state and known devices), and that the
 * extra reads the stack off the main thread, one reading at a time.
 * Headless: the backend is a stand-in, no Bluetooth stack is needed.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "BluetoothMenuState.h"
#import "BluetoothMenuRefresher.h"

static BluetoothDevice *Device(NSString *name, BOOL connected, NSInteger battery)
{
    BluetoothDevice *d = [[[BluetoothDevice alloc] init] autorelease];
    [d setAddress:@"10:CE:02:6F:A6:8A"];
    [d setName:name];
    [d setPaired:YES];
    [d setConnected:connected];
    [d setBatteryPercent:battery];
    return d;
}

static BluetoothAdapterState *Adapter(BOOL powered)
{
    BluetoothAdapterState *a = [[[BluetoothAdapterState alloc] init] autorelease];
    [a setPowered:powered];
    return a;
}

/* Answers like a stack with one connected headset, and records on which
   threads and in which order it was asked. */
@interface FakeBackend : NSObject
{
@public
    NSMutableArray *calls;
    BOOL askedOnMainThread;
    NSInteger concurrent;
    NSInteger maxConcurrent;
    NSTimeInterval delay;
    BOOL radioOn;
}
@end

@implementation FakeBackend

- (id)init
{
    if ((self = [super init])) {
        calls = [NSMutableArray new];
        radioOn = YES;
    }
    return self;
}

- (void)dealloc
{
    [calls release];
    [super dealloc];
}

- (void)record:(NSString *)call
{
    @synchronized (self) {
        [calls addObject:call];
        if ([NSThread isMainThread]) {
            askedOnMainThread = YES;
        }
    }
}

- (BluetoothAdapterState *)adapterState
{
    @synchronized (self) {
        concurrent++;
        if (concurrent > maxConcurrent) {
            maxConcurrent = concurrent;
        }
    }
    [self record:@"adapterState"];
    [NSThread sleepForTimeInterval:delay];
    return Adapter(radioOn);
}

- (BOOL)setPowered:(BOOL)powered
{
    [self record:powered ? @"setPowered:YES" : @"setPowered:NO"];
    radioOn = powered;
    return YES;
}

- (NSArray *)knownDevices
{
    [self record:@"knownDevices"];
    @synchronized (self) {
        concurrent--;
    }
    return [NSArray arrayWithObjects:Device(@"Headset", YES, 70),
                                     Device(@"Keyboard", NO, -1), nil];
}

@end

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];

    START_SET("status")
    {
        BluetoothMenuState *s = [BluetoothMenuState stateWithAdapter:Adapter(YES) devices:nil];
        PASS_EQUAL([s statusTitle], @"Bluetooth: On", "a powered controller is on");
        PASS_EQUAL([s iconName], @"bluetooth", "with the plain icon");
        PASS([s powered], "and says so");
        PASS([[s detailLines] count] == 0, "with nothing more to say");
        PASS([s canTogglePower], "and can be turned off");

        s = [BluetoothMenuState stateWithAdapter:Adapter(NO) devices:nil];
        PASS_EQUAL([s statusTitle], @"Bluetooth: Off", "an unpowered controller is off");
        PASS_EQUAL([s iconName], @"bluetooth-off", "with the off icon");
        PASS(![s powered], "and says so");
        PASS([s canTogglePower], "and can be turned on");

        s = [BluetoothMenuState stateWithAdapter:nil devices:nil];
        PASS_EQUAL([s statusTitle], @"Bluetooth: No Controller", "no controller is not 'off'");
        PASS_EQUAL([s iconName], @"bluetooth-disabled", "the dimmed icon, not the struck one");
        PASS(![s canTogglePower], "nothing to turn on");

        BluetoothAdapterState *down = [BluetoothAdapterState unavailableStateWithReason:
            @"The Bluetooth service is not running.\nIt is started with the system (bluetoothd)."];
        s = [BluetoothMenuState stateWithAdapter:down devices:nil];
        PASS_EQUAL([s statusTitle], @"Bluetooth: Unavailable", "a stack that cannot be reached");
        PASS_EQUAL([s detailLines], ([NSArray arrayWithObjects:
            @"The Bluetooth service is not running.",
            @"It is started with the system (bluetoothd).", nil]),
            "says why, one menu line per line of the reason");
        PASS_EQUAL([s iconName], @"bluetooth-disabled", "with the dimmed icon");
        PASS(![s canTogglePower], "and cannot be turned on");

        BluetoothAdapterState *loading = Adapter(NO);
        [loading setNote:@"Loading firmware"];
        s = [BluetoothMenuState stateWithAdapter:loading devices:nil];
        PASS_EQUAL([s statusTitle], @"Bluetooth: Not Ready", "a controller with a note is not ready");
        PASS_EQUAL([s detailLines], [NSArray arrayWithObject:@"Loading firmware"], "and says why");
        PASS(![s canTogglePower], "and cannot be switched until it is");

        s = [BluetoothMenuState checkingState];
        PASS_EQUAL([s statusTitle], @"Bluetooth: Checking...", "before the first reading");
        PASS_EQUAL([s iconName], @"bluetooth-disabled", "the dimmed icon until then");
        PASS(![s canTogglePower], "nothing to switch yet");
    }
    END_SET("status")

    START_SET("connected devices")
    {
        NSArray *devices = [NSArray arrayWithObjects:
            Device(@"Headset", YES, 70), Device(@"Mouse", NO, 50),
            Device(@"Keyboard", YES, -1), nil];
        BluetoothMenuState *s = [BluetoothMenuState stateWithAdapter:Adapter(YES) devices:devices];
        PASS_EQUAL([s deviceTitles], ([NSArray arrayWithObjects:@"Headset, battery 70%", @"Keyboard", nil]),
                   "only connected devices, with their battery level where known");
        PASS_EQUAL([s iconName], @"bluetooth-connected", "the connected icon");

        s = [BluetoothMenuState stateWithAdapter:Adapter(NO) devices:devices];
        PASS([[s deviceTitles] count] == 0, "an off controller has nothing connected, whatever the list says");
        PASS_EQUAL([s iconName], @"bluetooth-off", "and the off icon");

        s = [BluetoothMenuState stateWithAdapter:Adapter(YES)
                                         devices:[NSArray arrayWithObject:Device(@"Mouse", NO, 50)]];
        PASS([[s deviceTitles] count] == 0, "nothing connected");
        PASS_EQUAL([s iconName], @"bluetooth", "the plain icon");
    }
    END_SET("connected devices")

    START_SET("refresh")
    {
        FakeBackend *backend = [[FakeBackend new] autorelease];
        backend->delay = 0.2;
        BluetoothMenuRefresher *r = [[[BluetoothMenuRefresher alloc]
            initWithBackend:(id<BluetoothBackend>)backend] autorelease];
        __block NSInteger updates = 0;
        __block BluetoothMenuState *last = nil;
        __block BOOL deliveredOnMain = YES;
        [r setUpdateHandler:^(BluetoothMenuState *state) {
            updates++;
            deliveredOnMain = deliveredOnMain && [NSThread isMainThread];
            [last release];
            last = [state retain];
        }];
        [r refresh];
        [r refresh];
        [r refresh];
        NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5.0];
        while (updates == 0 && [limit timeIntervalSinceNow] > 0) {
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                     beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        }
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
        PASS(updates == 1, "refreshes asked for while one runs are one reading");
        PASS(!backend->askedOnMainThread, "the stack is never asked on the main thread");
        PASS(backend->maxConcurrent == 1, "one reading at a time");
        PASS(deliveredOnMain, "the result arrives on the main thread");
        PASS_EQUAL(backend->calls, ([NSArray arrayWithObjects:@"adapterState", @"knownDevices", nil]),
                   "the adapter first, then the devices (NextBSD takes the batteries from the status)");
        PASS_EQUAL([last deviceTitles], [NSArray arrayWithObject:@"Headset, battery 70%"],
                   "the reading becomes the menu");

        [r refresh];
        limit = [NSDate dateWithTimeIntervalSinceNow:5.0];
        while (updates == 1 && [limit timeIntervalSinceNow] > 0) {
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                     beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        }
        PASS(updates == 2, "a refresh after the last one finished reads again");
        [last release];
    }
    END_SET("refresh")

    START_SET("power")
    {
        FakeBackend *backend = [[FakeBackend new] autorelease];
        backend->delay = 0.2;
        BluetoothMenuRefresher *r = [[[BluetoothMenuRefresher alloc]
            initWithBackend:(id<BluetoothBackend>)backend] autorelease];
        __block NSInteger updates = 0;
        __block BOOL lastPowered = YES;
        [r setUpdateHandler:^(BluetoothMenuState *state) {
            updates++;
            lastPowered = [state powered];
        }];
        /* A reading already under way began before the switch, so it
           cannot be the one the menu ends with. */
        [r refresh];
        [r setPowered:NO];
        NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5.0];
        while (updates < 2 && [limit timeIntervalSinceNow] > 0) {
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                     beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        }
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
        PASS(!backend->askedOnMainThread, "the radio is switched off the main thread");
        PASS([backend->calls containsObject:@"setPowered:NO"], "the radio is switched");
        PASS(updates == 2, "the switch is followed by a reading of its own");
        PASS(!lastPowered, "which the menu ends with");
        PASS([backend->calls indexOfObject:@"setPowered:NO"]
             < [backend->calls indexOfObject:@"adapterState" inRange:
                 NSMakeRange(1, [backend->calls count] - 1)]
             && [[backend->calls lastObject] isEqual:@"adapterState"],
             "the adapter is read after the switch (an off radio lists no devices)");
    }
    END_SET("power")

    [arp release];
    return 0;
}
