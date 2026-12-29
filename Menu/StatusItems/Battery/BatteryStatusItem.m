/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The battery on the bar: an icon for the charge and the power source, and
 * a menu with the charge, the source, the time left, the power mode and
 * staying awake once when the lid closes. */

#import "StatusItemRefresh.h"
#import "CPUGovernorBackend.h"
#import "EnergyLidBackend.h"
#import "EnergyLidCloseOnce.h"
#import "EnergyPMSet.h"
#import <dispatch/dispatch.h>
#if defined(__FreeBSD__) || defined(__NetBSD__)
#include <sys/types.h>
#include <sys/sysctl.h>
#endif

/* Reading the battery is a few file reads on Linux but runs helper
   programs on some BSDs; opening the menu always reads afresh. */
#if defined(__linux__)
static const NSTimeInterval BatteryRefreshSeconds = 10.0;
#else
static const NSTimeInterval BatteryRefreshSeconds = 30.0;
#endif

static NSString *const BatterySysfs = @"/sys/class/power_supply/";

@interface BatteryStatusItem : NSObject
@property (nonatomic, readonly) NSStatusItem *item;
- (void)refresh;
/* Where the readings come from, one method each, so a test can answer. */
- (BOOL)hasBattery;
- (NSString *)readFile:(NSString *)path;
- (NSString *)sysctlValue:(NSString *)name;
- (NSString *)runCommand:(NSString *)command args:(NSArray *)args;
/* The armer behind "Stay awake at lid close"; a test hands back one of
   fakes instead of the logind one. */
- (EnergyLidCloseOnceArmer *)createLidArmerWithUnsupportedReason:(NSString **)reason;
- (void)toggleStayAwakeAtLidClose:(id)sender;
/* The icon on the bar, nil while nothing is known. */
- (NSString *)iconName;
@end

/* The power source and the battery state are kept as the English words
   the system reports (and compared as such), and only translated where
   the menu shows them.  A word not listed is shown as reported. */
