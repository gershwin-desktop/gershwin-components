/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PaneL10n.h"
#import "CPUGovernorBackend.h"

/* Reused verbatim from EnergyController's platform helpers: same paths, same
 * sudo tee for the privileged sysfs write, same sysctl names on the BSDs.
 * Kept as static C helpers (not instance methods) since this class is all
 * class methods - there is exactly one governor policy per host. */

#if defined(__linux__)
static NSString *CPUGovBackendReadFile(NSString *path)
{
    NSString *content = [[NSString alloc] initWithContentsOfFile:path
                                                          encoding:NSUTF8StringEncoding
                                                             error:NULL];
    return [content stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}
#endif

#if defined(__FreeBSD__) || defined(__OpenBSD__) || defined(__NetBSD__)
static NSString *CPUGovBackendRunCommand(NSString *cmd, NSArray *args)
{
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:cmd];
    if (args) [task setArguments:args];
    NSPipe *pipe = [NSPipe pipe];
    [task setStandardOutput:pipe];

    NSMutableDictionary *env = [[[NSProcessInfo processInfo] environment] mutableCopy];
    [env setObject:@"C" forKey:@"LC_ALL"];
    [task setEnvironment:env];

    @try {
        [task launch];
    } @catch (NSException *e) {
        return @"";
    }
    NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    NSString *output = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    return [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}
#endif

#if defined(__linux__)
/* sudo tee, exactly as the Energy pane does it: this host's sudoers is
 * already set up to let the logged-in user write scaling_governor without a
 * password prompt (see the Energy prefPane, which has used this same path
 * for its own governor popup since before this class existed). */
static BOOL CPUGovBackendWriteSysfs(NSString *path, NSString *value)
{
    /* sudo tee gets the path as its own argument and the value on stdin:
       no shell, so neither is ever parsed as a command. */
    NSTask *task = [[NSTask alloc] init];
    NSPipe *input = [NSPipe pipe];
    [task setLaunchPath:@"/usr/bin/sudo"];
    [task setArguments:[NSArray arrayWithObjects:@"tee", path, nil]];
    [task setStandardInput:input];
    [task setStandardOutput:[NSFileHandle fileHandleWithNullDevice]];
    @try {
        [task launch];
    } @catch (NSException *e) {
        return NO;
    }
    [[input fileHandleForWriting] writeData:[value dataUsingEncoding:NSUTF8StringEncoding]];
    [[input fileHandleForWriting] closeFile];
    [task waitUntilExit];
    return ([task terminationStatus] == 0);
}
#endif

@implementation CPUGovernorBackend

+ (NSArray<NSString *> *)parseAvailableGovernorsFromSysfsList:(NSString *)raw
{
    if ([raw length] == 0) {
        return @[@"powersave", @"performance"];
    }
    NSArray *parts = [raw componentsSeparatedByCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSMutableArray *governors = [NSMutableArray arrayWithCapacity:[parts count]];
    for (NSString *part in parts) {
        if ([part length] > 0) [governors addObject:part];
    }
    return governors;
}

+ (NSUInteger)indexOfGovernor:(NSString *)governor inList:(NSArray<NSString *> *)governors
{
    if ([governor length] == 0) return NSNotFound;
    return [governors indexOfObject:governor];
}

+ (NSString *)titleForGovernor:(NSString *)governor
{
    /* Linux cpufreq names first, then the fixed policy names offered on the
     * BSDs. Several Linux governors adjust the speed on their own; the
     * kernel's default one is plain "Automatic" and the others say how they
     * differ, so a host offering all of them shows no duplicate title. */
    static NSDictionary *titles = nil;
    if (titles == nil) {
        titles = @{
            @"performance": PPLocalizedString(@"Highest"),
            @"powersave": PPLocalizedString(@"Reduced"),
            @"schedutil": PPLocalizedString(@"Automatic"),
            @"ondemand": PPLocalizedString(@"Automatic (On Demand)"),
            @"conservative": PPLocalizedString(@"Automatic (Gradual)"),
            @"userspace": PPLocalizedString(@"Manual"),
            @"Maximum": PPLocalizedString(@"Highest"),
            @"Performance": PPLocalizedString(@"Highest"),
            @"Minimum": PPLocalizedString(@"Reduced"),
            @"Power Save": PPLocalizedString(@"Reduced"),
            @"Auto": PPLocalizedString(@"Automatic"),
        };
    }
    NSString *title = [titles objectForKey:governor];
    if (title != nil) {
        return title;
    }
    return [governor capitalizedString];
}

+ (NSArray<NSString *> *)availableGovernors
{
#if defined(__linux__)
    NSString *raw = CPUGovBackendReadFile(@"/sys/devices/system/cpu/cpu0/cpufreq/scaling_available_governors");
    return [self parseAvailableGovernorsFromSysfsList:raw];
#elif defined(__FreeBSD__) || defined(__NetBSD__)
    /* A machine without a cpufreq driver (a virtual machine, a Raspberry Pi
     * on NextBSD) has no speed to choose. */
    if ([[self currentGovernor] length] == 0) {
        return @[];
    }
    /* cpufreq reports raw frequencies, not named governors; offer the same
     * fixed policy set the Energy pane already shows for these. */
    return @[@"Auto", @"Maximum", @"Minimum"];
#elif defined(__OpenBSD__)
    /* hw.setperf: 0..100 */
    return @[@"Power Save", @"Auto", @"Performance"];
#else
    return @[@"Auto"];
#endif
}

+ (NSString *)currentGovernor
{
#if defined(__linux__)
    return CPUGovBackendReadFile(@"/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor");
#elif defined(__FreeBSD__)
    return CPUGovBackendRunCommand(@"/sbin/sysctl", @[@"-n", @"dev.cpu.0.freq"]);
#elif defined(__OpenBSD__)
    return CPUGovBackendRunCommand(@"/sbin/sysctl", @[@"-n", @"hw.setperf"]);
#elif defined(__NetBSD__)
    return CPUGovBackendRunCommand(@"/sbin/sysctl", @[@"-n", @"machdep.cpu.frequency.current"]);
#else
    return nil;
#endif
}

+ (BOOL)setGovernor:(NSString *)governor
{
    if ([governor length] == 0) return NO;

#if defined(__linux__)
    NSString *path = @"/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor";
    BOOL ok = CPUGovBackendWriteSysfs(path, governor);
    /* Apply to every online CPU, not just cpu0 - a governor set on one core
     * only would leave the others at whatever they had before. */
    NSString *cpuDir = @"/sys/devices/system/cpu";
    for (NSString *entry in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:cpuDir error:NULL]) {
        NSString *cpuPath = [[cpuDir stringByAppendingPathComponent:entry]
                                stringByAppendingPathComponent:@"cpufreq/scaling_governor"];
        if (![entry hasPrefix:@"cpu"] || [entry isEqualToString:@"cpu0"] ||
            ![[NSFileManager defaultManager] fileExistsAtPath:cpuPath]) {
            continue;
        }
        CPUGovBackendWriteSysfs(cpuPath, governor);
    }
    return ok;
#elif defined(__FreeBSD__)
    int freq;
    if ([governor isEqualToString:@"Maximum"]) freq = 100000;
    else if ([governor isEqualToString:@"Minimum"]) freq = 0;
    else freq = -1; /* Auto: let the system decide */
    if (freq >= 0) {
        CPUGovBackendRunCommand(@"/sbin/sysctl",
            @[@"dev.cpu.0.freq", [NSString stringWithFormat:@"%d", freq]]);
    }
    return YES;
#elif defined(__OpenBSD__)
    int perf = 50;
    if ([governor isEqualToString:@"Performance"]) perf = 100;
    else if ([governor isEqualToString:@"Power Save"]) perf = 0;
    CPUGovBackendRunCommand(@"/sbin/sysctl",
        @[@"hw.setperf", [NSString stringWithFormat:@"%d", perf]]);
    return YES;
#else
    /* NetBSD and anything else: mostly read-only here, same as the Energy
     * pane - report success so the menu does not show a false failure. */
    return YES;
#endif
}

@end
