/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* What differs between the supported systems when Whisper opens the
   microphone and plays its cue.  A system is named as uname names it. */
@interface WAudioSystem : NSObject
{
    const char *captureFormat;
    NSString *fixedCaptureDevice;
    NSString *playbackDevice;
}

/* nil for a system Whisper does not know how to use. */
+ (WAudioSystem *)systemNamed:(NSString *)name;
+ (WAudioSystem *)currentSystem;

/* ffmpeg's input format. */
- (const char *)captureFormat;
/* settings are the Sound preferences' sound-defaults.plist, cardsDirectory
   is /proc/asound.  nil: the system's OSS backend knows the chosen input. */
- (NSString *)captureDeviceForSoundSettings:(NSDictionary *)settings
                             cardsDirectory:(NSString *)cardsDirectory;
- (NSString *)playerName;
- (NSArray *)playerArgumentsForFile:(NSString *)path;

@end