static NSString *BatteryWord(NSString *word)
{
    NSDictionary *words = @{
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
    return words[word] ?: word;
}

#if !defined(__linux__)
/* The state a BSD reports as a number, as words; codes lists the words
   by number. */
static NSString *BatteryStateWord(NSString *number, NSDictionary *codes)
{
    if ([number length] == 0) {
        return @"";
    }
    return codes[@([number intValue])] ?: number;
}
#endif

@implementation BatteryStatusItem
{
    StatusItemRefresh *_refresher;
    NSString *_source;
    NSString *_status;
    int _percent;
    int _minutesLeft;
    EnergyLidCloseOnceArmer *_lidArmer;
    NSString *_lidUnsupportedReason;
}

- (instancetype)init
{
    if (![self hasBattery]) {
        return nil;
    }
    self = [super init];
    _item = StatusItemMake(self, NSLocalizedString(@"Battery", nil));
    if (_item == nil) {
        return nil;
    }
    __weak BatteryStatusItem *weakSelf = self;
    _refresher = [[StatusItemRefresh alloc] initWithItem:_item interval:BatteryRefreshSeconds
                                                  action:^{ [weakSelf refresh]; }];
    return self;
}

- (void)dealloc
{
    /* An item going away must not leave the lid lock held with nothing
       left to release it. */
    [_lidArmer disarm];
}

#pragma mark - Reading the battery

- (NSString *)readFile:(NSString *)path
{
    NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding
                                                  error:NULL];
    return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

/* One integer sysctl as text, read in the process: running sysctl(8) for
   each value cost four processes a reading. */
- (NSString *)sysctlValue:(NSString *)name
{
#if defined(__FreeBSD__)
    int value = 0;
    size_t length = sizeof(value);
    if (sysctlbyname([name UTF8String], &value, &length, NULL, 0) != 0
        || length != sizeof(value)) {
        return nil;
    }
    return [NSString stringWithFormat:@"%d", value];
#else
    return [self runCommand:@"/sbin/sysctl" args:@[ @"-n", name ]];
#endif
}

- (NSString *)runCommand:(NSString *)command args:(NSArray *)args
{
    NSTask *task = [[NSTask alloc] init];
    NSPipe *pipe = [NSPipe pipe];
    [task setLaunchPath:command];
    [task setArguments:args];
    [task setStandardOutput:pipe];
    [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    @try {
        [task launch];
    } @catch (NSException *exception) {
        return nil;
    }
    /* Read before waiting: a child filling the pipe would never end. */
    NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

- (BOOL)hasBattery
{
    /* powerd lists no battery at all on a machine without one. */
    if ([EnergyPMSet isAvailable]) {
        return [[[EnergyPMSet readBatteryInfo] objectForKey:@"percent"] intValue] >= 0;
    }
#if defined(__linux__)
    for (NSString *name in @[ @"BAT0", @"BAT1", @"BAT2" ]) {
        if ([[NSFileManager defaultManager]
                fileExistsAtPath:[BatterySysfs stringByAppendingString:name]]) {
            return YES;
        }
    }
    return NO;
#elif defined(__FreeBSD__) || defined(__NetBSD__) || defined(__OpenBSD__)
    /* apm -l says 255 without a battery. */
#if defined(__OpenBSD__)
    NSString *life = [self runCommand:@"/usr/sbin/apm" args:@[ @"-l" ]];
#else
    NSString *life = [self sysctlValue:@"hw.acpi.battery.life"];
#endif
    return [life length] > 0 && [life intValue] >= 0 && [life intValue] <= 100;
#else
    return NO;
#endif
}

/* Hours left from the battery's energy (or charge) now, when full and the
   rate it moves at: to full while charging, to empty otherwise. */
- (int)linuxMinutesLeftOf:(NSString *)now full:(NSString *)full rate:(NSString *)rate
{
    NSString *battery = [BatterySysfs stringByAppendingString:@"BAT0/"];
    NSString *level = [self readFile:[battery stringByAppendingString:now]];
    NSString *speed = [self readFile:[battery stringByAppendingString:rate]];
    if ([level length] == 0 || [speed length] == 0 || [speed intValue] <= 0) {
        return -1;
    }
    double remaining = [level doubleValue];
    if ([_status isEqualToString:@"Charging"]) {
        NSString *capacity = [self readFile:[battery stringByAppendingString:full]];
        if ([capacity length] == 0) {
            return -1;
        }
        remaining = [capacity doubleValue] - remaining;
    }
    return remaining < 0 ? -1 : (int)(remaining / [speed doubleValue] * 60.0 + 0.5);
}

- (void)readBattery
{
    _source = @"Unknown";
    _status = @"";
    _percent = -1;
    _minutesLeft = -1;
    /* Where powerd runs it is what knows the battery; NextBSD has no
       hw.acpi.battery sysctls for the FreeBSD way below. */
    if ([EnergyPMSet isAvailable]) {
        NSDictionary *info = [EnergyPMSet readBatteryInfo];
        _source = info[@"source"] ?: @"Unknown";
        _status = info[@"status"] ?: @"";
        _percent = [info[@"percent"] intValue];
        _minutesLeft = [info[@"minutesRemaining"] intValue];
        return;
    }
#if defined(__linux__)
    NSString *battery = [BatterySysfs stringByAppendingString:@"BAT0/"];
    NSString *capacity = [self readFile:[battery stringByAppendingString:@"capacity"]];
    NSString *status = [self readFile:[battery stringByAppendingString:@"status"]];
    _source = [[self readFile:[BatterySysfs stringByAppendingString:@"AC/online"]]
                  isEqualToString:@"1"] ? @"AC" : @"Battery";
    _percent = [capacity length] > 0 ? [capacity intValue] : -1;
    _status = [status capitalizedString] ?: @"";
    _minutesLeft = [self linuxMinutesLeftOf:@"energy_now" full:@"energy_full" rate:@"power_now"];
    if (_minutesLeft < 0) {
        _minutesLeft = [self linuxMinutesLeftOf:@"charge_now" full:@"charge_full"
                                           rate:@"current_now"];
    }
#elif defined(__OpenBSD__)
    NSString *apm = @"/usr/sbin/apm";
    NSString *life = [self runCommand:apm args:@[ @"-l" ]];
    NSString *minutes = [self runCommand:apm args:@[ @"-m" ]];
    _source = [[self runCommand:apm args:@[ @"-a" ]] isEqualToString:@"1"] ? @"AC" : @"Battery";
    _percent = [life length] > 0 ? [life intValue] : -1;
    _status = BatteryStateWord([self runCommand:apm args:@[ @"-b" ]],
                               @{@0: @"High", @1: @"Low", @2: @"Critical", @3: @"Charging"});
    _minutesLeft = [minutes length] > 0 ? [minutes intValue] : -1;
#elif defined(__FreeBSD__) || defined(__NetBSD__)
    NSString *life = [self sysctlValue:@"hw.acpi.battery.life"];
    NSString *minutes = [self sysctlValue:@"hw.acpi.battery.time"];
    _source = [[self sysctlValue:@"hw.acpi.acline"] isEqualToString:@"1"] ? @"AC" : @"Battery";
    _percent = [life length] > 0 ? [life intValue] : -1;
    _status = BatteryStateWord([self sysctlValue:@"hw.acpi.battery.state"],
                               @{@0: @"Idle", @1: @"Discharging", @2: @"Charging", @7: @"Charged"});
    _minutesLeft = [minutes length] > 0 ? [minutes intValue] : -1;
#endif
}

- (NSString *)iconName
{
    if (_percent < 0 || [_status length] == 0) {
        return nil;
    }
    if ([_source isEqualToString:@"AC"]) {
        return [_status isEqualToString:@"Charging"] ? @"battery-charging" : @"battery-charged";
    }
    return _percent >= 90 ? @"battery" : _percent >= 40 ? @"battery-medium" : @"battery-low";
}

/* Only a change of the icon (plugged in, charging, 90 and 40 percent)
   redraws the bar; the percentage moves without it. */
- (void)refresh
{
    @try {
        [self readBattery];
    } @catch (NSException *exception) {
        NSLog(@"Battery: the battery could not be read: %@", exception);
    }
    StatusItemShow(_item, nil, StatusItemImage([self class], [self iconName]), nil);
}

#pragma mark - The menu

- (NSString *)timeLeft
{
    int hours = _minutesLeft / 60, minutes = _minutesLeft % 60;
    NSString *time =
        hours > 0 && minutes > 0
            ? [NSString stringWithFormat:NSLocalizedString(@"%dh %dm", @"Battery extra: hours and minutes"),
                                         hours, minutes]
        : hours > 0 ? [NSString stringWithFormat:NSLocalizedString(@"%dh", @"Battery extra: whole hours"),
                                                 hours]
                    : [NSString stringWithFormat:NSLocalizedString(@"%d min", @"Battery extra: minutes"),
                                                 minutes];
    NSString *format = [_status isEqualToString:@"Charging"]
        ? NSLocalizedString(@"%@ until full", @"Battery extra: time to a full charge")
        : NSLocalizedString(@"%@ remaining", @"Battery extra: time left on battery");
    return [NSString stringWithFormat:format, time];
}

- (void)fillMenu:(NSMenu *)menu
{
    NSString *percent = _percent >= 0 ? [NSString stringWithFormat:@"%d%%", _percent] : @"--";
    StatusItemAddLine(menu, [NSString stringWithFormat:@"%@ (%@)", percent, BatteryWord(_status)],
                      NULL, nil);
    NSString *source = NSLocalizedString(@"Source: %@", @"Battery extra: power source line");
    StatusItemAddLine(menu, [NSString stringWithFormat:source, BatteryWord(_source)], NULL, nil);
    if (_minutesLeft >= 0) {
        StatusItemAddLine(menu, [self timeLeft], NULL, nil);
    }
    [self addPowerModeTo:menu];
    [menu addItem:[NSMenuItem separatorItem]];
    [self addStayAwakeTo:menu];
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItem:StatusItemPreferencesItem(@"Energy", NSLocalizedString(@"Energy",
                                                  @"Menu extra: the name of the extra's pane"))];
}

/* Read on every opening, so the check mark is the governor in effect,
   also after a change in the Energy pane. */
- (void)addPowerModeTo:(NSMenu *)menu
{
    NSArray *governors = [CPUGovernorBackend availableGovernors];
    if ([governors count] == 0) {
        return;
    }
    NSUInteger current = [CPUGovernorBackend indexOfGovernor:[CPUGovernorBackend currentGovernor]
                                                      inList:governors];
    NSString *title = NSLocalizedString(@"Power Mode", @"Battery extra: CPU governor menu item");
    NSMenu *modes = [[NSMenu alloc] initWithTitle:title];
    [modes setAutoenablesItems:NO];
    for (NSUInteger i = 0; i < [governors count]; i++) {
        /* The backend names the governors in English, shared with the
           Energy pane; the translations are the item's. */
        NSString *name = NSLocalizedString([CPUGovernorBackend titleForGovernor:governors[i]],
                                           @"Battery extra: power mode");
        NSMenuItem *mode = StatusItemAddLine(modes, name, @selector(selectGovernor:), self);
        [mode setRepresentedObject:governors[i]];
        [mode setState:i == current ? NSOnState : NSOffState];
    }
    [menu addItem:[NSMenuItem separatorItem]];
    [[menu addItemWithTitle:title action:NULL keyEquivalent:@""] setSubmenu:modes];
}

- (void)selectGovernor:(NSMenuItem *)sender
{
    NSString *governor = [sender representedObject];
    /* The backend runs a program (sudo tee, sysctl) that the bar must not
       wait for; the check mark follows at the next opening. */
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        /* Choosing the checked mode again must not ask for a password. */
        if (![governor isEqualToString:[CPUGovernorBackend currentGovernor]]) {
            [CPUGovernorBackend setGovernor:governor];
        }
    });
}

