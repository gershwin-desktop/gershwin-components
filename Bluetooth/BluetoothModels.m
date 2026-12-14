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
@synthesize unavailableReason;

+ (BluetoothAdapterState *)unavailableStateWithReason:(NSString *)reason
{
    BluetoothAdapterState *state = [[[self alloc] init] autorelease];
    [state setUnavailableReason:reason];
    return state;
}

- (void)dealloc
{
    [address release];
    [name release];
    [note release];
    [unavailableReason release];
    [super dealloc];
}

@end

@implementation BluetoothDevice

@synthesize address;
@synthesize name;
@synthesize kind;
@synthesize nameTruncated;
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
        return nameTruncated ? [name stringByAppendingString:@"..."] : name;
    }
    return address;
}

- (NSString *)titleWithBattery:(NSString *)title
{
    if (batteryPercent < 0) {
        return title;
    }
    return [NSString stringWithFormat:@"%@, battery %ld%%", title, (long)batteryPercent];
}

- (NSString *)listTitle
{
    return [self titleWithBattery:[name length] == 0
        ? address
        : [NSString stringWithFormat:@"%@ (%@)", [self displayName], address]];
}

- (NSString *)menuTitle
{
    return [self titleWithBattery:[self displayName]];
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
@synthesize answerTimeout;
@synthesize service;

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
    [service release];
    [super dealloc];
}

@end

/*
 * The class and appearance tables below are adapted from bluetooth(8) in
 * nextbsd-userland (src/Bluetooth/bluetooth.c, class_str, appearance_str
 * and kind_str), which names minor classes and LE appearances where a bare
 * major class says only "Audio" or "Peripheral".
 *
 * Copyright (c) 2026 Joseph Maloney
 * SPDX-License-Identifier: BSD-2-Clause
 */
static NSString *kindFromClass(uint32_t cod)
{
    uint32_t major = (cod >> 8) & 0x1f;
    uint32_t minor = (cod >> 2) & 0x3f;

    switch (major) {
    case 0x01: return @"Computer";
    case 0x02: return @"Phone";
    case 0x03: return @"Network";
    case 0x04:
        switch (minor) {
        case 0x01: return @"Headset";
        case 0x02: return @"Hands-Free";
        case 0x05: return @"Speaker";
        case 0x06: return @"Headphones";
        case 0x0a: return @"Hi-Fi Audio";
        default: return @"Audio";
        }
    case 0x05:
        switch (minor & 0x30) {
        case 0x10: return @"Keyboard";
        case 0x20: return @"Mouse";
        case 0x30: return @"Keyboard and Mouse";
        default: return @"Peripheral";
        }
    case 0x06: return @"Imaging";
    case 0x07: return @"Wearable";
    case 0x08: return @"Toy";
    case 0x09: return @"Health";
    default: return nil;
    }
}

/* GAP Appearance: the category is the top ten bits, the subcategory the
   low six. */
static NSString *kindFromAppearance(uint16_t appearance)
{
    unsigned category = (appearance >> 6) & 0x3ff;
    unsigned sub = appearance & 0x3f;

    switch (category) {
    case 0x001: return @"Phone";
    case 0x002: return @"Computer";
    case 0x003: return @"Watch";
    case 0x00f:
        switch (sub) {
        case 0x01: return @"Keyboard";
        case 0x02: return @"Mouse";
        case 0x03: return @"Joystick";
        case 0x04: return @"Gamepad";
        case 0x05: return @"Tablet";
        default: return @"Peripheral";
        }
    case 0x021: return @"Speaker";
    case 0x025: return @"Headphones";
    default: return nil;
    }
}

NSString *BluetoothKindName(uint32_t classOfDevice, uint16_t appearance)
{
    /* LE-only devices have no class of device, only an appearance. */
    if ((classOfDevice & 0xffffff) == 0 && appearance != 0) {
        return kindFromAppearance(appearance);
    }
    return kindFromClass(classOfDevice);
}
