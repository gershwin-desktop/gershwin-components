/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BatteryExtra.h"
#import "GSMenuExtraContext.h"
#import "CPUGovernorBackend.h"
#import "EnergyLidCloseOnce.h"
#import "EnergyLidBackend.h"
#import "EnergyPMSet.h"
#import <dispatch/dispatch.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>
#if defined(__FreeBSD__) || defined(__NetBSD__)
#import <sys/sysctl.h>
#endif


static const BOOL kShowTextInMenuBar = NO;

/* The manager ticks every extra every 2 seconds.  Reading the battery is a
   handful of file reads on Linux but spawns a few helper processes on the
   BSDs, so the periodic read is asked for only every fifth tick (10 s) on
   Linux and every fifteenth (30 s) elsewhere.  Opening the menu always reads
   afresh regardless of this counter, so nobody ever looks at a stale number. */
#if defined(__linux__)
static const int kBatteryRefreshTicks = 5;
#else
static const int kBatteryRefreshTicks = 15;
#endif

/* The power source and battery state are kept as the English words the
   system reports (and compared as such), so they are only translated here,
   where the menu shows them.  A word not listed is shown as reported. */
static NSString *BatteryLocalizedWord(NSString *word)
{
    static NSDictionary *words = nil;
    if (words == nil) {
        words = @{
            @"AC": NSLocalizedString(@"AC", @"Battery extra: power source, the power adapter"),
            @"Battery": NSLocalizedString(@"Battery", @"Battery extra: power source"),
            @"UPS": NSLocalizedString(@"UPS", @"Battery extra: power source, uninterruptible power supply"),
            @"Unknown": NSLocalizedString(@"Unknown", nil),
            @"Charging": NSLocalizedString(@"Charging", @"Battery extra: battery state"),
            @"Discharging": NSLocalizedString(@"Discharging", @"Battery extra: battery state"),
            @"Charged": NSLocalizedString(@"Charged", @"Battery extra: battery state"),
            @"Full": NSLocalizedString(@"Full", @"Battery extra: battery state"),
            @"Not Charging": NSLocalizedString(@"Not Charging", @"Battery extra: battery state"),
            @"Finishing Charge": NSLocalizedString(@"Finishing Charge", @"Battery extra: battery state"),
            @"Idle": NSLocalizedString(@"Idle", @"Battery extra: battery state"),
            @"High": NSLocalizedString(@"High", @"Battery extra: battery level"),
            @"Low": NSLocalizedString(@"Low", @"Battery extra: battery level"),
            @"Critical": NSLocalizedString(@"Critical", @"Battery extra: battery level"),
        };
    }
    return [words objectForKey:word] ?: word;
}


@implementation BatteryExtra
{
    int _percent;
    char _status[256];
    char _source[64];
    int _timeRemainingMinutes;
    BOOL _running;
    GSMenuExtraContext *_context;
    int _ticksSinceRefresh;
    EnergyLidCloseOnceArmer *_lidArmer;
    NSString *_lidUnsupportedReason;
    BOOL _loggedLidUnsupportedReason;
}

/* Nothing has been read yet: -1 makes menu and image report "unknown" instead
   of a plausible-looking 0% battery. */
- (instancetype)init
{
    self = [super init];
    if (self) {
        _percent = -1;
        _timeRemainingMinutes = -1;
    }
    return self;
}

- (void)setContext:(GSMenuExtraContext *)context
{
    _context = context;
}

- (void)dealloc
{
    [self menuExtraWillUnload];
#if !__has_feature(objc_arc)
    [super dealloc];
#endif
}

#pragma mark - Battery info (reused from EnergyController)

- (NSString *)readFile:(NSString *)path
{
    FILE *f = fopen([path UTF8String], "r");
    if (!f) return nil;
    char buf[64];
    if (!fgets(buf, sizeof(buf), f)) { fclose(f); return nil; }
    fclose(f);
    size_t len = strlen(buf);
    while (len > 0 && (buf[len-1] == '\n' || buf[len-1] == ' ')) buf[--len] = '\0';
    return [NSString stringWithUTF8String:buf];
}