#pragma mark - Stay awake at lid close

- (EnergyLidCloseOnceArmer *)createLidArmerWithUnsupportedReason:(NSString **)reason
{
    return [EnergyLidBackend createArmerWithUnsupportedReason:reason];
}

- (void)addStayAwakeTo:(NSMenu *)menu
{
    if (_lidArmer == nil && _lidUnsupportedReason == nil) {
        NSString *reason = nil;
        _lidArmer = [self createLidArmerWithUnsupportedReason:&reason];
        _lidUnsupportedReason = reason ?: @"";
        if (_lidArmer == nil) {
            /* Once: a fact of the system, not something that changes. */
            NSLog(@"Battery: stay awake at lid close is not available: %@", reason);
        }
    }
    NSString *title = NSLocalizedString(@"Stay awake at lid close",
                                        @"Battery extra: one-shot lid inhibit menu item");
    NSMenuItem *stay = StatusItemAddLine(menu, title, @selector(toggleStayAwakeAtLidClose:), self);
    [stay setEnabled:_lidArmer != nil];
    [stay setState:[_lidArmer isArmed] ? NSOnState : NSOffState];
}

- (void)toggleStayAwakeAtLidClose:(id)sender
{
    (void)sender;
    if (_lidArmer == nil) {
        return;
    }
    if ([_lidArmer isArmed]) {
        [_lidArmer disarm];
        return;
    }
    NSError *error = nil;
    if (![_lidArmer armWithError:&error]) {
        /* Said, rather than a check mark that stays off without a word. */
        NSLog(@"Battery: could not stay awake at lid close: %@", [error localizedDescription]);
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:NSLocalizedString(@"Could Not Stay Awake",
                                                @"Battery extra: lid inhibit failure alert title")];
        [alert setInformativeText:[error localizedDescription] ?: @""];
        [alert runModal];
    }
}

@end
