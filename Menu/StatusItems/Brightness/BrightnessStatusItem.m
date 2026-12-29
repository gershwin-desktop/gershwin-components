/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The display's brightness: an icon on the bar, and a menu with the level,
 * brighter and darker. */

#import "StatusItemRefresh.h"
#import "BacklightBackend.h"

/* What Menu posts in its own process when the brightness keys changed the
   backlight; known by name, as the item links nothing of Menu's. */
static NSString *const BrightnessChangedNotification = @"BrightnessChanged";

@interface BrightnessStatusItem : NSObject
@property (nonatomic, readonly) NSStatusItem *item;
- (void)refresh;
/* The backlight; nil leaves the item out. */
- (id<BacklightBackend>)createBackend;
- (int)percent;
@end

@implementation BrightnessStatusItem
{
    id<BacklightBackend> _backend;
    int _current;
    int _maximum;
}

- (instancetype)init
{
    id<BacklightBackend> backend = [self createBackend];
    if (backend == nil) {
        return nil;
    }
    self = [super init];
    _item = StatusItemMake(self, NSLocalizedString(@"Brightness", nil));
    if (_item == nil) {
        return nil;
    }
    _backend = backend;
    [self refresh];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refresh)
                                                 name:BrightnessChangedNotification
                                               object:nil];
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (id<BacklightBackend>)createBackend
{
    return BacklightBackendCreateDefault();
}

- (int)percent
{
    return _maximum > 0 ? (int)((float)_current / (float)_maximum * 100.0f) : 0;
}

/* Nothing else tells of a change; the keys post, the menu reads. */
- (void)refresh
{
    _current = [_backend current];
    _maximum = [_backend maximum];
    StatusItemShow(_item, nil, StatusItemImage([self class], @"brightness"), nil);
}

/* No timer: the level is read again when the menu opens, the only time
   it is shown. */
- (void)fillMenu:(NSMenu *)menu
{
    [self refresh];
    NSString *level = NSLocalizedString(@"Brightness %d%%", @"Brightness extra: current brightness");
    StatusItemAddLine(menu, [NSString stringWithFormat:level, [self percent]], NULL, nil);
    [menu addItem:[NSMenuItem separatorItem]];
    StatusItemAddLine(menu, NSLocalizedString(@"Increase", @"Brightness extra: brighter"),
                      @selector(brightnessUp:), self);
    StatusItemAddLine(menu, NSLocalizedString(@"Decrease", @"Brightness extra: darker"),
                      @selector(brightnessDown:), self);
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItem:StatusItemPreferencesItem(@"Display", NSLocalizedString(@"Display",
                                                   @"Menu extra: the name of the extra's pane"))];
}

/* Seven steps from the darkest to the brightest, never quite dark. */
- (void)step:(int)direction
{
    int lowest = MAX(_maximum / 100, 1);
    int step = MAX((_maximum - lowest) / 7, 1);
    [_backend set:MAX(lowest, MIN(_current + direction * step, _maximum))];
    [self refresh];
}

- (void)brightnessUp:(id)sender
{
    [self step:1];
}

- (void)brightnessDown:(id)sender
{
    [self step:-1];
}

@end