- (NSString *)runCommand:(NSString *)cmd args:(NSArray *)args
{
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:cmd];
    if (args) [task setArguments:args];
    NSPipe *pipe = [NSPipe pipe];
    [task setStandardOutput:pipe];
    [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    @try {
        [task launch];
    } @catch (NSException *e) {
        return nil;
    }
    /* Read before wait - a child that fills the pipe buffer would deadlock
     * against waitUntilExit-first. */
    NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    NSString *s = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

/* One integer sysctl as text, nil when the system has no such value.  Read
   in process: the battery is asked every few seconds, and running sysctl(8)
   for each value cost four processes a time. */
- (NSString *)sysctlValue:(NSString *)name
{
#if defined(__FreeBSD__)
    int value = 0;
    size_t len = sizeof(value);
    if (sysctlbyname([name UTF8String], &value, &len, NULL, 0) != 0 || len != sizeof(value)) {
        return nil;
    }
    return [NSString stringWithFormat:@"%d", value];
#else
    (void)name;
    return nil;
#endif
}

- (void)updateBattery
{
    @try {
        if (!_running) return;
        strncpy(_source, "Unknown", sizeof(_source) - 1);
        _source[sizeof(_source) - 1] = '\0';
        _percent = -1;
        _status[0] = '\0';
        _timeRemainingMinutes = -1;

        /* Where powerd runs it is what knows the battery; NextBSD has no
           hw.acpi.battery sysctls for the FreeBSD branch below. */
        if ([EnergyPMSet isAvailable]) {
            NSDictionary *info = [EnergyPMSet readBatteryInfo];
            const char *src = [[info objectForKey:@"source"] UTF8String];
            const char *st = [[info objectForKey:@"status"] UTF8String];
            strncpy(_source, src, sizeof(_source) - 1);
            _source[sizeof(_source) - 1] = '\0';
            strncpy(_status, st, sizeof(_status) - 1);
            _status[sizeof(_status) - 1] = '\0';
            _percent = [[info objectForKey:@"percent"] intValue];
            _timeRemainingMinutes = [[info objectForKey:@"minutesRemaining"] intValue];
            return;
        }

#if defined(__linux__)
        NSString *acOnline = [self readFile:@"/sys/class/power_supply/AC/online"];
        NSString *battCap = [self readFile:@"/sys/class/power_supply/BAT0/capacity"];
        NSString *battStatus = [self readFile:@"/sys/class/power_supply/BAT0/status"];

        {
            const char *src = [acOnline isEqualToString:@"1"] ? "AC" : "Battery";
            strncpy(_source, src, sizeof(_source) - 1);
            _source[sizeof(_source) - 1] = '\0';
        }
        if ([battCap length] > 0) _percent = [battCap intValue];
        if ([battStatus length] > 0) {
            const char *s = [[battStatus capitalizedString] UTF8String];
            if (s) {
                strncpy(_status, s, sizeof(_status) - 1);
                _status[sizeof(_status) - 1] = '\0';
            }
        }

        // Time remaining
        NSString *energyNow = [self readFile:@"/sys/class/power_supply/BAT0/energy_now"];
        NSString *powerNow = [self readFile:@"/sys/class/power_supply/BAT0/power_now"];
        if ([energyNow length] > 0 && [powerNow length] > 0) {
            int pNow = [powerNow intValue];
            if (pNow > 0) {
                float hours;
                if (strcmp(_status, "Charging") == 0) {
                    NSString *energyFull = [self readFile:@"/sys/class/power_supply/BAT0/energy_full"];
                    hours = ([energyFull length] > 0)
                        ? (float)([energyFull intValue] - [energyNow intValue]) / (float)pNow
                        : -1;
                } else {
                    hours = (float)[energyNow intValue] / (float)pNow;
                }
                if (hours >= 0) _timeRemainingMinutes = (int)(hours * 60.0f + 0.5f);
            }
        } else {
            NSString *chargeNow = [self readFile:@"/sys/class/power_supply/BAT0/charge_now"];
            NSString *currentNow = [self readFile:@"/sys/class/power_supply/BAT0/current_now"];
            if ([chargeNow length] > 0 && [currentNow length] > 0) {
                int iNow = [currentNow intValue];
                if (iNow > 0) {
                    float hours;
                    if (strcmp(_status, "Charging") == 0) {
                        NSString *chargeFull = [self readFile:@"/sys/class/power_supply/BAT0/charge_full"];
                        hours = ([chargeFull length] > 0)
                            ? (float)([chargeFull intValue] - [chargeNow intValue]) / (float)iNow
                            : -1;
                    } else {
                        hours = (float)[chargeNow intValue] / (float)iNow;
                    }
                    if (hours >= 0) _timeRemainingMinutes = (int)(hours * 60.0f + 0.5f);
                }
            }
        }

#elif defined(__FreeBSD__)
        NSString *acline = [self sysctlValue:@"hw.acpi.acline"];
        NSString *life  = [self sysctlValue:@"hw.acpi.battery.life"];
        NSString *state = [self sysctlValue:@"hw.acpi.battery.state"];

        {
            const char *src = [acline isEqualToString:@"1"] ? "AC" : "Battery";
            strncpy(_source, src, sizeof(_source) - 1);
            _source[sizeof(_source) - 1] = '\0';
        }
        if ([life length] > 0) _percent = [life intValue];
        if ([state length] > 0) {
            int s = [state intValue];
            const char *st;
            if (s == 1) st = "Discharging";
            else if (s == 2) st = "Charging";
            else if (s == 7) st = "Charged";
            else if (s == 0) st = "Idle";
            else st = [state UTF8String];
            if (st) {
                strncpy(_status, st, sizeof(_status) - 1);
                _status[sizeof(_status) - 1] = '\0';
            }
        }

        // Time remaining (FreeBSD provides minutes directly)
        NSString *battTime = [self sysctlValue:@"hw.acpi.battery.time"];
        if ([battTime length] > 0) {
            _timeRemainingMinutes = [battTime intValue];
        }

#elif defined(__OpenBSD__)
        NSString *acline = [self runCommand:@"/usr/sbin/apm" args:@[@"-a"]];
        NSString *life   = [self runCommand:@"/usr/sbin/apm" args:@[@"-l"]];
        NSString *bstate = [self runCommand:@"/usr/sbin/apm" args:@[@"-b"]];

        {
            const char *src = [acline isEqualToString:@"1"] ? "AC" : "Battery";
            strncpy(_source, src, sizeof(_source) - 1);
            _source[sizeof(_source) - 1] = '\0';
        }
        if ([life length] > 0) _percent = [life intValue];
        if ([bstate length] > 0) {
            int s = [bstate intValue];
            const char *st;
            if (s == 0) st = "High";
            else if (s == 1) st = "Low";
            else if (s == 2) st = "Critical";
            else if (s == 3) st = "Charging";
            else st = [bstate UTF8String];
            if (st) {
                strncpy(_status, st, sizeof(_status) - 1);
                _status[sizeof(_status) - 1] = '\0';
            }
        }

        // Time remaining (OpenBSD apm provides minutes)
        NSString *apmMinutes = [self runCommand:@"/usr/sbin/apm" args:@[@"-m"]];
        if ([apmMinutes length] > 0) {
            _timeRemainingMinutes = [apmMinutes intValue];
        }

#elif defined(__NetBSD__)
        NSString *acline = [self runCommand:@"/sbin/sysctl"
                                      args:@[@"-n", @"hw.acpi.acline"]];
        NSString *life  = [self runCommand:@"/sbin/sysctl"
                                      args:@[@"-n", @"hw.acpi.battery.life"]];
        NSString *state = [self runCommand:@"/sbin/sysctl"
                                      args:@[@"-n", @"hw.acpi.battery.state"]];
        {
            const char *src = [acline isEqualToString:@"1"] ? "AC" : "Battery";
            strncpy(_source, src, sizeof(_source) - 1);
            _source[sizeof(_source) - 1] = '\0';
        }
        if ([life length] > 0) _percent = [life intValue];
        if ([state length] > 0) {
            int s = [state intValue];
            const char *st;
            if (s == 1) st = "Discharging";
            else if (s == 2) st = "Charging";
            else if (s == 7) st = "Charged";
            else st = [state UTF8String];
            if (st) {
                strncpy(_status, st, sizeof(_status) - 1);
                _status[sizeof(_status) - 1] = '\0';
            }
        }

        // Time remaining (NetBSD provides minutes via sysctl)
        NSString *battTime = [self runCommand:@"/sbin/sysctl"
                                         args:@[@"-n", @"hw.acpi.battery.time"]];
        if ([battTime length] > 0) {
            _timeRemainingMinutes = [battTime intValue];
        }
#endif
    } @catch (NSException *e) {
        NSLog(@"BatteryExtra: exception in updateBattery: %@", e);
    }
}

#pragma mark - Refresh

/* The name of the icon the menu bar draws, nil while nothing is known.
   Keeping this separate from -image is what lets a refresh decide cheaply
   whether the menu bar needs redrawing at all. */
- (NSString *)iconName
{
    if (_percent < 0) return nil;
    if (_source[0] == '\0' || _status[0] == '\0') return nil;
    if (strcmp(_source, "AC") == 0) {
        return (strcmp(_status, "Charging") == 0)
            ? @"battery-charging" : @"battery-charged";
    }
    if (_percent >= 90) return @"battery";
    if (_percent >= 40) return @"battery-medium";
    return @"battery-low";
}

/* Read the battery and tell the manager when the drawn icon changed.  The
   comparison is on the icon name rather than on the readings, so a percent
   that moved or a time estimate that ticked over costs nothing - only
   unplugging, plugging in, charging/not charging or crossing 90/40 percent
   makes the menu bar redraw. */
- (void)refreshBattery
{
    if (!_running) return;
    NSString *oldIcon = [self iconName];
    [self updateBattery];
    NSString *newIcon = [self iconName];
    if (oldIcon == newIcon) return;
    if (oldIcon && newIcon && [oldIcon isEqualToString:newIcon]) return;
    [_context invalidatePresentation];
}

- (void)tick
{
    @try {
        if (!_running) return;
        if (++_ticksSinceRefresh < kBatteryRefreshTicks) return;
        _ticksSinceRefresh = 0;
        [self refreshBattery];
    } @catch (NSException *e) {
        NSLog(@"BatteryExtra: exception in tick: %@", e);
    }
}

- (void)menuExtraWillOpenMenu
{
    @try {
        _ticksSinceRefresh = 0;
        [self refreshBattery];
    } @catch (NSException *e) {
        NSLog(@"BatteryExtra: exception in menuExtraWillOpenMenu: %@", e);
    }
}

- (void)openBatteryPrefs:(id)sender
{
    (void)sender;
    NSString *prefPaneID = @"Energy";
    NSString *appPath = [[NSWorkspace sharedWorkspace] fullPathForApplication:@"SystemPreferences"];
    if (!appPath) {
        appPath = @"/Developer/Library/Sources/gershwin-systempreferences/SystemPreferences/SystemPreferences.app";
    }
    NSString *execPath = nil;
    if (appPath) {
        execPath = [appPath stringByAppendingPathComponent:@"SystemPreferences"];
        if (![[NSFileManager defaultManager] isExecutableFileAtPath:execPath]) {
            execPath = [[NSBundle bundleWithPath:appPath] executablePath];
        }
    }
    if (execPath) {
        NSTask *task = [[NSTask alloc] init];
        [task setLaunchPath:execPath];
        [task setArguments:@[prefPaneID]];
        @try {
            [task launch];
            return;
        } @catch (NSException *e) {
        }
    }
    /* launchApplication: connects to the app via DO (blocking).  Keep it off
       the main thread so the menu never freezes during the launch. */
    [NSThread detachNewThreadWithBlock: ^{
        [[NSWorkspace sharedWorkspace] launchApplication:@"SystemPreferences"];
    }];
}

- (NSString *)remainingTimeString
{
    if (_timeRemainingMinutes < 0) return nil;
    int hours = _timeRemainingMinutes / 60;
    int mins = _timeRemainingMinutes % 60;
    if (hours > 0 && mins > 0) {
        return [NSString stringWithFormat:NSLocalizedString(@"%dh %dm", @"Battery extra: hours and minutes"), hours, mins];
    } else if (hours > 0) {
        return [NSString stringWithFormat:NSLocalizedString(@"%dh", @"Battery extra: whole hours"), hours];
    } else {
        return [NSString stringWithFormat:NSLocalizedString(@"%d min", @"Battery extra: minutes"), mins];
    }
}

#pragma mark - System compatibility

- (BOOL)isCompatibleWithSystem
{
    /* powerd lists no battery at all on a machine without one. */
    if ([EnergyPMSet isAvailable]) {
        return [[[EnergyPMSet readBatteryInfo] objectForKey:@"percent"] intValue] >= 0;
    }
#if defined(__linux__)
    // Check if any power supply battery device exists
    static NSString *const batteryPaths[] = {
        @"/sys/class/power_supply/BAT0",
        @"/sys/class/power_supply/BAT1",
        @"/sys/class/power_supply/BAT2",
        nil
    };
    for (int i = 0; batteryPaths[i]; i++) {
        if ([[NSFileManager defaultManager] fileExistsAtPath:batteryPaths[i]])
            return YES;
    }
    return NO;
#elif defined(__FreeBSD__) || defined(__NetBSD__)
    int battLife = -1;
    size_t len = sizeof(battLife);
    if (sysctlbyname("hw.acpi.battery.life", &battLife, &len, NULL, 0) == 0) {
        return (battLife >= 0 && battLife <= 100);
    }
    return NO;
#elif defined(__OpenBSD__)
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:@"/usr/sbin/apm"];
    [task setArguments:@[@"-l"]];
    NSPipe *pipe = [NSPipe pipe];
    [task setStandardOutput:pipe];
    [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    @try {
        [task launch];
        [task waitUntilExit];
    } @catch (NSException *e) {
        return NO;
    }
    NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
    NSString *s = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    s = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    int life = [s intValue];
    // apm -l returns 255 when no battery is present
    return (life >= 0 && life <= 100);
#else
    return NO;
#endif
}

#pragma mark - GSMenuExtra

- (NSMenu *)menu
{
    NSMenu *m = [[NSMenu alloc] initWithTitle:@"Battery"];
    NSString *pct = _percent >= 0 ? [NSString stringWithFormat:@"%d%%", _percent] : @"--";
    NSString *statusStr = [NSString stringWithUTF8String:_status];
    if (!statusStr) {
        statusStr = @"";
    }
    statusStr = BatteryLocalizedWord(statusStr);
    NSString *line = [NSString stringWithFormat:@"%@ (%@)", pct, statusStr];
    NSMenuItem *info = [[NSMenuItem alloc] initWithTitle:line action:NULL keyEquivalent:@""];
    [info setEnabled:NO];
    [m addItem:info];
    NSString *sourceStr = [NSString stringWithUTF8String:_source];
    if (!sourceStr) {
        sourceStr = @"";
    }
    sourceStr = BatteryLocalizedWord(sourceStr);
    [m addItemWithTitle:[NSString stringWithFormat:NSLocalizedString(@"Source: %@", @"Battery extra: power source line"), sourceStr]
                 action:NULL
          keyEquivalent:@""];
    [[m itemAtIndex:1] setEnabled:NO];

    if (_timeRemainingMinutes >= 0) {
        NSString *timeStr = [self remainingTimeString];
        if (timeStr) {
            BOOL isCharging = (strcmp(_status, "Charging") == 0);
            NSString *timeLabel = isCharging
                ? [NSString stringWithFormat:NSLocalizedString(@"%@ until full", @"Battery extra: time to a full charge"), timeStr]
                : [NSString stringWithFormat:NSLocalizedString(@"%@ remaining", @"Battery extra: time left on battery"), timeStr];
            NSMenuItem *timeItem = [[NSMenuItem alloc] initWithTitle:timeLabel
                                                              action:NULL
                                                       keyEquivalent:@""];
            [timeItem setEnabled:NO];
            [m addItem:timeItem];
        }
    }

    NSMenuItem *governorItem = [self governorMenuItem];
    if (governorItem) {
        [m addItem:[NSMenuItem separatorItem]];
        [m addItem:governorItem];
    }

    [m addItem:[NSMenuItem separatorItem]];
    [m addItem:[self stayAwakeAtLidCloseMenuItem]];

    [m addItem:[NSMenuItem separatorItem]];

    NSMenuItem *prefs = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Preferences", @"Menu extra: opens the matching preference pane")
                                                    action:@selector(openBatteryPrefs:)
                                             keyEquivalent:@""];
    [prefs setTarget:self];
    [m addItem:prefs];

    return m;
}

