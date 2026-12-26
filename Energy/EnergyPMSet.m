/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import "EnergyPMSet.h"

static NSString *const kPMSetPath = @"/usr/bin/pmset";
static NSString *const kIORegPath = @"/usr/sbin/ioreg";
static NSString *const kSudoPath = @"/usr/bin/sudo";
/* powerd's own default. */
static const int kDefaultDiskSleepMinutes = 10;

@implementation EnergyPMSet

+ (BOOL)isAvailable
{
    return [[NSFileManager defaultManager] isExecutableFileAtPath:kPMSetPath];
}

/* Output of a tool, or nil when it could not run or failed: an empty
   reading must not be mistaken for "no battery" or "no sleep". */
+ (NSString *)outputOf:(NSString *)tool arguments:(NSArray *)arguments
{
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:tool]) {
        NSLog(@"EnergyPMSet: %@ is not installed", tool);
        return nil;
    }
    NSTask *task = [[NSTask alloc] init];
    NSPipe *pipe = [NSPipe pipe];
    [task setLaunchPath:tool];
    [task setArguments:arguments];
    [task setStandardOutput:pipe];
    [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    /* pmset prints English keywords the parsers look for. */
    NSMutableDictionary *env = [[[NSProcessInfo processInfo] environment] mutableCopy];
    [env setObject:@"C" forKey:@"LC_ALL"];
    [task setEnvironment:env];
    @try {
        [task launch];
    } @catch (NSException *e) {
        NSLog(@"EnergyPMSet: could not run %@: %@", tool, [e reason]);
        return nil;
    }
    NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    if ([task terminationStatus] != 0) {
        NSLog(@"EnergyPMSet: %@ %@ exited with %d", tool,
              [arguments componentsJoinedByString:@" "], [task terminationStatus]);
        return nil;
    }
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

/* pmset changes need root.  The session's SUDO_ASKPASS helper asks for the
   password in a window, since neither a pane nor the menu has a terminal. */
+ (BOOL)runPrivilegedPMSet:(NSArray *)arguments
{
    NSString *askpass = [[[NSProcessInfo processInfo] environment] objectForKey:@"SUDO_ASKPASS"];
    if ([askpass length] == 0
        || ![[NSFileManager defaultManager] isExecutableFileAtPath:askpass]) {
        NSLog(@"EnergyPMSet: SUDO_ASKPASS is not set to a helper; cannot run pmset %@",
              [arguments componentsJoinedByString:@" "]);
        return NO;
    }
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:kSudoPath];
    [task setArguments:[@[@"-A", kPMSetPath] arrayByAddingObjectsFromArray:arguments]];
    [task setStandardOutput:[NSFileHandle fileHandleWithNullDevice]];
    @try {
        [task launch];
    } @catch (NSException *e) {
        NSLog(@"EnergyPMSet: could not run sudo: %@", [e reason]);
        return NO;
    }
    [task waitUntilExit];
    if ([task terminationStatus] != 0) {
        NSLog(@"EnergyPMSet: sudo pmset %@ exited with %d",
              [arguments componentsJoinedByString:@" "], [task terminationStatus]);
        return NO;
    }
    return YES;
}

#pragma mark - Battery

/* "3:12 remaining" as minutes, -1 for "(no estimate)" or anything else. */
+ (int)minutesFromField:(NSString *)field
{
    NSScanner *scanner = [NSScanner scannerWithString:field];
    int hours, minutes;
    if ([scanner scanInt:&hours] && [scanner scanString:@":" intoString:NULL]
        && [scanner scanInt:&minutes] && [scanner scanString:@"remaining" intoString:NULL]) {
        return hours * 60 + minutes;
    }
    return -1;
}

+ (NSString *)titleForStatus:(NSString *)status
{
    if ([status isEqualToString:@"AC attached; not charging"]) {
        return @"Not Charging";
    }
    return [status capitalizedString];
}

/* One " -Name (id=N)\t84%; discharging; 3:12 remaining present: true"
   line.  pmset appends a health note " (Poor/High)" and " present: true"
   after the last field, and "AC attached; not charging" brings a
   semicolon of its own, so the fields are told apart by what they look
   like rather than by position. */
