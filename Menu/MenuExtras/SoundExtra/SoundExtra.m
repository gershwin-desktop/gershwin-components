/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SoundExtra.h"
#import "SoundBackendFactory.h"
#import "GSMenuExtraContext.h"
#import "MediaKeyController.h"
#import "JackSupervisor.h"


static const BOOL kShowTextInMenuBar = NO;
static const NSInteger kJackStatusTag = 4711;
/* The items -refreshMenuItems: updates are found by tag: their titles are
   localized, so comparing titles would only work in English. */
static const NSInteger kVolumeLevelTag = 4712;
static const NSInteger kVolumeStepTag = 4713;
static const NSInteger kMuteTag = 4714;

static NSString *SoundVolumeTitle(int pct)
{
    return [NSString stringWithFormat:NSLocalizedString(@"Volume %d%%", @"Sound extra: current volume"), pct];
}

@implementation SoundExtra
{
    BOOL _running;
    float _volume;
    BOOL _muted;
    BOOL _backendAvailable;
    GSMenuExtraContext *_context;
    id<SoundBackend> _backend;
    JackSupervisor *_jack;
}

- (void)dealloc
{
    [self menuExtraWillUnload];
#if !__has_feature(objc_arc)
    [super dealloc];
#endif
}

- (void)setContext:(GSMenuExtraContext *)context
{
    _context = context;
}

- (void)updateState
{
    float oldVolume = _volume;
    BOOL oldMuted = _muted;
    BOOL wasAvailable = _backendAvailable;
    _backendAvailable = [_backend isAvailable];
    if (!_backendAvailable) {
        _volume = 0.0f;
        _muted = NO;
        if (wasAvailable || oldVolume != _volume || oldMuted != _muted) {
            [_context invalidatePresentation];
        }
        return;
    }
    _volume = [_backend outputVolume];
    _muted = [_backend isOutputMuted];
    if (oldVolume != _volume || oldMuted != _muted) {
        [_context invalidatePresentation];
    }
}

- (NSString *)volumeLabel
{
    int pct = (int)(_volume * 100.0f);
    if (pct < 0) pct = 0;
    if (pct > 100) pct = 100;
    return SoundVolumeTitle(pct);
}

#pragma mark - GSMenuExtra

// The JACK line exists only while UseJack is on.
- (void)addJackStatusItemTo:(NSMenu *)m
{
    NSString *title = [JackSupervisor menuTitleForStatus:[_jack statusDictionary]];
    if (title == nil) return;
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:NULL keyEquivalent:@""];
    [item setTag:kJackStatusTag];
    [item setEnabled:NO];
    [m addItem:item];
}

- (NSMenu *)menu
{
    if (!_backendAvailable) {
        NSMenu *m = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Sound", nil)];
        NSMenuItem *na = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Sound: Unavailable", @"Sound extra: no sound backend")
                                                    action:NULL
                                             keyEquivalent:@""];
        [na setEnabled:NO];
        [m addItem:na];
        [self addJackStatusItemTo:m];
        return m;
    }

    BOOL muted = _muted;
    int pct = (int)(_volume * 100.0f);
    if (pct < 0) pct = 0;
    if (pct > 100) pct = 100;
    NSMenu *m = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Sound", nil)];

    NSMenuItem *volItem = [[NSMenuItem alloc] initWithTitle:SoundVolumeTitle(pct)
                                                       action:NULL
                                                keyEquivalent:@""];
    [volItem setTag:kVolumeLevelTag];
    [volItem setEnabled:NO];
    [m addItem:volItem];
    [self addJackStatusItemTo:m];

    [m addItem:[NSMenuItem separatorItem]];

    NSMenuItem *muteItem = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Mute", @"Sound extra: mute toggle")
                                                       action:@selector(toggleMute:)
                                                keyEquivalent:@""];
    [muteItem setTarget:self];
    [muteItem setTag:kMuteTag];
    [muteItem setState:muted ? NSOnState : NSOffState];
    [m addItem:muteItem];

    NSMenuItem *up = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Volume Up", @"Sound extra: louder")
                                                 action:@selector(volUp:)
                                          keyEquivalent:@""];
    [up setTarget:self];
    [up setTag:kVolumeStepTag];
    if (muted) [up setEnabled:NO];
    [m addItem:up];

    NSMenuItem *down = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Volume Down", @"Sound extra: quieter")
                                                   action:@selector(volDown:)
                                            keyEquivalent:@""];
    [down setTarget:self];
    [down setTag:kVolumeStepTag];
    if (muted) [down setEnabled:NO];
    [m addItem:down];

    [m addItem:[NSMenuItem separatorItem]];

    [m addItem:[_context preferencesItemForPane:@"Sound" label:NSLocalizedString(@"Sound", @"Menu extra: the name of the extra's pane")]];

    return m;
}

