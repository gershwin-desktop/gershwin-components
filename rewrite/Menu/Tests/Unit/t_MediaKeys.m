/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The media keys (S9) with stand-in backends: the volume grid (Q338), the
   lowest brightness (Q340), the radio keys only on the BSDs (Q341), the
   microphone key on the capture switch alone (Q342), the backends made
   and used off the main thread with a key before the probe waiting for it
   (Q339), the notifications on the main thread (Q362) and the transport
   keys handed on.  Headless; no sound, no backlight is touched. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MBMediaKeys.h"
#include <X11/XF86keysym.h>
#include <math.h>

@interface StandInSound : NSObject
{
@public
    float volume;
    BOOL muted;
    BOOL inputMuted;
    BOOL offMain;
}
@end

@implementation StandInSound
- (float)outputVolume
{
    offMain = offMain || ![NSThread isMainThread];
    return volume;
}
- (BOOL)setOutputVolume:(float)value
{
    /* As a mixer that keeps fewer levels than it reports. */
    volume = value + 0.004f;
    return YES;
}
- (BOOL)isOutputMuted
{
    return muted;
}
- (BOOL)setOutputMuted:(BOOL)value
{
    muted = value;
    return YES;
}
- (BOOL)isInputMuted
{
    return inputMuted;
}
- (BOOL)setInputMuted:(BOOL)value
{
    inputMuted = value;
    return YES;
}
@end

@interface StandInBacklight : NSObject
{
@public
    int value;
    int maximum;
}
@end

@implementation StandInBacklight
- (int)current
{
    return value;
}
- (int)maximum
{
    return maximum;
}
- (void)set:(int)level
{
    value = level;
}
@end

@interface StandInRadios : NSObject
{
@public
    BOOL on;
}
@end

@implementation StandInRadios
- (BOOL)isAvailable
{
    return YES;
}
- (BOOL)isWLANEnabled
{
    return on;
}
- (BOOL)setWLANEnabled:(BOOL)enabled
{
    on = enabled;
    return YES;
}
@end

@interface Listener : NSObject
{
@public
    int volume;
    int brightness;
    BOOL offMain;
}
@end

@implementation Listener
- (void)heard:(NSNotification *)note
{
    offMain = offMain || ![NSThread isMainThread];
    if ([[note name] isEqualToString:MBMediaVolumeChangedNotification]) {
        volume++;
    } else {
        brightness++;
    }
}
@end

