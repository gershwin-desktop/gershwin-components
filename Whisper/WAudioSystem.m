/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "WAudioSystem.h"

#include <sys/utsname.h>

@implementation WAudioSystem

- (id)initWithFormat:(const char *)format
       captureDevice:(NSString *)capture
      playbackDevice:(NSString *)playback
{
    self = [super init];
    if (self) {
        captureFormat = format;
        fixedCaptureDevice = [capture copy];
        playbackDevice = [playback copy];
    }
    return self;
}

- (void)dealloc
{
    [fixedCaptureDevice release];
    [playbackDevice release];
    [super dealloc];
}

+ (WAudioSystem *)systemNamed:(NSString *)name
{
    const char *format;
    NSString *capture = nil;
    NSString *playback = @"/dev/dsp";

    if ([name isEqualToString:@"Linux"]) {
        format = "alsa";
        playback = nil;
    } else if ([name isEqualToString:@"NextBSD"]) {
        /* /dev/dsp is audiod's mixer, which follows the preferences; a
           device's own node would bypass it. */
        format = "oss";
        capture = @"/dev/dsp";
    } else if ([name isEqualToString:@"OpenBSD"]) {
        /* No OSS there. */
        format = "sndio";
        capture = @"default";
        playback = @"default";
    } else if ([name isEqualToString:@"FreeBSD"] ||
               [name isEqualToString:@"DragonFly"] ||
               [name isEqualToString:@"NetBSD"]) {
        format = "oss";
    } else {
        return nil;
    }
    return [[[self alloc] initWithFormat:format
                           captureDevice:capture
                          playbackDevice:playback] autorelease];
}

+ (WAudioSystem *)currentSystem
{
    struct utsname u;

    if (uname(&u) < 0)
        return nil;
    return [self systemNamed:[NSString stringWithUTF8String:u.sysname]];
}

- (const char *)captureFormat
{
    return captureFormat;
}

/* Read from the preferences' own file: asking a sound backend probes every
   output device and held back the start cue for more than a second.  ALSA's
   "default" alone is not enough, because with JACK running it records from
   a stand-in card, often a silent one, while JACK's card is unplugged. */
- (NSString *)linuxDeviceForSoundSettings:(NSDictionary *)settings
                           cardsDirectory:(NSString *)cardsDirectory
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *jackCard = [settings objectForKey:@"JackInputCard"];

    if ([[settings objectForKey:@"UseJack"] boolValue] && [jackCard length] &&
        [fm fileExistsAtPath:
            [cardsDirectory stringByAppendingPathComponent:jackCard]])
        return @"default";

    /* "<card id>.<device>" */
    NSString *chosen = [settings objectForKey:@"defaultInput"];
    NSString *card = [chosen stringByDeletingPathExtension];
    if ([[chosen pathExtension] length] && [fm fileExistsAtPath:
            [cardsDirectory stringByAppendingPathComponent:card]])
        return [NSString stringWithFormat:@"plughw:CARD=%@,DEV=%@",
                         card, [chosen pathExtension]];
    return @"default";
}

- (NSString *)captureDeviceForSoundSettings:(NSDictionary *)settings
                             cardsDirectory:(NSString *)cardsDirectory
{
    if (!playbackDevice)
        return [self linuxDeviceForSoundSettings:settings
                                  cardsDirectory:cardsDirectory];
    return fixedCaptureDevice;
}

- (NSString *)playerName
{
    return playbackDevice ? @"ffmpeg" : @"aplay";
}

/* The BSDs ship no WAV player that works with all of their sound systems,
   while ffmpeg is there anyway because capturing needs it. */
- (NSArray *)playerArgumentsForFile:(NSString *)path
{
    if (!playbackDevice)
        return [NSArray arrayWithObjects:@"-q", path, nil];
    return [NSArray arrayWithObjects:@"-hide_banner", @"-loglevel", @"error",
                    @"-i", path, @"-f",
                    [NSString stringWithUTF8String:captureFormat],
                    playbackDevice, nil];
}

@end
