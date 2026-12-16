/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The output volume on the bar, and a menu with the volume, JACK's state
 * while it is on, mute, louder and quieter. */

#import "StatusItemRefresh.h"
#import "SoundBackendFactory.h"
#import "JackSupervisor.h"
#import <dispatch/dispatch.h>

/* What Menu posts in its own process when the volume keys changed the
   volume; known by name, as the item links nothing of Menu's. */
static NSString *const SoundVolumeChangedNotification = @"SoundVolumeChanged";

@interface SoundStatusItem : NSObject
@property (nonatomic, readonly) NSStatusItem *item;
- (void)refresh;
/* Made off the main thread: finding the sound system runs aplay, arecord
   or sysctl. */
- (id<SoundBackend>)createBackend;
- (JackSupervisor *)createJackSupervisor;
@property (nonatomic, readonly) int percent;
@property (nonatomic, readonly) BOOL muted;
@end

/* The JACK line, only while JACK is on.  The library words it through the
   program's strings, which are Menu.app's in the old Menu and none in
   MenuNext, so its English lines are this bundle's keys: the fixed ones
   are translated as they come, the running one is worded here again with
   the bundle's format and the library's numbers. */
static NSString *SoundJackLine(NSDictionary *status)
{
    NSString *line = [JackSupervisor menuTitleForStatus:status];
    if (line == nil || ![status[JackStatusState] isEqualToString:JackStateRunning]) {
        return line != nil ? NSLocalizedString(line, @"Sound extra: JACK status") : nil;
    }
    NSUInteger rate = [status[JackStatusSampleRate] unsignedIntegerValue];
    NSString *khz = rate % 1000 == 0 ? [NSString stringWithFormat:@"%lu", (unsigned long)(rate / 1000)]
                                     : [NSString stringWithFormat:@"%.1f", rate / 1000.0];
    return [NSString stringWithFormat:NSLocalizedString(@"JACK: running, %@ kHz, %lu frames",
                                                        @"Sound extra: JACK status"),
                     khz, (unsigned long)[status[JackStatusBufferFrames] unsignedIntegerValue]];
}

@implementation SoundStatusItem
{
    id<SoundBackend> _backend;
    BOOL _available;
    JackSupervisor *_jack;
}

- (instancetype)init
{
    self = [super init];
    _item = StatusItemMake(self, NSLocalizedString(@"Sound", nil));
    if (_item == nil) {
        return nil;
    }
    /* Menu runs for the whole session, so it is the one place that can
       keep jackd and its bridges going while the person has JACK on. */
    _jack = [self createJackSupervisor];
    [_jack start];
    [self refresh];
    /* The volume keys are Menu's own and work without this item; it
       only shows what they did. */
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refresh)
                                                 name:SoundVolumeChangedNotification
                                               object:nil];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        id<SoundBackend> backend = [self createBackend];
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_backend = backend;
            [self refresh];
        });
    });
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    /* Before the backend goes: ALSA programs must not be left on an
       .asoundrc that points at a jackd being stopped. */
    [_jack stop];
}

- (id<SoundBackend>)createBackend
{
    return SoundBackendCreateDefault();
}

- (JackSupervisor *)createJackSupervisor
{
    return [[JackSupervisor alloc] init];
}

- (void)refresh
{
    _available = [_backend isAvailable];
    float volume = _available ? [_backend outputVolume] : 0.0f;
    _muted = _available && [_backend isOutputMuted];
    _percent = MAX(0, MIN((int)(volume * 100.0f), 100));
    NSString *icon = _muted ? @"volume-muted"
                   : volume < 0.33f ? @"volume-low"
                   : volume < 0.66f ? @"volume-medium" : @"volume-high";
    StatusItemShow(_item, nil, StatusItemImage([self class], icon), nil);
}

- (void)fillMenu:(NSMenu *)menu
{
    if (_available) {
        NSString *volume = NSLocalizedString(@"Volume %d%%", @"Sound extra: current volume");
        StatusItemAddLine(menu, [NSString stringWithFormat:volume, _percent], NULL, nil);
    } else {
        StatusItemAddLine(menu, NSLocalizedString(@"Sound: Unavailable", @"Sound extra: no sound backend"),
                          NULL, nil);
    }
    NSString *jack = SoundJackLine([_jack statusDictionary]);
    if (jack != nil) {
        StatusItemAddLine(menu, jack, NULL, nil);
    }
    if (!_available) {
        return;
    }
    [menu addItem:[NSMenuItem separatorItem]];
    [StatusItemAddLine(menu, NSLocalizedString(@"Mute", @"Sound extra: mute toggle"),
                       @selector(toggleMute:), self) setState:_muted ? NSOnState : NSOffState];
    [StatusItemAddLine(menu, NSLocalizedString(@"Volume Up", @"Sound extra: louder"),
                       @selector(volumeUp:), self) setEnabled:!_muted];
    [StatusItemAddLine(menu, NSLocalizedString(@"Volume Down", @"Sound extra: quieter"),
                       @selector(volumeDown:), self) setEnabled:!_muted];
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItem:StatusItemPreferencesItem(@"Sound", NSLocalizedString(@"Sound",
                                                 @"Menu extra: the name of the extra's pane"))];
}

- (void)toggleMute:(id)sender
{
    [_backend setOutputMuted:![_backend isOutputMuted]];
    [self refresh];
}

/* Seven steps from the quietest to the loudest, never quite silent. */
- (void)step:(float)direction
{
    float volume = [_backend outputVolume] + direction * (1.0f - 0.01f) / 7.0f;
    [_backend setOutputVolume:MAX(0.01f, MIN(volume, 1.0f))];
    [self refresh];
}

- (void)volumeUp:(id)sender
{
    [self step:1.0f];
}

- (void)volumeDown:(id)sender
{
    [self step:-1.0f];
}

@end