+ (void)parseBatteryLine:(NSString *)line into:(NSMutableDictionary *)info
{
    NSRange tab = [line rangeOfString:@"\t"];
    if (tab.location == NSNotFound) {
        return;
    }
    NSString *rest = [line substringFromIndex:NSMaxRange(tab)];
    for (NSString *suffix in @[@" present: true", @" rawExternalConnected:"]) {
        NSRange r = [rest rangeOfString:suffix];
        if (r.location != NSNotFound) {
            rest = [rest substringToIndex:r.location];
        }
    }
    if ([rest hasSuffix:@")"]) {
        /* The health note; "(no estimate)" is a field of its own, after
           "; ", so it never matches " (". */
        NSRange r = [rest rangeOfString:@" (" options:NSBackwardsSearch];
        if (r.location != NSNotFound
            && ![[rest substringFromIndex:r.location] hasPrefix:@" (no estimate)"]) {
            rest = [rest substringToIndex:r.location];
        }
    }

    NSMutableArray *fields = [[rest componentsSeparatedByString:@"; "] mutableCopy];
    if ([fields count] > 0 && [[fields objectAtIndex:0] hasSuffix:@"%"]) {
        [info setObject:[NSNumber numberWithInt:[[fields objectAtIndex:0] intValue]]
                 forKey:@"percent"];
        [fields removeObjectAtIndex:0];
    }
    NSString *last = [fields lastObject];
    if (last != nil
        && ([last isEqualToString:@"(no estimate)"] || [self minutesFromField:last] >= 0)) {
        [info setObject:[NSNumber numberWithInt:[self minutesFromField:last]]
                 forKey:@"minutesRemaining"];
        [fields removeLastObject];
    }
    if ([fields count] > 0) {
        [info setObject:[self titleForStatus:[fields componentsJoinedByString:@"; "]]
                 forKey:@"status"];
    }
}

+ (NSDictionary *)batteryInfoFromOutput:(NSString *)output
{
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithObjectsAndKeys:
        @"Unknown", @"source",
        [NSNumber numberWithInt:-1], @"percent",
        @"", @"status",
        [NSNumber numberWithInt:-1], @"minutesRemaining", nil];
    NSString *batteryLine = nil;

    for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
        if ([line hasPrefix:@"Now drawing from '"]) {
            if ([line rangeOfString:@"'AC Power'"].location != NSNotFound) {
                [info setObject:@"AC" forKey:@"source"];
            } else if ([line rangeOfString:@"'Battery Power'"].location != NSNotFound) {
                [info setObject:@"Battery" forKey:@"source"];
            } else if ([line rangeOfString:@"'UPS Power'"].location != NSNotFound) {
                [info setObject:@"UPS" forKey:@"source"];
            }
        } else if ([line hasPrefix:@" -"]) {
            /* powerd folds every internal battery into InternalBattery-0;
               a UPS is listed beside it and only counts without one. */
            if (batteryLine == nil || [line hasPrefix:@" -InternalBattery"]) {
                batteryLine = line;
            }
        }
    }
    if (batteryLine != nil) {
        [self parseBatteryLine:batteryLine into:info];
    }
    return info;
}

+ (NSDictionary *)readBatteryInfo
{
    return [self batteryInfoFromOutput:[self outputOf:kPMSetPath arguments:@[@"-g", @"batt"]]];
}

#pragma mark - Settings

+ (NSDictionary<NSString *, NSString *> *)settingsFromOutput:(NSString *)output
{
    NSMutableDictionary *settings = [NSMutableDictionary dictionary];
    NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];

    for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
        if (![line hasPrefix:@" "]) {
            continue;
        }
        NSMutableArray *words = [NSMutableArray array];
        for (NSString *w in [line componentsSeparatedByCharactersInSet:
                                 [NSCharacterSet whitespaceCharacterSet]]) {
            if ([w length] > 0) {
                [words addObject:w];
            }
        }
        if ([words count] < 2) {
            continue;
        }
        /* A name may have spaces ("Sleep On Power Button 1") and an
           override note may follow the value ("10 (sleep prevented by
           ...)"): the value is the first number after the name. */
        NSUInteger valueIndex = 1;
        NSUInteger i;
        for (i = 1; i < [words count]; i++) {
            NSString *w = [words objectAtIndex:i];
            if ([[w stringByTrimmingCharactersInSet:digits] length] == 0) {
                valueIndex = i;
                break;
            }
        }
        NSString *name = [[words subarrayWithRange:NSMakeRange(0, valueIndex)]
                             componentsJoinedByString:@" "];
        [settings setObject:[words objectAtIndex:valueIndex] forKey:name];
    }
    return settings;
}