#pragma mark - Stay awake at lid close

/* Factored out so a test can inject an armer built from fakes instead of
 * the real D-Bus/logind backend, by overriding this one method. */
- (EnergyLidCloseOnceArmer *)createLidArmerWithUnsupportedReason:(NSString **)reason
{
    return [EnergyLidBackend createArmerWithUnsupportedReason:reason];
}

- (NSMenuItem *)stayAwakeAtLidCloseMenuItem
{
    if (_lidArmer == nil && _lidUnsupportedReason == nil) {
        /* ARC cannot write back through &_ivar directly; go through a
         * local first. */
        NSString *reason = nil;
        _lidArmer = [self createLidArmerWithUnsupportedReason:&reason];
        _lidUnsupportedReason = reason;
    }

    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:
        NSLocalizedString(@"Stay awake at lid close", @"Battery extra: one-shot lid inhibit menu item")
                                                   action:@selector(toggleStayAwakeAtLidClose:)
                                            keyEquivalent:@""];
    [item setTarget:self];
    [item setEnabled:(_lidArmer != nil)];
    [item setState:([_lidArmer isArmed] ? NSOnState : NSOffState)];
    if (_lidArmer == nil && !_loggedLidUnsupportedReason) {
        /* Once, not every menu open: this is a fixed platform fact, not
         * something that will change while Menu keeps running. */
        _loggedLidUnsupportedReason = YES;
        NSLog(@"BatteryExtra: stay-awake-at-lid-close disabled: %@", _lidUnsupportedReason);
    }
    return item;
}

