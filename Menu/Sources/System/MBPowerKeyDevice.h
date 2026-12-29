/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The power button read from the kernel's input devices, beside the X key
 * XF86PowerOff, since the X server does not deliver the button to a root
 * grab on every machine (Q396).  No thread of its own: the X thread adds
 * the descriptors to the poll() it waits in and drains the ones that are
 * ready (ARCHITECTURE.md section 2).  Linux only; elsewhere there are no
 * devices. */

/* At most this many devices are read (Q397). */
#define MB_POWER_KEY_DEVICES_MAX 16

/* The event numbers (N of /dev/input/eventN) of the devices in the text
   of /proc/bus/input/devices whose key bitmap has KEY_POWER.  The bitmap
   is printed most significant word first, words of the kernel's long. */
NSArray *MBPowerKeyDeviceNumbers(NSString *devices, NSUInteger bitsPerWord);

/* Opens those devices, non-blocking; the descriptors as NSNumbers, at
   most MB_POWER_KEY_DEVICES_MAX, none where the system has no such
   devices or they cannot be read. */
NSArray *MBPowerKeyDeviceOpenAll(void);

/* Reads what poll() said is there (revents) on fd: report gets YES for
   each press and NO for each release of KEY_POWER, in order.  The fd is
   drained to EAGAIN, never blocks.  A device that went away (POLLHUP,
   POLLERR, POLLNVAL) is drained first, since a release may still wait in
   it and losing it would let the long press shut down unasked, then
   closed: the result is NO, and the caller stops polling it (Q397). */
BOOL MBPowerKeyDeviceDrain(int fd, short revents, void (^report)(BOOL pressed));
