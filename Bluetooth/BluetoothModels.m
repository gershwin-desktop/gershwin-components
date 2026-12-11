/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BluetoothModels.h"

@implementation BluetoothAdapterState

@synthesize powered;
@synthesize discoverable;
@synthesize address;
@synthesize name;
@synthesize note;

- (void)dealloc
{
    [address release];
    [name release];
    [note release];
    [super dealloc];
}

@end

@implementation BluetoothDevice

@synthesize address;
@synthesize name;
@synthesize kind;
@synthesize paired;
@synthesize connected;
@synthesize trusted;
@synthesize batteryPercent;
@synthesize profiles;

- (id)init
{
    self = [super init];
    if (self) {
        batteryPercent = -1;
    }
    return self;
}

- (void)dealloc
{
    [address release];
    [name release];
    [kind release];
    [profiles release];
    [super dealloc];
}

- (NSString *)displayName
{
    if ([name length] > 0) {
        return name;
    }
    return address;
}

- (NSString *)description
{
    return [NSString stringWithFormat:@"<BluetoothDevice %@ \"%@\" %@%@%@>",
            address, name, paired ? @"paired " : @"",
            connected ? @"connected " : @"", kind ?: @""];
}

@end

@implementation BluetoothPairingStep

@synthesize state;
@synthesize method;
@synthesize passkey;
@synthesize message;

+ (BluetoothPairingStep *)stepWithState:(BluetoothPairingState)aState
{
    BluetoothPairingStep *step = [[[self alloc] init] autorelease];
    [step setState:aState];
    return step;
}

+ (BluetoothPairingStep *)failureWithMessage:(NSString *)aMessage
{
    BluetoothPairingStep *step = [self stepWithState:BluetoothPairingFailed];
    [step setMessage:aMessage];
    return step;
}

- (void)dealloc
{
    [passkey release];
    [message release];
    [super dealloc];
}

@end

NSString *BluetoothKindName(uint32_t classOfDevice, uint16_t appearance)
{
    (void)appearance;
    switch ((classOfDevice >> 8) & 0x1f) {
    case 0x01: return @"Computer";
    case 0x02: return @"Phone";
    case 0x03: return @"Network";
    case 0x04: return @"Audio";
    case 0x05: return @"Peripheral";
    case 0x06: return @"Imaging";
    case 0x07: return @"Wearable";
    case 0x08: return @"Toy";
    case 0x09: return @"Health";
    default: return nil;
    }
}