- (void)toggleStayAwakeAtLidClose:(id)sender
{
    (void)sender;
    if (_lidArmer == nil) {
        /* The item is disabled whenever this is true, so a real click never
         * reaches here; this only guards a scripted/forced -performClick:. */
        NSLog(@"BatteryExtra: stay-awake-at-lid-close is not available: %@", _lidUnsupportedReason);
        return;
    }
    if ([_lidArmer isArmed]) {
        [_lidArmer disarm];
        return;
    }
    NSError *error = nil;
    if (![_lidArmer armWithError:&error]) {
        /* Fail hard: tell the user rather than leave the check mark off
         * with no explanation for why arming did nothing. */
        NSLog(@"BatteryExtra: could not arm stay-awake-at-lid-close: %@",
              [error localizedDescription]);
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:NSLocalizedString(@"Could Not Stay Awake",
            @"Battery extra: lid inhibit failure alert title")];
        [alert setInformativeText:[error localizedDescription]];
        [alert runModal];
    }
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
    if ([item action] == @selector(toggleStayAwakeAtLidClose:)) {
        [item setState:([_lidArmer isArmed] ? NSOnState : NSOffState)];
        return _lidArmer != nil;
    }
    return YES;
}

#pragma mark - Power governor

/* Built fresh on every menu open (like the rest of -menu), so the check
   mark always reflects the governor actually in effect - including a
   change made from the Energy prefPane while this menu was closed. */
