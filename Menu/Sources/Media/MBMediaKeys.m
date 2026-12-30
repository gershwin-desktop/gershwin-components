/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBMediaKeys.h"
#import "BacklightBackend.h"
#import "SoundBackendFactory.h"
#import "NetworkBackend.h"
#if !defined(__linux__)
#import "BSDBackend.h"
#import "NativeBSDBackend.h"
#endif
#include <X11/XF86keysym.h>
#include <math.h>

NSString *const MBMediaVolumeChangedNotification = @"SoundVolumeChanged";
NSString *const MBMediaBrightnessChangedNotification = @"BrightnessChanged";

/* Sixteen presses from silence to full volume and from dark to full
   brightness. */
static const int MBMediaSteps = 16;

#if defined(__linux__)
static const BOOL MBMediaRadios = NO;
#else
static const BOOL MBMediaRadios = YES;
#endif

NSArray *MBMediaKeysyms(BOOL radios)
{
    NSMutableArray *keysyms = [@[ @(XF86XK_AudioRaiseVolume), @(XF86XK_AudioLowerVolume),
                                  @(XF86XK_AudioMute), @(XF86XK_AudioMicMute),
                                  @(XF86XK_MonBrightnessUp), @(XF86XK_MonBrightnessDown),
                                  @(XF86XK_AudioPlay), @(XF86XK_AudioPause),
                                  @(XF86XK_AudioStop), @(XF86XK_AudioNext),
                                  @(XF86XK_AudioPrev) ] mutableCopy];
    if (radios) {
        [keysyms addObjectsFromArray:@[ @(XF86XK_WLAN), @(XF86XK_RFKill) ]];
    }
    return keysyms;
}

NSString *MBMediaTransportCommand(unsigned long keysym)
{
    return @{ @(XF86XK_AudioPlay): @"PlayPause", @(XF86XK_AudioPause): @"Pause",
              @(XF86XK_AudioStop): @"Stop", @(XF86XK_AudioNext): @"Next",
              @(XF86XK_AudioPrev): @"Previous" }[@(keysym)];
}

float MBMediaSteppedVolume(float volume, int steps)
{
    float grid = roundf(volume * MBMediaSteps) + (float)steps;
    return MAX(0.0f, MIN(grid / MBMediaSteps, 1.0f));
}

int MBMediaSteppedBrightness(int current, int maximum, int steps)
{
    int step = MAX(maximum / MBMediaSteps, 1);
    int lowest = MAX(maximum / 100, 1);
    return MAX(lowest, MIN(current + steps * step, maximum));
}

@implementation MBMediaKeys
{
    NSOperationQueue *_queue;
    /* Only touched on the queue. */
    id<SoundBackend> _sound;
    id<BacklightBackend> _backlight;
    id<NetworkBackend> _radios;
}

- (instancetype)init
{
    return [self initWithSound:^id {
        return SoundBackendCreateDefault();
    } backlight:^id {
        return BacklightBackendCreateDefault();
    } radios:^id {
#if defined(__linux__)
        return nil;
#else
        return [NativeBSDBackend isSupportedSystem] ? [[NativeBSDBackend alloc] init]
                                                    : [[BSDBackend alloc] init];
#endif
    }];
}

- (instancetype)initWithSound:(id (^)(void))sound backlight:(id (^)(void))backlight
                       radios:(id (^)(void))radios
{
    self = [super init];
    if (self) {
        _queue = [[NSOperationQueue alloc] init];
        [_queue setMaxConcurrentOperationCount:1];
        [_queue addOperationWithBlock:^{
            self->_sound = sound();
            self->_backlight = backlight();
            self->_radios = radios();
        }];
        _keysyms = MBMediaKeysyms(MBMediaRadios);
    }
    return self;
}

- (void)waitUntilDone
{
    [_queue waitUntilAllOperationsAreFinished];
}

/* Status items draw on the main thread. */
- (void)postOnMain:(NSString *)name
{
    [[NSNotificationCenter defaultCenter] performSelectorOnMainThread:@selector(postNotification:)
        withObject:[NSNotification notificationWithName:name object:nil] waitUntilDone:NO];
}

- (void)pressKeysym:(unsigned long)keysym
{
    NSString *command = MBMediaTransportCommand(keysym);
    if (command != nil) {
        if (self.transport != nil) {
            self.transport(command);
        }
        return;
    }
    [_queue addOperationWithBlock:^{
        [self hardwareKey:keysym];
    }];
}

/* On the queue. */
- (void)hardwareKey:(unsigned long)keysym
{
    id<SoundBackend> sound = _sound;
    id<BacklightBackend> backlight = _backlight;
    switch (keysym) {
        case XF86XK_AudioRaiseVolume:
        case XF86XK_AudioLowerVolume:
            /* A muted output would not let the change be heard. */
            if ([sound isOutputMuted]) {
                [sound setOutputMuted:NO];
            }
            [sound setOutputVolume:MBMediaSteppedVolume([sound outputVolume],
                                                        keysym == XF86XK_AudioRaiseVolume ? 1 : -1)];
            break;
        case XF86XK_AudioMute:
            [sound setOutputMuted:![sound isOutputMuted]];
            break;
        case XF86XK_AudioMicMute:
            /* The kernel drives the microphone LED from the switch (Q342). */
            [sound setInputMuted:![sound isInputMuted]];
            return;
        case XF86XK_MonBrightnessUp:
        case XF86XK_MonBrightnessDown:
            if (backlight != nil) {
                [backlight set:MBMediaSteppedBrightness([backlight current], [backlight maximum],
                                                        keysym == XF86XK_MonBrightnessUp ? 1 : -1)];
                [self postOnMain:MBMediaBrightnessChangedNotification];
            }
            return;
        default:
            if ([_radios isAvailable]) {
                [_radios setWLANEnabled:![_radios isWLANEnabled]];
            }
            return;
    }
    if (sound != nil) {
        [self postOnMain:MBMediaVolumeChangedNotification];
    }
}

@end
