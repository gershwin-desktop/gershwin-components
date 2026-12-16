/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The Sound and Brightness extras each had a -refreshTimerFired: that
   nothing called, so a volume or brightness another program changed showed
   only when something else redrew them.  They read their backend on the
   manager's two-second tick now.  The test drives the real extras with
   stand-in backends, changes the value behind their backs and calls -tick
   the way the manager does.  Headless: no sound, no backlight. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SoundExtra.h"
#import "BrightnessExtra.h"
#import "GSMenuExtraContext.h"
#import "MediaKeyController.h"

/* Defined beside MediaKeyController, which is not linked here. */
NSString * const MediaKeySoundVolumeChangedNotification = @"SoundVolumeChanged";
NSString * const MediaKeyBrightnessChangedNotification = @"BrightnessChanged";

/* Counts the redraws an extra asks for. */
@interface CountingContext : GSMenuExtraContext
{
@public
    volatile NSInteger invalidations;
}
@end

@implementation CountingContext
- (void)invalidatePresentation
{
    invalidations++;
}
@end

/* What -tick is, on the extras that have it: the manager probes for it. */
@interface NSObject (ExtraTick)
- (void)tick;
@end

#pragma mark - Stand-ins

/* The sound backend, as far as the extra asks it anything. */
@interface FakeSound : NSObject
{
@public
    volatile float volume;
    volatile BOOL muted;
}
@end

@implementation FakeSound
- (BOOL)isAvailable { return YES; }
- (float)outputVolume { return volume; }
- (BOOL)isOutputMuted { return muted; }
- (void)setOutputVolume:(float)v { volume = v; }
- (void)setOutputMuted:(BOOL)m { muted = m; }
@end

static FakeSound *theSound = nil;

id SoundBackendCreateDefault(void)
{
    return [theSound retain];
}

/* The extra keeps JACK going; nothing of that is under test here. */
@interface JackSupervisor : NSObject
+ (NSString *)menuTitleForStatus:(NSDictionary *)status;
- (void)start;
- (void)stop;
- (NSDictionary *)statusDictionary;
@end

@implementation JackSupervisor
+ (NSString *)menuTitleForStatus:(NSDictionary *)status { return nil; }
- (void)start { }
- (void)stop { }
- (NSDictionary *)statusDictionary { return nil; }
@end

@interface FakeBacklight : NSObject
{
@public
    int current;
    int maximum;
}
@end

@implementation FakeBacklight
- (int)current { return current; }
- (int)maximum { return maximum; }
- (void)set:(int)value { current = value; }
@end

static FakeBacklight *theBacklight = nil;

id BacklightBackendCreateDefault(void)
{
    return [theBacklight retain];
}

#pragma mark - Waiting

static BOOL WaitFor(NSTimeInterval seconds, BOOL (^test)(void))
{
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([deadline timeIntervalSinceNow] > 0) {
        NSAutoreleasePool *inner = [NSAutoreleasePool new];
        if (test()) {
            [inner release];
            return YES;
        }
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
        [inner release];
    }
    return test();
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    /* --- Sound --- */
    theSound = [[FakeSound alloc] init];
    theSound->volume = 0.5f;
    SoundExtra *sound = [[SoundExtra alloc] init];
    CountingContext *soundContext = [[CountingContext alloc] initWithManager:nil
                                                                  identifier:@"sound-test"];
    [sound setContext:soundContext];
    [sound menuExtraDidLoad];
    PASS(WaitFor(5.0, ^BOOL{ return soundContext->invalidations > 0; }),
         "the sound extra shows its backend's state once it has one");

    PASS([sound respondsToSelector:@selector(tick)],
         "the sound extra takes the manager's tick (S43)");
    NSInteger before = soundContext->invalidations;
    theSound->volume = 0.1f;   // another program turned it down
    if ([sound respondsToSelector:@selector(tick)]) {
        [sound tick];
    }
    PASS(WaitFor(3.0, ^BOOL{ return soundContext->invalidations > before; }),
         "a volume changed elsewhere is redrawn at the next tick");

    before = soundContext->invalidations;
    theSound->muted = YES;
    if ([sound respondsToSelector:@selector(tick)]) {
        [sound tick];
    }
    PASS(WaitFor(3.0, ^BOOL{ return soundContext->invalidations > before; }),
         "and so is a mute");

    if ([sound respondsToSelector:@selector(tick)]) {
        WaitFor(0.5, ^BOOL{ return NO; });
        before = soundContext->invalidations;
        [sound tick];
        WaitFor(1.0, ^BOOL{ return NO; });
        PASS(soundContext->invalidations == before,
             "a tick that finds nothing changed asks for no redraw");
    }
    [sound menuExtraWillUnload];

    /* --- Brightness --- */
    theBacklight = [[FakeBacklight alloc] init];
    theBacklight->current = 50;
    theBacklight->maximum = 100;
    BrightnessExtra *brightness = [[BrightnessExtra alloc] init];
    CountingContext *brightnessContext = [[CountingContext alloc] initWithManager:nil
                                                                       identifier:@"brightness-test"];
    [brightness setContext:brightnessContext];
    [brightness menuExtraDidLoad];

    PASS([brightness respondsToSelector:@selector(tick)],
         "the brightness extra takes the manager's tick (S43)");
    before = brightnessContext->invalidations;
    theBacklight->current = 80;   // another program turned it up
    if ([brightness respondsToSelector:@selector(tick)]) {
        [brightness tick];
    }
    PASS(brightnessContext->invalidations > before,
         "a brightness changed elsewhere is redrawn at the next tick");
    before = brightnessContext->invalidations;
    if ([brightness respondsToSelector:@selector(tick)]) {
        [brightness tick];
    }
    PASS(brightnessContext->invalidations == before,
         "and a tick that finds it unchanged asks for no redraw");
    [brightness menuExtraWillUnload];

    [sound release];
    [soundContext release];
    [brightness release];
    [brightnessContext release];
    [theSound release];
    [theBacklight release];
    [pool release];
    return 0;
}
