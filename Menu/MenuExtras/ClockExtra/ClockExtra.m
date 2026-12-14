/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ClockExtra.h"
#import "GSMenuExtraContext.h"
#import "WorldClockList.h"
#import <time.h>


@implementation ClockExtra
{
    char _timeStr[64];
    NSDateFormatter *_timeFormatter;
    NSDateFormatter *_dateFormatter;
    NSDateFormatter *_worldClockTimeFormatter;
    NSMenuItem *_dateItem;
    NSMenu *_openGlobalSubmenu;
    NSTimer *_globalRefreshTimer;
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

- (NSMenu *)menu
{
    NSMenu *m = [[NSMenu alloc] initWithTitle:@"Clock"];
    /* The items say themselves whether they are enabled: an automatic
       menu would turn World Clock off while its submenu is still empty. */
    [m setAutoenablesItems:NO];

    _dateItem = [[NSMenuItem alloc] initWithTitle:[_dateFormatter stringFromDate:[NSDate date]]
                                           action:nil keyEquivalent:@""];
    [_dateItem setEnabled:NO];
    [m addItem:_dateItem];

    [m addItem:[NSMenuItem separatorItem]];

    /* A new World Clock submenu for every build.  MenuExtraManager hangs each
       menu it gets off a new menu bar item and, on menuNeedsUpdate:, asks
       for the next one while the previous one is still attached.  One
       submenu shared by all builds cannot serve that: NSMenuItem refuses a
       submenu that already has a supermenu, and detaching it from the
       previous item first makes the previous menu update, which re-enters
       this method through the manager and frees the previous items under
       the build still using them (Menu crashed at startup, on the second
       build).  The delegate methods below therefore work on the menu they
       are handed instead of on a remembered one. */
    NSMenu *globalSubmenu = [[NSMenu alloc] initWithTitle:
        NSLocalizedString(@"World Clock", @"Clock extra: world clock submenu title")];
    /* Not declared <NSMenuDelegate> in the header: this GNUstep's
       NSMenuDelegate protocol methods are all implicitly required (no
       @optional marker), and this class only needs the three below -
       same workaround MenuExtraManager uses for its own submenus. */
    [globalSubmenu setDelegate:(id<NSMenuDelegate>)self];
    /* Filled by menuNeedsUpdate: once it is opened: the rows need two dozen
       time zones and their calendars, which most opens of the clock menu
       never show. */

    NSMenuItem *globalItem = [[NSMenuItem alloc] initWithTitle:
        NSLocalizedString(@"World Clock", @"Clock extra: world clock menu item")
                                                          action:NULL
                                                   keyEquivalent:@""];
    [globalItem setSubmenu:globalSubmenu];
    [m addItem:globalItem];

    [m addItem:[NSMenuItem separatorItem]];
    [m addItem:[_context preferencesItemForPane:@"TimeZone" label:NSLocalizedString(@"Date and Time", @"Menu extra: the name of the extra's pane")]];

    return m;
}

#pragma mark - World Clock submenu (world clock)

/* Rebuilds the World Clock submenu's rows for "now" - one representative city
   per UTC offset, the user's own zone marked, sorted by how far each is
   from the user (see WorldClockList). Called when the submenu is about to
   be shown and, while it stays open, once a minute - a world clock that
   only knew the time at the moment you opened it would already be stale a
   minute later. */
- (void)rebuildGlobalSubmenuItems:(NSMenu *)submenu
{
    if (!submenu) return;

    NSDate *now = [NSDate date];
    NSTimeZone *userZone = [NSTimeZone localTimeZone];
    NSArray<WorldClockEntry *> *entries =
        [WorldClockList worldClockEntriesForDate:now userTimeZone:userZone];

    [submenu removeAllItems];
    for (WorldClockEntry *entry in entries) {
        [_worldClockTimeFormatter setTimeZone:[NSTimeZone timeZoneWithName:[entry timeZoneName]]];
        NSString *time = [_worldClockTimeFormatter stringFromDate:now];
        /* City and time only: abbreviations such as "-03" or "+04" are
           what the time zone database has for many zones, and they read as
           noise next to a city everyone recognizes. */
        /* WorldClockList names the cities in English (and the user's own
           zone after its database name); the strings files translate the
           ones that have a name of their own in a language. */
        NSString *city = NSLocalizedString([entry cityName], @"Clock extra: world clock city");
        NSString *title = [NSString stringWithFormat:@"%@ %@", city, time];

        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:NULL keyEquivalent:@""];
        [item setEnabled:NO];
        if ([entry isUserZone]) {
            [item setState:NSOnState];
        }
        [submenu addItem:item];
    }
}

