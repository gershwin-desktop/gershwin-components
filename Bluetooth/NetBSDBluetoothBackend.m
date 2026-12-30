/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NetBSDBluetoothBackend.h"
#import "BluetoothCommand.h"
#include <sys/utsname.h>
#include <string.h>

static NSString * const NetBSDBluetoothToolPath = @"/System/Library/Tools/netbsd-bluetooth";

/* Paging a device that is off, a user typing a PIN on a keyboard, and the
   first connection all happen inside one run of the tool. */
static const NSTimeInterval NetBSDPairingSeconds = 90.0;
/* The time sudo's password question may take, where there is one. */
static const NSTimeInterval NetBSDPasswordSeconds = 60.0;

@implementation NetBSDBluetoothBackend

+ (BOOL)isSupportedSystem
{
    struct utsname name;
    return uname(&name) == 0 && strcmp(name.sysname, "NetBSD") == 0;
}

- (id)init
{
    self = [super initWithToolPath:NetBSDBluetoothToolPath];
    if (self) {
        /* pkgsrc's sudo, which the usual directories do not include. */
        NSString *pkgsrc = @"/usr/pkg/bin/sudo";
        sudoPath = [([[NSFileManager defaultManager] isExecutableFileAtPath:pkgsrc]
                     ? pkgsrc : [BluetoothCommand pathForTool:@"sudo"]) copy];
    }
    return self;
}

- (id)initWithToolPath:(NSString *)path
{
    return [super initWithToolPath:path];
}

- (void)dealloc
{
    [sudoPath release];
    [super dealloc];
}

+ (BOOL)needsRoot:(NSString *)verb
{
    return ![[NSArray arrayWithObjects:@"status", @"list", @"device", @"scan", nil]
             containsObject:verb];
}

- (BluetoothCommandResult *)runToolAtPath:(NSString *)path
                                arguments:(NSArray *)arguments
                                  timeout:(NSTimeInterval)timeout
{
    if (sudoPath == nil || ![NetBSDBluetoothBackend needsRoot:[arguments objectAtIndex:0]]) {
        return [super runToolAtPath:path arguments:arguments timeout:timeout];
    }
    /* -A: the session's askpass program asks where a password is needed. */
    NSArray *whole = [[NSArray arrayWithObjects:@"-A", path, nil]
                      arrayByAddingObjectsFromArray:arguments];
    return [super runToolAtPath:sudoPath arguments:whole timeout:timeout + NetBSDPasswordSeconds];
}

/* The parent waits for a service to finish the pairing; here "confirm"
   does the pairing and says how it went. */
- (BluetoothPairingStep *)continuePairingWithDevice:(NSString *)address
                                               step:(BluetoothPairingStep *)step
                                              reply:(NSString *)reply
{
    NSString *pin = [step state] == BluetoothPairingWaitingForDevice ? [step passkey] : reply;
    if ([pin length] == 0) {
        return [BluetoothPairingStep failureWithMessage:@"Pairing cancelled"];
    }
    BluetoothCommandResult *result = [self run:[NSArray arrayWithObjects:@"confirm", address, pin, nil]
                                       timeout:NetBSDPairingSeconds];
    if ([result succeeded]) {
        return [BluetoothPairingStep stepWithState:BluetoothPairingSucceeded];
    }
    return [BluetoothPairingStep failureWithMessage:[self errorOf:result fallback:@"Pairing failed"]];
}

/* The tool asks before it contacts the device, so there is nobody to tell. */
- (BluetoothPairingStep *)cancelPairingWithDevice:(NSString *)address step:(BluetoothPairingStep *)step
{
    (void)address;
    (void)step;
    return [BluetoothPairingStep failureWithMessage:@"Pairing cancelled"];
}

@end