+ (NSDictionary<NSString *, NSString *> *)readSettings
{
    return [self settingsFromOutput:[self outputOf:kPMSetPath arguments:@[@"-g"]]];
}

+ (int)readMinutesForSetting:(NSString *)name
{
    NSString *value = [[self readSettings] objectForKey:name];
    if (value == nil) {
        return -1;
    }
    return [value intValue];
}

+ (BOOL)setMinutes:(int)minutes forSetting:(NSString *)name
{
    if (minutes < 0) {
        minutes = 0;
    }
    if ([self readMinutesForSetting:name] == minutes) {
        return YES;
    }
    if (![self runPrivilegedPMSet:@[@"-a", name, [NSString stringWithFormat:@"%d", minutes]]]) {
        return NO;
    }
    return [self readMinutesForSetting:name] == minutes;
}

#pragma mark - Capabilities

+ (NSSet<NSString *> *)capabilitiesFromOutput:(NSString *)output
{
    NSMutableSet *names = [NSMutableSet set];
    for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
        /* The heading ("Capabilities for AC Power:") is not indented. */
        if (![line hasPrefix:@" "]) {
            continue;
        }
        NSString *name = [line stringByTrimmingCharactersInSet:
                             [NSCharacterSet whitespaceCharacterSet]];
        if ([name length] > 0) {
            [names addObject:name];
        }
    }
    return names;
}

+ (BOOL)supportsSetting:(NSString *)name
{
    NSString *output = [self outputOf:kPMSetPath arguments:@[@"-g", @"cap"]];
    return [[self capabilitiesFromOutput:output] containsObject:name];
}

+ (BOOL)readFlagForSetting:(NSString *)name
{
    return [self readMinutesForSetting:name] > 0;
}

+ (BOOL)setFlag:(BOOL)on forSetting:(NSString *)name
{
    if (![self supportsSetting:name]) {
        NSLog(@"EnergyPMSet: this machine does not support %@", name);
        return NO;
    }
    return [self setMinutes:(on ? 1 : 0) forSetting:name];
}

+ (BOOL)diskSleepEnabled
{
    return [self readMinutesForSetting:@"disksleep"] > 0;
}

+ (BOOL)setDiskSleepEnabled:(BOOL)enable
{
    if ([self diskSleepEnabled] == enable) {
        return YES;
    }
    return [self setMinutes:(enable ? kDefaultDiskSleepMinutes : 0) forSetting:@"disksleep"];
}

#pragma mark - Sleep

+ (BOOL)sleepSupportedFromIORegOutput:(NSString *)output
{
    for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
        NSRange r = [line rangeOfString:@"\"IOSleepSupported\" = "];
        if (r.location != NSNotFound) {
            return [[line substringFromIndex:NSMaxRange(r)] hasPrefix:@"Yes"];
        }
    }
    return NO;
}

+ (BOOL)systemSleepSupported
{
    return [self sleepSupportedFromIORegOutput:
        [self outputOf:kIORegPath arguments:@[@"-l", @"-n", @"IOPMrootDomain"]]];
}

+ (BOOL)systemSleepPrevented
{
    return [self readMinutesForSetting:@"sleep"] == 0;
}

+ (BOOL)setSystemSleepPrevented:(BOOL)prevent
{
    int minutes = 0;
    if (!prevent) {
        minutes = [self readMinutesForSetting:@"displaysleep"];
        if (minutes < 0) {
            NSLog(@"EnergyPMSet: no displaysleep to make sleep follow");
            return NO;
        }
    }
    return [self setMinutes:minutes forSetting:@"sleep"];
}

+ (BOOL)sleepNow
{
    return [self runPrivilegedPMSet:@[@"sleepnow"]];
}

@end
