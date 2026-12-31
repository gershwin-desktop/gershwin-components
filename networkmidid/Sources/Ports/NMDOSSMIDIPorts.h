/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import "NMDMIDIPorts.h"

/* The port layer of systems without the ALSA sequencer: the raw MIDI devices
 * (/dev/umidiN.M) are the local ports.  A session port has no device of its
 * own, so other programs cannot connect to it; sessions reach hardware
 * through their route. */
@interface NMDOSSMIDIPorts : NSObject <NMDMIDIPorts>

/* directory is /dev; tests pass their own. */
- (instancetype) initWithDeviceDirectory: (NSString *)directory;

/* Looks for devices plugged in or removed since the last call, and tells the
 * delegate when there are any. */
- (void) rescan;

@end
