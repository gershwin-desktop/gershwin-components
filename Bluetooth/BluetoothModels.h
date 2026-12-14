/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* What the controller (the radio) is doing, as one backend query sees it.
   Foundation only, so the backends and their parsers can be tested
   without a display. */
@interface BluetoothAdapterState : NSObject
{
    BOOL powered;
    BOOL discoverable;
    NSString *address;
    NSString *name;
    NSString *note;
    NSString *unavailableReason;
}

@property (assign) BOOL powered;
@property (assign) BOOL discoverable;
@property (copy) NSString *address;
@property (copy) NSString *name;
/* Set while the controller is present but not usable yet (loading its
   firmware, initializing) or broken, so the pane can say why instead of
   pretending it is off. */
@property (copy) NSString *note;
/* Set, with nothing else, when the stack itself cannot be reached (its
   service is not running): then there is no controller to speak of, but
   saying "no adapter" would send the user looking for the wrong fault. */
@property (copy) NSString *unavailableReason;

+ (BluetoothAdapterState *)unavailableStateWithReason:(NSString *)reason;

@end

/* One remote device, paired or seen by a scan. */
@interface BluetoothDevice : NSObject
{
    NSString *address;
    NSString *name;
    NSString *kind;
    BOOL nameTruncated;
    BOOL paired;
    BOOL connected;
    BOOL trusted;
    NSInteger batteryPercent;
    NSString *profiles;
}

@property (copy) NSString *address;
@property (copy) NSString *name;
/* Set when name is only the start of the device's name, as a tool cut
   it to a column, and the whole name could not be had. */
@property (assign) BOOL nameTruncated;
/* User-facing device kind ("Headphones", "Keyboard"), nil when unknown. */
@property (copy) NSString *kind;
@property (assign) BOOL paired;
@property (assign) BOOL connected;
/* BlueZ's "trusted", or NextBSD's auto-connect: in both, the device may
   reconnect without the user asking. */
@property (assign) BOOL trusted;
/* -1 when the device does not report a battery. */
@property (assign) NSInteger batteryPercent;
@property (copy) NSString *profiles;

/* The name, marked with "..." when it is only its start; else the
   address. */
- (NSString *)displayName;
/* The device list's text: the display name and the address, or only the
   address when the device has no name, so it is not shown twice; then
   the battery level, when the device reports one. */
- (NSString *)listTitle;
/* The menu extra's text: the display name and the battery level, when
   the device reports one. The address is left out; a menu names only the
   devices that are connected, so it rarely has two of the same name. */
- (NSString *)menuTitle;

@end

typedef NS_ENUM(NSInteger, BluetoothPairingState) {
    BluetoothPairingSucceeded,
    BluetoothPairingFailed,
    /* The device needs the user: compare a number, type a passkey or PIN. */
    BluetoothPairingNeedsAnswer,
    /* The user types a passkey on the device; nothing to answer here. */
    BluetoothPairingWaitingForDevice
};

typedef NS_ENUM(NSInteger, BluetoothPairingMethod) {
    BluetoothPairingMethodNone,
    BluetoothPairingMethodNumericComparison,
    BluetoothPairingMethodPasskeyEntry,
    BluetoothPairingMethodPasskeyDisplay,
    BluetoothPairingMethodPIN,
    /* Allow the device to pair, or to use a service, with nothing to
       compare: yes or no. */
    BluetoothPairingMethodAuthorization
};

/* Where a pairing stands after a backend call. */
@interface BluetoothPairingStep : NSObject
{
    BluetoothPairingState state;
    BluetoothPairingMethod method;
    NSString *passkey;
    NSString *message;
    NSTimeInterval answerTimeout;
    NSString *service;
}

@property (assign) BluetoothPairingState state;
@property (assign) BluetoothPairingMethod method;
/* Six digits to compare or to type on the device, nil otherwise. */
@property (copy) NSString *passkey;
/* Why it failed, for the status line. */
@property (copy) NSString *message;
/* Seconds the device gives the user to answer, 0 when unknown. */
@property (assign) NSTimeInterval answerTimeout;
/* The service an authorization is for, nil for pairing itself. */
@property (copy) NSString *service;

+ (BluetoothPairingStep *)stepWithState:(BluetoothPairingState)state;
+ (BluetoothPairingStep *)failureWithMessage:(NSString *)message;

@end

/* The kind of device a Class of Device (Core Specification, Assigned
   Numbers 2.8) describes, or for an LE device without one, its GAP
   Appearance; nil when neither says. */
NSString *BluetoothKindName(uint32_t classOfDevice, uint16_t appearance);
