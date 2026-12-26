/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import <Foundation/Foundation.h>

/* Power management on a system where powerd owns the policy (NextBSD, as on
 * a Mac): battery state, the display and system sleep timers and sleeping
 * now all go through pmset(1), the daemon's own command line client, so the
 * settings the panes show are the ones powerd acts on and not a second,
 * competing set of timers (X DPMS, sysctl).  The parsers are separate from
 * the commands so they can be tested against captured pmset output on any
 * system. */
@interface EnergyPMSet : NSObject

/* YES where pmset(1) is installed, which is where powerd is the power
 * policy; every other method here is only meaningful then. */
+ (BOOL)isAvailable;

/* `pmset -g batt` parsed into the keys EnergyBackend +readBatteryInfo
 * hands out: "source" (AC, Battery, UPS or Unknown), "percent" (-1 without
 * a battery), "status" (empty without a battery) and "minutesRemaining"
 * (to empty on battery, to full on AC; -1 while powerd has no estimate or
 * there is none). */
+ (NSDictionary *)batteryInfoFromOutput:(NSString *)output;
+ (NSDictionary *)readBatteryInfo;

/* `pmset -g` parsed into setting name -> value, both strings, for the
 * settings in use on the current power source. */
+ (NSDictionary<NSString *, NSString *> *)settingsFromOutput:(NSString *)output;
+ (NSDictionary<NSString *, NSString *> *)readSettings;

/* A timer setting in minutes (0 = never), -1 when this machine does not
 * offer it. */
+ (int)readMinutesForSetting:(NSString *)name;
/* Sets a timer for all power sources through sudo, and returns whether
 * pmset reports the new value afterwards.  A value already in force is left
 * alone, so applying the same settings again at login asks for no
 * password. */
+ (BOOL)setMinutes:(int)minutes forSetting:(NSString *)name;

/* `pmset -g cap`: the names of the settings this machine supports.  powerd
 * accepts and ignores the others, so a pane must not offer them. */
+ (NSSet<NSString *> *)capabilitiesFromOutput:(NSString *)output;
+ (BOOL)supportsSetting:(NSString *)name;

/* A 0/1 setting such as womp or autorestart.  Setting one the machine does
 * not support fails. */
+ (BOOL)readFlagForSetting:(NSString *)name;
+ (BOOL)setFlag:(BOOL)on forSetting:(NSString *)name;

/* disksleep is a timer, which the pane offers as on or off.  Switching it
 * on keeps a delay that is already set. */
+ (BOOL)diskSleepEnabled;
+ (BOOL)setDiskSleepEnabled:(BOOL)enable;

/* Whether the root domain's IOSleepSupported in `ioreg -l -n
 * IOPMrootDomain` output is Yes.  arm64 machines and virtual machines
 * without S3 say No; there pmset sleepnow fails and nothing sleeps. */
+ (BOOL)sleepSupportedFromIORegOutput:(NSString *)output;
+ (BOOL)systemSleepSupported;

/* The Energy pane's "prevent computer from sleeping when display is off"
 * in pmset terms: sleep 0, or else the system sleeps when the display does
 * (sleep follows displaysleep), as on a Mac. */
+ (BOOL)systemSleepPrevented;
+ (BOOL)setSystemSleepPrevented:(BOOL)prevent;

/* pmset sleepnow through sudo; NO when it did not start a sleep. */
+ (BOOL)sleepNow;

@end
