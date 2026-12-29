/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The clock on the bar: the time, and a menu with the date, the world
 * clock and the Date and Time preferences.  A status item like any
 * program's: made through [NSStatusBar systemStatusBar], nothing else of
 * Menu's is used.  Its strings are in Shared, with every built-in item's. */

#import <AppKit/AppKit.h>
#import "StatusBar.h"
#import "StatusItemRefresh.h"
#import "WorldClockList.h"
#include <time.h>

@interface ClockStatusItem : NSObject
@end

@implementation ClockStatusItem
{
    NSStatusItem *_item;
    NSMenu *_menu;
    NSMenuItem *_dateItem;
    NSMenu *_worldMenu;
    BOOL _worldOpen;
    NSDateFormatter *_dateFormatter;
    NSDateFormatter *_worldFormatter;
    NSTimer *_tick;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        NSStatusBar *bar = [NSStatusBar systemStatusBar];
        if (bar == nil) {
            return nil;
        }
        /* As wide as the widest time, so the bar does not move each
           minute: the digits' width and the room the bar's titles have. */
        NSFont *font = [NSFont menuBarFontOfSize:0];
        CGFloat digits = [@"88:88" sizeWithAttributes:@{NSFontAttributeName: font}].width;
        _item = [bar statusItemWithLength:ceil(digits) + 16.0];
        [[_item button] setToolTip:NSLocalizedString(@"Date and Time", @"Clock: tool tip")];
        [_item setMenu:[self buildMenu]];
        [self tick:nil];
    }
    return self;
}

- (void)dealloc
{
    [_tick invalidate];
}

/* The formatters are made when the menu first needs them, not at load:
   a date formatter loads the locale's calendar and date patterns, about
   3 MB resident, which a clock whose menu is never opened, or a hidden
   one (every status item is loaded), does not need. */
- (NSDateFormatter *)dateFormatter
{
    if (_dateFormatter == nil) {
        _dateFormatter = [[NSDateFormatter alloc] init];
        [_dateFormatter setTimeStyle:NSDateFormatterNoStyle];
        [_dateFormatter setDateStyle:NSDateFormatterFullStyle];
    }
    return _dateFormatter;
}

- (NSDateFormatter *)worldFormatter
{
    if (_worldFormatter == nil) {
        /* Fixed 24-hour time in the world clock: a dozen zones read better
           in one format than with a morning or afternoon mark per row. */
        _worldFormatter = [[NSDateFormatter alloc] init];
        [_worldFormatter setDateFormat:@"HH:mm"];
    }
    return _worldFormatter;
}

- (NSMenu *)buildMenu
{
    _menu = [[NSMenu alloc] initWithTitle:@"Clock"];
    /* The items say whether they are enabled: an automatic menu would turn
       World Clock off while its submenu is still empty. */
    [_menu setAutoenablesItems:NO];
    /* GNUstep declares every delegate method required; only the three
       below are used. */
    [_menu setDelegate:(id<NSMenuDelegate>)self];
    _dateItem = [[NSMenuItem alloc] initWithTitle:@"" action:NULL keyEquivalent:@""];
    [_dateItem setEnabled:NO];
    [_menu addItem:_dateItem];
    [_menu addItem:[NSMenuItem separatorItem]];

    _worldMenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"World Clock",
                                                                  @"Clock: world clock")];
    [_worldMenu setAutoenablesItems:NO];
    [_worldMenu setDelegate:(id<NSMenuDelegate>)self];
    NSMenuItem *world = [[NSMenuItem alloc]
        initWithTitle:NSLocalizedString(@"World Clock", @"Clock: world clock")
               action:NULL keyEquivalent:@""];
    [world setSubmenu:_worldMenu];
    [_menu addItem:world];
    [_menu addItem:[NSMenuItem separatorItem]];

    [_menu addItem:StatusItemPreferencesItem(@"TimeZone",
        NSLocalizedString(@"Date and Time", @"Menu extra: the name of the extra's pane"))];
    return _menu;
}

/* The time now, and the next tick on the next minute: the title changes
   exactly when the minute does (ARCHITECTURE "Timers": Clock). */
- (void)tick:(NSTimer *)timer
{
    (void)timer;
    time_t now = time(NULL);
    struct tm local;
    char text[16] = "??:??";
    if (localtime_r(&now, &local) != NULL) {
        strftime(text, sizeof(text), "%H:%M", &local);
    }
    [[_item button] setTitle:[NSString stringWithUTF8String:text]];
    if (_worldOpen) {
        [self fillWorldClock];
    }
    NSTimeInterval wait = 60.0 - fmod([[NSDate date] timeIntervalSince1970], 60.0) + 0.05;
    _tick = [NSTimer timerWithTimeInterval:wait target:self selector:@selector(tick:)
                                  userInfo:nil repeats:NO];
    /* An open menu runs the event tracking mode, which keeps the time on
       the bar and in the world clock moving too. */
    for (NSString *mode in @[ NSDefaultRunLoopMode, NSEventTrackingRunLoopMode,
                              NSModalPanelRunLoopMode ]) {
        [[NSRunLoop currentRunLoop] addTimer:_tick forMode:mode];
    }
}

/* One city per offset, the user's own zone marked, nearest first
   (WorldClockList). */
- (void)fillWorldClock
{
    NSDate *now = [NSDate date];
    [_worldMenu removeAllItems];
    NSDateFormatter *formatter = [self worldFormatter];
    for (WorldClockEntry *entry in [WorldClockList worldClockEntriesForDate:now
                                                               userTimeZone:[NSTimeZone localTimeZone]]) {
        [formatter setTimeZone:[NSTimeZone timeZoneWithName:[entry timeZoneName]]];
        NSString *title = [NSString stringWithFormat:@"%@ %@",
            NSLocalizedString([entry cityName], @"Clock: world clock city"),
            [formatter stringFromDate:now]];
        NSMenuItem *row = [[NSMenuItem alloc] initWithTitle:title action:NULL keyEquivalent:@""];
        [row setEnabled:NO];
        if ([entry isUserZone]) {
            [row setState:NSOnState];
        }
        [_worldMenu addItem:row];
    }
}

- (void)menuNeedsUpdate:(NSMenu *)menu
{
    if (menu == _worldMenu) {
        [self fillWorldClock];
    } else if (_dateFormatter != nil) {
        /* The toolkit also asks while the menu is built and for key
           equivalents; the date waits for the first opening (below). */
        [self fillDate];
    }
}

- (void)menuWillOpen:(NSMenu *)menu
{
    if (menu == _worldMenu) {
        _worldOpen = YES;
    } else {
        [self fillDate];
    }
}

- (void)fillDate
{
    [_dateItem setTitle:[[self dateFormatter] stringFromDate:[NSDate date]]];
}

- (void)menuDidClose:(NSMenu *)menu
{
    if (menu == _worldMenu) {
        _worldOpen = NO;
    }
}

@end
