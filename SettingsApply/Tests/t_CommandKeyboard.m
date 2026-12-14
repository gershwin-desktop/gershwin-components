/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Finding a keyboard with Command keys among the input devices, and when
 * login sets its Command key up.  The device lists are written out here as
 * the kernels give them, so no such keyboard is needed. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "KeyboardBackend.h"

static NSString *const PCLaptop =
    @"I: Bus=0011 Vendor=0001 Product=0001 Version=ab83\n"
    @"N: Name=\"AT Translated Set 2 keyboard\"\n"
    @"P: Phys=isa0060/serio0/input0\n"
    @"H: Handlers=sysrq kbd leds event2 \n"
    @"B: EV=120013\n"
    @"\n"
    @"I: Bus=0003 Vendor=046d Product=c52b Version=0111\n"
    @"N: Name=\"Logitech USB Receiver\"\n"
    @"H: Handlers=mouse0 event5 \n"
    @"B: EV=17\n";

static NSString *const USBCommandKeyboard =
    @"I: Bus=0003 Vendor=05ac Product=024f Version=0111\n"
    @"N: Name=\"Magic Keyboard\"\n"
    @"H: Handlers=sysrq kbd leds event7 \n"
    @"B: EV=120013\n";

static NSString *const BluetoothCommandKeyboard =
    @"I: Bus=0005 Vendor=004c Product=0267 Version=0001\n"
    @"N: Name=\"Magic Keyboard\"\n"
    @"H: Handlers=kbd event9 \n"
    @"B: EV=12001f\n";

/* The vendor's trackpad: a pointer, no keyboard. */
static NSString *const CommandVendorTrackpad =
    @"I: Bus=0005 Vendor=004c Product=0265 Version=0001\n"
    @"N: Name=\"Magic Trackpad\"\n"
    @"H: Handlers=mouse1 event10 \n"
    @"B: EV=1b\n";

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("Linux input devices")
        PASS((![KeyboardBackend inputDevicesListCommandKeyboard:PCLaptop]),
             "a laptop keyboard and a mouse are no keyboard with Command keys");
        PASS(([KeyboardBackend inputDevicesListCommandKeyboard:
              [NSString stringWithFormat:@"%@\n%@", PCLaptop, USBCommandKeyboard]]),
             "one plugged into USB is found among the others");
        PASS(([KeyboardBackend inputDevicesListCommandKeyboard:BluetoothCommandKeyboard]),
             "one paired over Bluetooth is found by its Bluetooth vendor id");
        PASS((![KeyboardBackend inputDevicesListCommandKeyboard:CommandVendorTrackpad]),
             "a trackpad of the same maker is no keyboard");
        PASS((![KeyboardBackend inputDevicesListCommandKeyboard:
               [NSString stringWithFormat:@"%@\n%@", CommandVendorTrackpad, PCLaptop]]),
             "nor does it make the keyboard listed after it one");
        PASS((![KeyboardBackend inputDevicesListCommandKeyboard:@""]),
             "no devices, no keyboard");
    END_SET("Linux input devices")

    START_SET("Linux input devices, logged")
        NSMutableArray *log = [NSMutableArray array];
        PASS(([KeyboardBackend inputDevicesListCommandKeyboard:
              [NSString stringWithFormat:@"%@\n%@\n%@", PCLaptop, CommandVendorTrackpad,
               USBCommandKeyboard] log:log]),
             "the keyboard with Command keys is still found while logging");
        PASS_EQUAL(log, (@[@"0001:0001 AT Translated Set 2 keyboard: PC keys",
                           @"05ac:024f Magic Keyboard: Command keys"]),
                   "every keyboard is logged with its verdict, pointers are not");
    END_SET("Linux input devices, logged")

    START_SET("FreeBSD keyboard drivers")
        PASS(([KeyboardBackend keyboardPnpInfoListsCommandKeyboard:
              @[@"vendor=0x046d product=0xc31c devclass=0x00 devsubclass=0x00",
                @"vendor=0x05ac product=0x024f devclass=0x00 devsubclass=0x00 intclass=0x03"]]),
             "a USB keyboard (ukbd) with Command keys is found");
        PASS(([KeyboardBackend keyboardPnpInfoListsCommandKeyboard:
              @[@"page=0x0001 usage=0x0006 bus=0x05 vendor=0x004c product=0x0267 version=0x0001"]]),
             "and one the HID stack (hkbd) drives");
        PASS((![KeyboardBackend keyboardPnpInfoListsCommandKeyboard:
               @[@"vendor=0x046d product=0xc31c devclass=0x00"]]),
             "another keyboard is not");
        PASS((![KeyboardBackend keyboardPnpInfoListsCommandKeyboard:@[]]),
             "no keyboards, none found");
    END_SET("FreeBSD keyboard drivers")

    START_SET("when login sets it up")
        PASS(([KeyboardBackend shouldSetUpCommandKeyboardWithSaved:nil attached:YES]),
             "attached and nothing saved: set up");
        PASS(([KeyboardBackend shouldSetUpCommandKeyboardWithSaved:@{@"layout": @"de"} attached:YES]),
             "a saved layout alone does not decide it");
        PASS((![KeyboardBackend shouldSetUpCommandKeyboardWithSaved:
               @{KeyboardBackendCommandKeyboardKey: @NO} attached:YES]),
             "the user's choice in the pane wins");
        PASS((![KeyboardBackend shouldSetUpCommandKeyboardWithSaved:nil attached:NO]),
             "nothing attached, nothing to set up");
        PASS_EQUAL(KeyboardBackendCommandKeyboardOption, @"altwin:swap_alt_win",
                   "the option is the one the pane's checkbox sets");
    END_SET("when login sets it up")

    [pool release];
    return 0;
}