- (NSMenuItem *)governorMenuItem
{
    NSArray<NSString *> *governors = [CPUGovernorBackend availableGovernors];
    if ([governors count] == 0) return nil;

    NSString *current = [CPUGovernorBackend currentGovernor];
    NSUInteger currentIndex = [CPUGovernorBackend indexOfGovernor:current inList:governors];

    NSMenu *submenu = [[NSMenu alloc] initWithTitle:
        NSLocalizedString(@"Power Mode", @"Battery extra: CPU governor submenu title")];
    NSUInteger i = 0;
    for (NSString *governor in governors) {
        /* CPUGovernorBackend is shared with the Energy pane and names the
           governors in English; their translations are listed under
           Battery in Menu's Localizable.strings. */
        NSString *title = NSLocalizedString([CPUGovernorBackend titleForGovernor:governor],
                                            @"Battery extra: power mode");
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title

                                                       action:@selector(selectGovernor:)
                                                keyEquivalent:@""];
        [item setTarget:self];
        [item setRepresentedObject:governor];
        if (i == currentIndex) {
            [item setState:NSOnState];
        }
        [submenu addItem:item];
        i++;
    }

    NSMenuItem *governorItem = [[NSMenuItem alloc] initWithTitle:
        NSLocalizedString(@"Power Mode", @"Battery extra: CPU governor menu item")
                                                            action:NULL
                                                     keyEquivalent:@""];
    [governorItem setSubmenu:submenu];
    return governorItem;
}

