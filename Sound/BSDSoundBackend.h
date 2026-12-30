/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Sound Backend for OpenBSD and NetBSD
 *
 * On OpenBSD, volume, mute and the device in use belong to the sound server
 * sndiod(8), which every program plays through and which any user may
 * control; the devices themselves are open to root only. NetBSD has the
 * mixers of its kernel instead and a default device that root may change.
 * SoundControls.h makes both look the same. Both systems use one device for
 * playing and recording.
 */

#import "SoundBackend.h"

@interface BSDSoundBackend : NSObject <SoundBackend>
{
    id<SoundBackendDelegate> delegate;

    // Replaced as a whole, never changed: the pane reads them on the main
    // thread while its queue looks for new devices
    NSArray *cachedOutputDevices;
    NSArray *cachedInputDevices;
    NSArray *cachedAlertSounds;
    AlertSound *currentAlert;
    float alertVolumeValue;
    BOOL playUIEffects;
    BOOL playVolumeChangeFeedback;

    // The balance and, where the hardware has no mute switch, the volume
    // to go back to: neither can be read from a silent device
    float outputBalanceValue;
    float volumeBeforeMute[2];

    NSString *defaultsFilePath;
}
@end