static void Spin(NSTimeInterval seconds)
{
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static BOOL Near(float a, float b)
{
    return fabsf(a - b) < 0.0001f;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("the rules")
        PASS(Near(MBMediaSteppedVolume(0.5f, 1), 0.5625f), "a step up is a sixteenth");
        PASS(Near(MBMediaSteppedVolume(0.5f, -1), 0.4375f), "and down");
        PASS(Near(MBMediaSteppedVolume(0.504f, 1), 0.5625f),
             "a mixer's slightly different answer snaps to the grid (Q338)");
        PASS(Near(MBMediaSteppedVolume(MBMediaSteppedVolume(0.3f, 1), -1),
                  MBMediaSteppedVolume(0.3f, 0)), "up then down comes back");
        PASS(Near(MBMediaSteppedVolume(0.98f, 1), 1.0f), "never above full");
        PASS(Near(MBMediaSteppedVolume(0.02f, -1), 0.0f), "never below silence");
        PASS(MBMediaSteppedBrightness(50, 100, -1) == 44, "a brightness step is a sixteenth");
        PASS(MBMediaSteppedBrightness(2, 100, -1) == 1, "never below 1 percent (Q340)");
        PASS(MBMediaSteppedBrightness(12, 1000, -1) == 10, "1 percent of a larger range");
        PASS(MBMediaSteppedBrightness(1, 7, -1) == 1, "at least 1 on a small range");
        PASS(MBMediaSteppedBrightness(6, 7, 1) == 7, "never above the maximum");
        NSArray *kernel = MBMediaKeysyms(NO);
        NSArray *bsd = MBMediaKeysyms(YES);
        PASS(![kernel containsObject:@(XF86XK_WLAN)] && ![kernel containsObject:@(XF86XK_RFKill)],
             "no radio keys where the kernel switches the radios (Q341)");
        PASS([bsd containsObject:@(XF86XK_WLAN)] && [bsd containsObject:@(XF86XK_RFKill)],
             "the radio keys on the BSDs");
        PASS([kernel containsObject:@(XF86XK_AudioPlay)] && [kernel containsObject:@(XF86XK_AudioMicMute)]
             && [kernel containsObject:@(XF86XK_MonBrightnessUp)],
             "transport, microphone and brightness everywhere");
        PASS_EQUAL(MBMediaTransportCommand(XF86XK_AudioPlay), @"PlayPause",
                   "the play key is play/pause");
        PASS_EQUAL(MBMediaTransportCommand(XF86XK_AudioPrev), @"Previous", "previous");
        PASS(MBMediaTransportCommand(XF86XK_AudioMute) == nil, "mute is no transport key");
    END_SET("the rules")

    START_SET("the keys")
        StandInSound *sound = [[StandInSound new] autorelease];
        StandInBacklight *backlight = [[StandInBacklight new] autorelease];
        StandInRadios *radios = [[StandInRadios new] autorelease];
        sound->volume = 0.5f;
        sound->muted = YES;
        backlight->value = 3;
        backlight->maximum = 100;
        __block BOOL probedOffMain = NO;
        MBMediaKeys *keys = [[[MBMediaKeys alloc] initWithSound:^id {
            probedOffMain = ![NSThread isMainThread];
            /* Probing the sound devices is slow. */
            usleep(300000);
            return sound;
        } backlight:^id {
            return backlight;
        } radios:^id {
            return radios;
        }] autorelease];
        Listener *listener = [[Listener new] autorelease];
        [[NSNotificationCenter defaultCenter] addObserver:listener selector:@selector(heard:)
                                                     name:MBMediaVolumeChangedNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:listener selector:@selector(heard:)
                                                     name:MBMediaBrightnessChangedNotification
                                                   object:nil];
        NSMutableArray *commands = [NSMutableArray array];
        __block BOOL transportOnMain = YES;
        keys.transport = ^(NSString *command) {
            transportOnMain = transportOnMain && [NSThread isMainThread];
            [commands addObject:command];
        };

        NSDate *start = [NSDate date];
        [keys pressKeysym:XF86XK_AudioRaiseVolume];
        PASS([[NSDate date] timeIntervalSinceDate:start] < 0.1,
             "a key before the probe ends does not hold up the main thread (Q339)");
        [keys waitUntilDone];
        PASS(probedOffMain, "the backends are made off the main thread");
        PASS(!sound->muted, "a volume key unmutes first");
        PASS(Near(sound->volume, 0.5625f + 0.004f), "and the key waited for the probe");
        PASS(sound->offMain, "the backend is used off the main thread (Q338)");
        [keys pressKeysym:XF86XK_AudioRaiseVolume];
        [keys pressKeysym:XF86XK_AudioLowerVolume];
        [keys pressKeysym:XF86XK_AudioLowerVolume];
        [keys waitUntilDone];
        PASS(Near(sound->volume, 0.5f + 0.004f), "up and down stay on the grid");
        Spin(0.2);
        PASS(listener->volume == 4 && !listener->offMain,
             "each change is posted on the main thread (Q362)");

        [keys pressKeysym:XF86XK_AudioMute];
        [keys waitUntilDone];
        PASS(sound->muted, "mute toggles the output");
        [keys pressKeysym:XF86XK_AudioMicMute];
        [keys waitUntilDone];
        PASS(sound->inputMuted && sound->muted, "the microphone key toggles only the capture switch (Q342)");

        for (int i = 0; i < 3; i++) {
            [keys pressKeysym:XF86XK_MonBrightnessDown];
        }
        [keys waitUntilDone];
        PASS(backlight->value == 1, "brightness stops at its lowest visible level");
        [keys pressKeysym:XF86XK_MonBrightnessUp];
        [keys waitUntilDone];
        PASS(backlight->value == 7, "and goes up a sixteenth");
        Spin(0.2);
        PASS(listener->brightness == 4, "brightness changes are posted too");

        [keys pressKeysym:XF86XK_WLAN];
        [keys waitUntilDone];
        PASS(radios->on, "the radio key switches the radios where it is grabbed");

        float before = sound->volume;
        [keys pressKeysym:XF86XK_AudioPlay];
        [keys pressKeysym:XF86XK_AudioNext];
        [keys waitUntilDone];
        PASS(([commands isEqual:@[ @"PlayPause", @"Next" ]]) && transportOnMain,
             "transport keys go to the transport on the main thread");
        PASS(Near(sound->volume, before), "and touch no backend");
        [[NSNotificationCenter defaultCenter] removeObserver:listener];
    END_SET("the keys")

    START_SET("no devices")
        MBMediaKeys *keys = [[[MBMediaKeys alloc] initWithSound:^id {
            return nil;
        } backlight:^id {
            return nil;
        } radios:^id {
            return nil;
        }] autorelease];
        Listener *listener = [[Listener new] autorelease];
        [[NSNotificationCenter defaultCenter] addObserver:listener selector:@selector(heard:)
                                                     name:MBMediaVolumeChangedNotification
                                                   object:nil];
        for (NSNumber *keysym in MBMediaKeysyms(YES)) {
            if (MBMediaTransportCommand([keysym unsignedLongValue]) == nil) {
                [keys pressKeysym:[keysym unsignedLongValue]];
            }
        }
        [keys pressKeysym:XF86XK_AudioPlay];
        [keys waitUntilDone];
        Spin(0.2);
        PASS(listener->volume == 0, "without a sound device the keys do nothing and say nothing");
        [[NSNotificationCenter defaultCenter] removeObserver:listener];
    END_SET("no devices")

    [pool release];
    return 0;
}
