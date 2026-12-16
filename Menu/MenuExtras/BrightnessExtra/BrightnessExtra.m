/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BrightnessExtra.h"
#import "GSMenuExtraContext.h"

#import "BacklightBackend.h"
#import "MediaKeyController.h"

static const BOOL kShowTextInMenuBar = NO;

@implementation BrightnessExtra
{
    id<BacklightBackend> _backend;
    int _current;
    int _maximum;
    GSMenuExtraContext *_context;
    BOOL _running;
}

- (void)dealloc
{
    [self menuExtraWillUnload];
#if !__has_feature(objc_arc)
    [super dealloc];
#endif
}

- (void)updateBrightness
{
    if (!_running) return;
    _current = [_backend current];
    _maximum = [_backend maximum];
}

- (void)refreshBrightnessPresentation
{
    @try {
        if (!_running) return;
        int oldCurrent = _current;
        int oldMaximum = _maximum;

        [self updateBrightness];
        if (oldCurrent != _current || oldMaximum != _maximum) {
            [_context invalidatePresentation];
        }
    } @catch (NSException *e) {
        NSLog(@"BrightnessExtra: exception in refreshBrightnessPresentation: %@", e);
    }
}

- (int)percent
{
    if (_maximum <= 0) return 0;
    return (int)((float)_current / (float)_maximum * 100.0f);
}

#pragma mark - System compatibility

- (BOOL)isCompatibleWithSystem
{
    id<BacklightBackend> backend = BacklightBackendCreateDefault();
    BOOL compatible = (backend != nil);
    RELEASE(backend);
    return compatible;
}

#pragma mark - GSMenuExtra

- (NSMenu *)menu
{
    NSMenu *m = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Brightness", nil)];

    int pct = [self percent];
    NSString *label = [NSString stringWithFormat:NSLocalizedString(@"Brightness %d%%", @"Brightness extra: current brightness"), pct];
    NSMenuItem *labelItem = [[NSMenuItem alloc] initWithTitle:label
                                                       action:NULL
                                                keyEquivalent:@""];
    [labelItem setEnabled:NO];
    [m addItem:labelItem];

    [m addItem:[NSMenuItem separatorItem]];

    NSMenuItem *up = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Increase", @"Brightness extra: brighter")
                                                action:@selector(brightnessUp:)
                                         keyEquivalent:@""];
    [up setTarget:self];
    [m addItem:up];

    NSMenuItem *dn = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Decrease", @"Brightness extra: darker")
                                                action:@selector(brightnessDown:)
                                         keyEquivalent:@""];
    [dn setTarget:self];
    [m addItem:dn];

    [m addItem:[NSMenuItem separatorItem]];

    [m addItem:[_context preferencesItemForPane:@"Display" label:NSLocalizedString(@"Display", @"Menu extra: the name of the extra's pane")]];

    return m;
}

- (NSImage *)image
{
    return [NSImage imageNamed:@"brightness"];
}

- (NSString *)title
{
    if (!kShowTextInMenuBar) return @"";
    return [NSString stringWithFormat:@"%d%%", [self percent]];
}

- (void)setContext:(GSMenuExtraContext *)context
{
    _context = context;
}

- (void)brightnessChanged:(NSNotification *)n
{
    (void)n;
    [self refreshBrightnessPresentation];
}

- (void)menuExtraDidLoad
{
    @try {
        _running = YES;
        _backend = BacklightBackendCreateDefault();
        [self refreshBrightnessPresentation];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(brightnessChanged:)
                                                      name:MediaKeyBrightnessChangedNotification
                                                    object:nil];
    } @catch (NSException *e) {
        NSLog(@"BrightnessExtra: exception in menuExtraDidLoad: %@", e);
        _running = NO;
        DESTROY(_backend);
        _context = nil;
    }
}

- (void)menuExtraWillOpenMenu
{
    [self refreshBrightnessPresentation];
}

- (void)menuExtraWillUnload
{
    _running = NO;
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    DESTROY(_backend);
}

/* The manager's two-second tick.  The brightness also changes without
   this extra hearing of it (the Display pane, a key the firmware handles,
   another program), so it is read again on every tick; the read is a
   sysfs file or an ioctl, quick enough for the main thread, and the bar is
   redrawn only when the value changed. */
- (void)tick
{
    @try {
        if (!_running) {
            return;
        }
        [self refreshBrightnessPresentation];
    } @catch (NSException *e) {
        NSLog(@"BrightnessExtra: exception in tick: %@", e);
    }
}

- (void)refreshMenuItems:(NSMenu *)submenu
{
    if ([submenu numberOfItems] > 0) {
        NSMenuItem *item = [submenu itemAtIndex:0];
        [item setTitle:[NSString stringWithFormat:NSLocalizedString(@"Brightness %d%%", @"Brightness extra: current brightness"),
                                                  [self percent]]];

    }
}

#pragma mark - Actions

- (void)brightnessUp:(id)sender
{
    @try {
        (void)sender;
        int step = (_maximum - MAX(_maximum / 100, 1)) / 7;
        if (step < 1) step = 1;
        int newVal = _current + step;
        if (newVal > _maximum) newVal = _maximum;
        [_backend set:newVal];
        [self refreshBrightnessPresentation];
    } @catch (NSException *e) {
        NSLog(@"BrightnessExtra: exception in brightnessUp: %@", e);
    }
}

- (void)brightnessDown:(id)sender
{
    @try {
        (void)sender;
        int step = (_maximum - MAX(_maximum / 100, 1)) / 7;
        if (step < 1) step = 1;
        int newVal = _current - step;
        if (newVal < MAX(_maximum / 100, 1)) newVal = MAX(_maximum / 100, 1);
        [_backend set:newVal];
        [self refreshBrightnessPresentation];
    } @catch (NSException *e) {
        NSLog(@"BrightnessExtra: exception in brightnessDown: %@", e);
    }
}

@end