- (void)menuNeedsUpdate:(NSMenu *)menu
{
    [self rebuildGlobalSubmenuItems:menu];
}

- (void)menuWillOpen:(NSMenu *)menu
{
    /* The one the minute timer keeps current while it stays open. */
    _openGlobalSubmenu = menu;
    [self rebuildGlobalSubmenuItems:menu];
    [_globalRefreshTimer invalidate];
    _globalRefreshTimer = [NSTimer timerWithTimeInterval:60.0
                                                    target:self
                                                  selector:@selector(globalSubmenuTick:)
                                                  userInfo:nil
                                                   repeats:YES];
    /* The menu's own tracking loop runs in NSEventTrackingRunLoopMode, which
       a timer scheduled the ordinary way is not in - it would sit silent
       until the submenu closed and only then fire, defeating the point. */
    [[NSRunLoop currentRunLoop] addTimer:_globalRefreshTimer forMode:NSDefaultRunLoopMode];
    [[NSRunLoop currentRunLoop] addTimer:_globalRefreshTimer forMode:NSEventTrackingRunLoopMode];
}

- (void)menuDidClose:(NSMenu *)menu
{
    if (menu != _openGlobalSubmenu) return;
    [_globalRefreshTimer invalidate];
    _globalRefreshTimer = nil;
    _openGlobalSubmenu = nil;
}

- (void)globalSubmenuTick:(NSTimer *)timer
{
    (void)timer;
    if (!_running) return;
    [self rebuildGlobalSubmenuItems:_openGlobalSubmenu];
}

- (NSImage *)image
{
    return nil;
}

- (NSString *)title
{
    time_t now = time(NULL);
    struct tm *lt = localtime(&now);
    if (lt) {
        strftime(_timeStr, sizeof(_timeStr), "%H:%M", lt);
    } else {
        strncpy(_timeStr, "??:??", sizeof(_timeStr) - 1);
        _timeStr[sizeof(_timeStr) - 1] = '\0';
    }
    return [NSString stringWithUTF8String:_timeStr];
}

- (CGFloat)preferredWidth
{
    NSFont *font = [NSFont menuBarFontOfSize:0];
    NSSize size = [@"88:88" sizeWithAttributes:@{ NSFontAttributeName: font }];
    return (CGFloat)((int)(size.width + 0.999)) + 8.0;
}

- (void)setContext:(GSMenuExtraContext *)context
{
    _context = context;
}

- (void)menuExtraWillOpenMenu
{
    [_dateItem setTitle:[_dateFormatter stringFromDate:[NSDate date]]];
}

- (void)menuExtraDidLoad
{
    @try {
        _running = YES;
        _timeFormatter = [[NSDateFormatter alloc] init];
        [_timeFormatter setTimeStyle:NSDateFormatterShortStyle];
        [_timeFormatter setDateStyle:NSDateFormatterNoStyle];

        _dateFormatter = [[NSDateFormatter alloc] init];
        [_dateFormatter setTimeStyle:NSDateFormatterNoStyle];
        [_dateFormatter setDateStyle:NSDateFormatterFullStyle];

        /* Fixed 24-hour "HH:mm", independent of locale - a world clock row
           mixes a dozen zones at once, each named by its city, so a
           consistent format reads
           better than a per-row AM/PM switch. The time zone is set on this
           formatter per row in -rebuildGlobalSubmenuItems. */
        _worldClockTimeFormatter = [[NSDateFormatter alloc] init];
        [_worldClockTimeFormatter setDateFormat:@"HH:mm"];
    } @catch (NSException *e) {
        NSLog(@"ClockExtra: exception in menuExtraDidLoad: %@", e);
        _running = NO;
        _timeFormatter = nil;
        _dateFormatter = nil;
        _worldClockTimeFormatter = nil;
        _dateItem = nil;
        _context = nil;
    }
}

- (void)menuExtraWillUnload
{
    _running = NO;
    [_globalRefreshTimer invalidate];
    _globalRefreshTimer = nil;
}

- (void)refresh:(NSTimer *)timer
{
    @try {
        if (!_running) return;
        (void)timer;
        [_context invalidatePresentation];
    } @catch (NSException *e) {
        NSLog(@"ClockExtra: exception in refresh:: %@", e);
    }
}

- (void)refreshMenuItems:(NSMenu *)submenu
{
    if ([submenu numberOfItems] > 0) {
        NSMenuItem *item = [submenu itemAtIndex:0];
        [item setTitle:[_dateFormatter stringFromDate:[NSDate date]]];
    }
}

@end