- (NSImage *)image
{
    NSString *name;
    if (_muted) {
        name = @"volume-muted";
    } else if (_volume < 0.33) {
        name = @"volume-low";
    } else if (_volume < 0.66) {
        name = @"volume-medium";
    } else {
        name = @"volume-high";
    }
    return [NSImage imageNamed:name];
}

- (NSString *)title
{
    if (!kShowTextInMenuBar) return @"";
    if (!_backendAvailable) return @"--";
    int pct = (int)(_volume * 100.0f);
    if (pct < 0) pct = 0;
    if (pct > 100) pct = 100;
    return [NSString stringWithFormat:@"%d%%", pct];
}

- (void)menuExtraDidLoad
{
    @try {
        _running = YES;
        /* Menu runs for the whole session, so it is the one place that can
           keep jackd and its bridges going while the user has JACK on. */
        _jack = [[JackSupervisor alloc] init];
        [_jack start];
        [self createBackendInBackground];
        /* The volume keys are handled by Menu itself, so they keep working
           when this extra is not shown; it only has to reflect the change. */
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(soundVolumeChanged:)
                                                     name:MediaKeySoundVolumeChangedNotification
                                                   object:nil];
    } @catch (NSException *e) {
        NSLog(@"SoundExtra: exception in menuExtraDidLoad: %@", e);
        _running = NO;
        [_jack stop];
        _jack = nil;
        DESTROY(_backend);
    }
}

/* Finding the sound system lists its devices with aplay, arecord or sysctl,
   which held up the menu bar's start by a tenth of a second.  The extra
   shows its icon at once and its state when the answer is there. */
- (void)createBackendInBackground
{
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            id<SoundBackend> backend = SoundBackendCreateDefault();
            BOOL available = [backend isAvailable];
            float volume = available ? [backend outputVolume] : 0.0f;
            BOOL muted = available ? [backend isOutputMuted] : NO;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!self->_running || self->_backend != nil) {
                    return;
                }
                self->_backend = backend;
                self->_backendAvailable = available;
                self->_volume = volume;
                self->_muted = muted;
                [self->_context invalidatePresentation];
            });
        }
    });
}

- (void)soundVolumeChanged:(NSNotification *)notification
{
    (void)notification;
    [self updateState];
}

- (void)menuExtraWillOpenMenu
{
    _backendAvailable = [_backend isAvailable];
    if (_backendAvailable) {
        _volume = [_backend outputVolume];
        _muted = [_backend isOutputMuted];
    }
}

- (void)refreshMenuItems:(NSMenu *)submenu
{
    int pct = (int)(_volume * 100.0f);
    if (pct < 0) pct = 0;
    if (pct > 100) pct = 100;
    BOOL muted = _muted;
    for (NSMenuItem *item in [submenu itemArray]) {
        NSInteger tag = [item tag];
        if (tag == kJackStatusTag) {
            NSString *jack = [JackSupervisor menuTitleForStatus:[_jack statusDictionary]];
            if (jack) {
                [item setTitle:jack];
            }
        } else if (tag == kVolumeStepTag) {
            [item setEnabled:!muted];
        } else if (tag == kVolumeLevelTag) {
            [item setTitle:SoundVolumeTitle(pct)];
        } else if (tag == kMuteTag) {
            [item setState:muted ? NSOnState : NSOffState];
        }
    }
}

- (void)menuExtraWillUnload
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    /* A backend still being looked for is not installed afterwards. */
    _running = NO;
    /* Before the backend goes: ALSA applications must not be left on a
       ~/.asoundrc that points at a jackd being stopped. */
    [_jack stop];
    _jack = nil;
    DESTROY(_backend);
}

- (void)refreshTimerFired:(NSTimer *)timer
{
    if (!_running) return;
    (void)timer;
    BOOL wasAvailable = _backendAvailable;
    _backendAvailable = [_backend isAvailable];
    if (!_backendAvailable) {
        _volume = 0.0f;
        if (wasAvailable) {
            [_context invalidatePresentation];
        }
        return;
    }
    float newVolume = [_backend outputVolume];
    if (newVolume != _volume) {
        _volume = newVolume;
        [_context invalidatePresentation];
    }
}

#pragma mark - Actions

- (void)toggleMute:(id)sender
{
    (void)sender;
    [_backend setOutputMuted:![_backend isOutputMuted]];
    [self updateState];
}

- (void)volUp:(id)sender
{
    (void)sender;
    float vol = [_backend outputVolume];
    vol += (1.0f - 0.01f) / 7.0f;
    if (vol > 1.0f) vol = 1.0f;
    [_backend setOutputVolume:vol];
    [self updateState];
}

- (void)volDown:(id)sender
{
    (void)sender;
    float vol = [_backend outputVolume];
    vol -= (1.0f - 0.01f) / 7.0f;
    if (vol < 0.01f) vol = 0.01f;
    [_backend setOutputVolume:vol];
    [self updateState];
}

@end