- (void)selectGovernor:(id)sender
{
    NSString *governor = [sender representedObject];
    if ([governor length] == 0) return;
    /* CPUGovernorBackend shells out (sudo tee on Linux, sysctl on the BSDs)
       to apply the change; keep that off the main thread so choosing a
       governor never freezes the menu bar while it runs. The check mark
       picks up the new governor the next time the menu is opened, same as
       the rest of this menu's state. */
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [CPUGovernorBackend setGovernor:governor];
    });
}

- (NSImage *)image
{
    NSString *name = [self iconName];
    return name ? [NSImage imageNamed:name] : nil;
}

- (NSString *)title
{
    if (!kShowTextInMenuBar) return @"";
    if (_percent < 0) return @"--%";
    return [NSString stringWithFormat:@"%d%%", _percent];
}

- (void)menuExtraDidLoad
{
    @try {
        _running = YES;
        [self refreshBattery];
    } @catch (NSException *e) {
        NSLog(@"BatteryExtra: exception in menuExtraDidLoad: %@", e);
        _running = NO;
        _status[0] = '\0';
        _source[0] = '\0';
    }
}

- (void)menuExtraWillUnload
{
    _running = NO;
    /* A bundle unload (Menu quitting, or a dev reload) must not leave a
     * lid-handling lock held forever with nothing left to release it. */
    [_lidArmer disarm];
}

@end
