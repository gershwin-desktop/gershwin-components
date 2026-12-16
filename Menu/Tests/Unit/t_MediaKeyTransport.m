/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Menu grabbed the volume, mute, microphone and brightness keys, but not
   play, pause, stop, next or previous, though the media extra says a media
   key presses play/pause.  The test hands MediaKeyController a stand-in for
   the shortcut manager that records what it is asked to grab, presses each
   recorded key the way the manager would, and checks what reaches a
   stand-in for the media hub.  Headless: no display, no sound, no player. */

#import <Foundation/Foundation.h>
#import <X11/Xlib.h>
#import <X11/XF86keysym.h>
#import "Testing.h"

#import "MediaKeyController.h"
#import "GSMediaControl.h"
#import "SoundBackendFactory.h"
#import "BacklightBackend.h"

/* No hardware: the keys under test never reach it. */
id<SoundBackend> SoundBackendCreateDefault(void)
{
    return nil;
}

id<BacklightBackend> BacklightBackendCreateDefault(void)
{
    return nil;
}

/* Records what X11ShortcutManager would grab, keysym -> target and action. */
@interface RecordingManager : NSObject
{
@public
    NSMutableDictionary *grabs;
}
- (BOOL)registerXF86Key:(KeySym)keysym target:(id)target action:(SEL)action;
@end

@implementation RecordingManager

- (id)init
{
    self = [super init];
    grabs = [[NSMutableDictionary alloc] init];
    return self;
}

- (void)dealloc
{
    [grabs release];
    [super dealloc];
}

- (BOOL)registerXF86Key:(KeySym)keysym target:(id)target action:(SEL)action
{
    [grabs setObject:@[ target, NSStringFromSelector(action) ]
              forKey:[NSNumber numberWithUnsignedLong:(unsigned long)keysym]];
    return YES;
}

/* What the manager does when the key goes down. */
- (BOOL)press:(KeySym)keysym
{
    NSArray *grab = [grabs objectForKey:[NSNumber numberWithUnsignedLong:(unsigned long)keysym]];
    if (grab == nil) {
        return NO;
    }
    [[grab objectAtIndex:0] performSelector:NSSelectorFromString([grab objectAtIndex:1])];
    return YES;
}

@end

/* Stands in for the media hub, recording the commands it is given. */
@interface RecordingControl : NSObject <GSMediaControl>
{
@public
    NSMutableArray *commands;
}
@end

@implementation RecordingControl

- (id)init
{
    self = [super init];
    commands = [[NSMutableArray alloc] init];
    return self;
}

- (void)dealloc
{
    [commands release];
    [super dealloc];
}

- (BOOL)play { [commands addObject:@"play"]; return YES; }
- (BOOL)pause { [commands addObject:@"pause"]; return YES; }
- (BOOL)playPause { [commands addObject:@"playPause"]; return YES; }
- (BOOL)stop { [commands addObject:@"stop"]; return YES; }
- (BOOL)next { [commands addObject:@"next"]; return YES; }
- (BOOL)previous { [commands addObject:@"previous"]; return YES; }
- (BOOL)hasPlayers { return YES; }
- (bycopy NSString *)playbackStatus { return @"Playing"; }
- (bycopy NSString *)identity { return @"Recording Control"; }
- (bycopy NSString *)playersPropertyList { return @"()"; }
- (BOOL)usePlayer:(bycopy NSString *)identifier { return NO; }
- (void)refresh { }

@end

/* The controller, steering the stand-in instead of the real hub. */
@interface TestKeys : MediaKeyController
{
@public
    RecordingControl *control;
}
@end

@implementation TestKeys
- (id<GSMediaControl>)mediaControl
{
    return control;
}
@end

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    RecordingManager *manager = [[RecordingManager alloc] init];
    TestKeys *keys = [[TestKeys alloc] initWithShortcutManager:(X11ShortcutManager *)manager];
    RecordingControl *control = [[RecordingControl alloc] init];
    keys->control = control;

    PASS([manager->grabs objectForKey:[NSNumber numberWithUnsignedLong:XF86XK_AudioRaiseVolume]] != nil,
         "the volume keys are grabbed, as before");

    struct { KeySym keysym; const char *name; NSString *command; } transport[] = {
        { XF86XK_AudioPlay, "play", @"playPause" },
        { XF86XK_AudioPause, "pause", @"pause" },
        { XF86XK_AudioStop, "stop", @"stop" },
        { XF86XK_AudioNext, "next", @"next" },
        { XF86XK_AudioPrev, "previous", @"previous" },
    };
    for (unsigned i = 0; i < sizeof(transport) / sizeof(transport[0]); i++) {
        [control->commands removeAllObjects];
        BOOL grabbed = [manager press:transport[i].keysym];
        PASS(grabbed, "the %s key is grabbed (S24)", transport[i].name);
        PASS(grabbed && [control->commands isEqualToArray:@[ transport[i].command ]],
             "and pressing it sends %s to the player",
             [transport[i].command UTF8String]);
    }

    [keys release];
    [control release];
    [manager release];
    [pool release];
    return 0;
}
