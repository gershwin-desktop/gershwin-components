/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The built-in status items of S12 and what they share
   (StatusItems/Shared): the refresh timer that runs only while the item is
   visible, the menu filled from the last reading as it opens, a redraw
   only when what the bar shows changes, the widths of the old extras;
   then each item against stand-ins for what it reads
   (battery files and sysctls, processor and memory counts, the backlight,
   the saved keyboard layouts, the sound system, the Bluetooth stack), each
   menu in the old extras' German, and the built bundles' strings and
   icons.  The battery cases are those of
   Menu's t_BatteryRefresh and t_BatteryLidMenuItem, against the item.
   Starts a private Xvfb (the toolkit needs a display for its menus). */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "StatusItemRefresh.h"
#import <objc/runtime.h>
#import "StatusBarHost.h"
#import "BacklightBackend.h"
#import "BluetoothBackend.h"
#import "BluetoothMenuState.h"
#import "EnergyLidCloseOnce.h"
#import "JackSupervisor.h"
#import "SoundBackend.h"
#import "MBTestXvfb.h"
#import "MBTestLanguage.h"
#include <math.h>

/* The items' interfaces, as their sources declare them. */
@interface CPUStatusItem : NSObject
- (NSStatusItem *)item;
- (void)refresh;
- (BOOL)readTotalTicks:(unsigned long long *)total idleTicks:(unsigned long long *)idle;
- (double)usage;
@end
@interface RAMStatusItem : NSObject
- (NSStatusItem *)item;
- (void)refresh;
- (BOOL)readTotalKB:(unsigned long long *)total usedKB:(unsigned long long *)used;
@end
@interface BatteryStatusItem : NSObject
- (NSStatusItem *)item;
- (void)refresh;
- (BOOL)hasBattery;
- (NSString *)readFile:(NSString *)path;
- (NSString *)sysctlValue:(NSString *)name;
- (EnergyLidCloseOnceArmer *)createLidArmerWithUnsupportedReason:(NSString **)reason;
- (void)toggleStayAwakeAtLidClose:(id)sender;
- (NSString *)iconName;
@end
@interface BrightnessStatusItem : NSObject
- (NSStatusItem *)item;
- (void)refresh;
- (id<BacklightBackend>)createBackend;
@end
@interface KeyboardStatusItem : NSObject
- (NSStatusItem *)item;
- (void)refresh;
- (BOOL)canSwitchLayouts;
- (NSDictionary *)savedPreferences;
- (NSArray *)menuLayouts;
@end
@interface SoundStatusItem : NSObject
- (NSStatusItem *)item;
- (void)refresh;
- (id<SoundBackend>)createBackend;
- (JackSupervisor *)createJackSupervisor;
@end
@interface BluetoothStatusItem : NSObject
- (NSStatusItem *)item;
- (void)refresh;
- (id<BluetoothBackend>)createBackend;
@end

#pragma mark - Helpers

static NSUInteger changes;

@interface ChangeCounter : NSObject
@end
@implementation ChangeCounter
- (void)changed:(NSNotification *)notification
{
    changes++;
}
@end

/* Runs the main loop for that long; it returns at once when nothing is
   attached to it, while work of other threads may still be coming. */
static void Spin(NSTimeInterval seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([end timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
        usleep(5000);
    }
}

/* Spins until the condition holds, at most a few seconds. */
static BOOL SpinUntil(BOOL (^condition)(void))
{
    for (int i = 0; i < 100 && !condition(); i++) {
        Spin(0.05);
    }
    return condition();
}

/* The menu as the toolkit has it filled when it opens. */
static NSArray *Open(id item)
{
    NSMenu *menu = [[(CPUStatusItem *)item item] menu];
    [(id)[menu delegate] menuNeedsUpdate:menu];
    return [menu itemArray];
}

/* The item's refresh (StatusItemRefresh), as it keeps it. */
static StatusItemRefresh *Refresher(id item)
{
    return [item valueForKey:@"refresher"];
}

static NSArray *Titles(NSArray *lines)
{
    NSMutableArray *titles = [NSMutableArray array];
    for (NSMenuItem *line in lines) {
        [titles addObject:[line isSeparatorItem] ? @"-" : [line title]];
    }
    return titles;
}

static NSMenuItem *LineWithAction(NSArray *lines, SEL action)
{
    for (NSMenuItem *line in lines) {
        if ([line action] == action) {
            return line;
        }
    }
    return nil;
}

/* The width the old extras had: text, 8 of their own, 4 on each side,
   and the image with its gap. */
static CGFloat OldWidth(NSString *text, CGFloat image)
{
    NSFont *font = [NSFont menuBarFontOfSize:0];
    CGFloat width = ceil([text sizeWithAttributes:@{NSFontAttributeName: font}].width) + 16.0;
    return image > 0.0 ? width + image + GSCellTextImageXDist : width;
}

#pragma mark - Stand-ins

/* The icons of the built bundles, for the items' StatusItemImage (the
   makefile renames it): in a test tool the items' bundle is the tool,
   which carries none.  Kept once loaded, as StatusItemImage does. */
NSImage *BuiltStatusItemImage(Class owner, NSString *name);
NSImage *BuiltStatusItemImage(Class owner, NSString *name)
{
    static NSMutableDictionary *images;
    if (name == nil) {
        return nil;
    }
    if (images == nil) {
        images = [NSMutableDictionary new];
    }
    if (images[name] != nil) {
        return images[name];
    }
    for (NSString *item in @[ @"Battery", @"CPU", @"Brightness", @"Sound", @"Bluetooth" ]) {
        NSString *path = [NSString stringWithFormat:@"%@/../../StatusItems/%@/%@.bundle",
            [[NSFileManager defaultManager] currentDirectoryPath], item, item];
        NSString *file = [[NSBundle bundleWithPath:path] pathForImageResource:name];
        if (file != nil) {
            images[name] = [[[NSImage alloc] initWithContentsOfFile:file] autorelease];
            return images[name];
        }
    }
    return nil;
}

@interface FakeCPU : CPUStatusItem
{
@public
    unsigned long long total, idle;
    NSUInteger reads;
}
@end
@implementation FakeCPU
- (BOOL)readTotalTicks:(unsigned long long *)t idleTicks:(unsigned long long *)i
{
    reads++;
    *t = total;
    *i = idle;
    return YES;
}
@end

@interface FakeRAM : RAMStatusItem
{
@public
    unsigned long long total, used;
}
@end
@implementation FakeRAM
- (BOOL)readTotalKB:(unsigned long long *)t usedKB:(unsigned long long *)u
{
    *t = total;
    *u = used;
    return total > 0;
}
@end

static NSString *const AcOnline = @"/sys/class/power_supply/AC/online";
static NSString *const BatStatus = @"/sys/class/power_supply/BAT0/status";
static NSString *const BatCapacity = @"/sys/class/power_supply/BAT0/capacity";

/* The real item reading its "sysfs" files out of a dictionary; on FreeBSD
   the same readings come as hw.acpi sysctls. */
@interface FakeBattery : BatteryStatusItem
{
@public
    NSDictionary *sysfs;
}
@end
@implementation FakeBattery
- (BOOL)hasBattery
{
    return YES;
}
- (NSString *)readFile:(NSString *)path
{
    return [sysfs objectForKey:path];
}
- (NSString *)sysctlValue:(NSString *)name
{
    NSDictionary *names = @{@"hw.acpi.acline": AcOnline, @"hw.acpi.battery.life": BatCapacity};
    if ([name isEqualToString:@"hw.acpi.battery.state"]) {
        return @{@"Discharging": @"1", @"Charging": @"2", @"Full": @"7"}[sysfs[BatStatus]];
    }
    return names[name] != nil ? sysfs[names[name]] : nil;
}
@end

@interface FakeLidSource : NSObject <EnergyLidEventSource>
{
    void (^handler)(BOOL closed);
}
- (void)close;
@end
@implementation FakeLidSource
- (void)setLidStateHandler:(void (^)(BOOL closed))block
{
    [handler release];
    handler = [block copy];
}
- (void)start
{
}
- (void)stop
{
}
- (void)close
{
    if (handler != nil) {
        handler(YES);
    }
}
@end

@interface FakeInhibitor : NSObject <EnergySleepInhibitor>
{
    BOOL inhibiting;
}
@end
@implementation FakeInhibitor
- (BOOL)startInhibitingLidHandlingWhy:(NSString *)why error:(NSError **)error
{
    inhibiting = YES;
    return YES;
}
- (void)stopInhibiting
{
    inhibiting = NO;
}
- (BOOL)isInhibiting
{
    return inhibiting;
}
@end

@interface LidBattery : FakeBattery
{
@public
    FakeLidSource *lid;
}
@end
@implementation LidBattery
- (EnergyLidCloseOnceArmer *)createLidArmerWithUnsupportedReason:(NSString **)reason
{
    lid = [FakeLidSource new];
    return [[[EnergyLidCloseOnceArmer alloc] initWithLidEventSource:lid
                                                          inhibitor:[[FakeInhibitor new] autorelease]]
        autorelease];
}
@end

@interface NoLidBattery : FakeBattery
@end
@implementation NoLidBattery
- (EnergyLidCloseOnceArmer *)createLidArmerWithUnsupportedReason:(NSString **)reason
{
    *reason = @"stand-in: no lid handling here";
    return nil;
}
@end

@interface FakeBacklight : NSObject <BacklightBackend>
{
@public
    int current, maximum;
}
@end
@implementation FakeBacklight
- (int)current
{
    return current;
}
- (int)maximum
{
    return maximum;
}
- (void)set:(int)value
{
    current = value;
}
@end

static FakeBacklight *backlight;

@interface FakeBrightness : BrightnessStatusItem
@end
@implementation FakeBrightness
- (id<BacklightBackend>)createBackend
{
    return backlight;
}
@end

static NSDictionary *savedKeyboard;
static NSArray *keyboardMenu;

@interface FakeKeyboard : KeyboardStatusItem
@end
@implementation FakeKeyboard
- (BOOL)canSwitchLayouts
{
    return YES;
}
- (NSDictionary *)savedPreferences
{
    return savedKeyboard;
}
- (NSArray *)menuLayouts
{
    return keyboardMenu;
}
@end

/* The part of a sound backend the item uses. */
@interface FakeSound : NSObject
{
@public
    float volume;
    BOOL muted;
}
@end
@implementation FakeSound
- (BOOL)isAvailable
{
    return YES;
}
- (float)outputVolume
{
    return volume;
}
- (BOOL)setOutputVolume:(float)v
{
    volume = v;
    return YES;
}
- (BOOL)isOutputMuted
{
    return muted;
}
- (BOOL)setOutputMuted:(BOOL)m
{
    muted = m;
    return YES;
}
@end

static FakeSound *sound;
/* What the stand-in JACK reports; starting unless a case says else. */
static NSDictionary *jackStatus;

@interface FakeJack : JackSupervisor
@end
@implementation FakeJack
- (void)start
{
}
- (void)stop
{
}
- (NSDictionary *)statusDictionary
{
    return jackStatus ?: @{JackStatusState: JackStateStarting};
}
@end

@interface FakeSoundItem : SoundStatusItem
@end
@implementation FakeSoundItem
- (id<SoundBackend>)createBackend
{
    return (id<SoundBackend>)sound;
}
- (JackSupervisor *)createJackSupervisor
{
    return [[[FakeJack alloc] initWithEnvironment:nil] autorelease];
}
@end

/* A stack with one connected headset, or without its tools. */
@interface FakeStack : NSObject
{
@public
    BOOL installed;
    BOOL on;
}
@end
@implementation FakeStack
- (BOOL)toolsInstalled
{
    return installed;
}
- (BluetoothAdapterState *)adapterState
{
    BluetoothAdapterState *adapter = [[BluetoothAdapterState new] autorelease];
    [adapter setPowered:on];
    return adapter;
}
- (NSArray *)knownDevices
{
    BluetoothDevice *device = [[BluetoothDevice new] autorelease];
    [device setAddress:@"10:CE:02:6F:A6:8A"];
    [device setName:@"Headset"];
    [device setPaired:YES];
    [device setConnected:YES];
    [device setBatteryPercent:-1];
    return @[ device ];
}
- (BOOL)setPowered:(BOOL)powered
{
    on = powered;
    return YES;
}
@end

static FakeStack *stack;

@interface FakeBluetooth : BluetoothStatusItem
@end
@implementation FakeBluetooth
- (id<BluetoothBackend>)createBackend
{
    return (id<BluetoothBackend>)stack;
}
@end

#pragma mark - Cases

static void TestBase(void)
{
    START_SET("the base: refresh timer, menu, redraws")
    FakeCPU *cpu = [[FakeCPU alloc] init];
    NSStatusItem *item = [cpu item];
    PASS(item != nil && [[NSStatusBar systemStatusBar] isKindOfClass:[NSStatusBar class]],
         "the item is made through the system status bar");
    PASS([item menu] != nil && [[item menu] delegate] != nil && ![[item menu] autoenablesItems],
         "with a menu filled as it opens, its lines enabled by the item");
    PASS(cpu->reads == 1, "the refresh reads at once while the item is visible");
    PASS([Refresher(cpu) interval] == 2.0, "the CPU is read every two seconds, as the old extra");
    StatusItemRefresh *fast = [[StatusItemRefresh alloc] initWithItem:item interval:0.2
                                                               action:^{}];
    PASS([fast interval] == 1.0, "never more often than once a second");
    [fast release];
    Spin(2.3);
    PASS(cpu->reads >= 2, "the timer refreshes while the item is visible (%lu)",
         (unsigned long)cpu->reads);
    [item setVisible:NO];
    NSUInteger before = cpu->reads;
    Spin(2.5);
    PASS(cpu->reads == before, "and stops while it is hidden");
    [item setVisible:YES];
    PASS(cpu->reads == before + 1, "showing it again reads at once");
    Spin(2.3);
    PASS(cpu->reads >= before + 2, "and the timer runs again");
    [Refresher(cpu) stop];

    cpu->total = 1000;
    cpu->idle = 500;
    [cpu refresh];
    cpu->total = 1100;
    cpu->idle = 525;
    changes = 0;
    [cpu refresh];
    PASS_EQUAL([[item button] title], @"75%", "the load since the last reading is shown");
    PASS(changes > 0, "a new value redraws the bar");
    changes = 0;
    cpu->total = 1200;
    cpu->idle = 550;
    [cpu refresh];
    PASS(changes == 0, "the same value again redraws nothing");
    PASS(fabs([item length] - OldWidth(@"00%", [[[item button] image] size].width)) < 0.01,
         "as wide as the old extra (%g)", [item length]);
    PASS([[[item button] image] size].width == 18.0, "with its 18 point icon");

    cpu->total = 1300;
    cpu->idle = 650;
    NSUInteger readsBefore = cpu->reads;
    NSArray *lines = Open(cpu);
    PASS_EQUAL(Titles(lines), @[ @"CPU: 75%" ], "the menu says what the bar says");
    PASS(cpu->reads == readsBefore, "opening the menu reads nothing, as the old extra");
    PASS(![lines[0] isEnabled], "the line only informs");
    [cpu refresh];
    PASS_EQUAL(Titles(Open(cpu)), @[ @"CPU: 0%" ], "the next reading is in the menu");
    [cpu release];
    END_SET("the base: refresh timer, menu, redraws")
}

static void TestRAM(void)
{
    START_SET("RAM")
    FakeRAM *ram = [[FakeRAM alloc] init];
    ram->total = 8ULL * 1024 * 1024;
    ram->used = 2ULL * 1024 * 1024;
    [ram refresh];
    NSArray *lines = Open(ram);
    PASS_EQUAL(Titles(lines), (@[ @"RAM: 25%", @"2.0 / 8.0 GB" ]), "the menu says how much is in use");
    PASS_EQUAL([[[ram item] button] title], @"25%", "the bar shows the share");
    ram->total = 512 * 1024;
    ram->used = 128 * 1024;
    [ram refresh];
    PASS_EQUAL(Titles(Open(ram)), (@[ @"RAM: 25%", @"128 / 512 MB" ]),
               "under a gigabyte in megabytes");
    PASS([Refresher(ram) interval] == 2.0, "read every two seconds");
    [ram release];
    END_SET("RAM")
}

static NSDictionary *Battery(NSString *ac, NSString *status, NSString *capacity)
{
    return @{AcOnline: ac, BatStatus: status, BatCapacity: capacity,
             @"/sys/class/power_supply/BAT0/energy_now": @"39800000",
             @"/sys/class/power_supply/BAT0/power_now": @"15000000"};
}

static void TestBattery(void)
{
    START_SET("Battery: refreshed after start, redrawn on a new icon")
    LidBattery *battery = [[LidBattery alloc] init];
    NSStatusItem *item = [battery item];
    PASS([battery iconName] == nil && [item length] == 0.0,
         "with nothing read there is no icon, not a made up 0 percent");
    battery->sysfs = [Battery(@"0", @"Discharging", @"70") retain];
    changes = 0;
    [battery refresh];
    PASS_EQUAL([battery iconName], @"battery-medium", "70 percent on battery draws the medium icon");
    PASS(changes > 0 && [[item button] image] != nil, "and the bar shows it");
    battery->sysfs = [Battery(@"1", @"Discharging", @"70") retain];
    PASS_EQUAL([battery iconName], @"battery-medium", "the icon stays until something reads");
    NSArray *lines = Open(battery);
    PASS_EQUAL([battery iconName], @"battery-medium", "nor does opening the menu, as the old extra");
    battery->sysfs = [Battery(@"1", @"Charging", @"71") retain];
    [battery refresh];
    PASS_EQUAL([battery iconName], @"battery-charging", "so does the timer");
    battery->sysfs = [Battery(@"1", @"Charging", @"66") retain];
    changes = 0;
    [battery refresh];
    PASS(changes == 0, "a reading with the same icon redraws nothing");
#if defined(__linux__)
    PASS([Refresher(battery) interval] == 10.0, "the timer reads every ten seconds on Linux");
#endif

    battery->sysfs = [Battery(@"0", @"Discharging", @"70") retain];
    [battery refresh];
    lines = Open(battery);
    PASS_EQUAL([lines[0] title], @"70% (Discharging)", "the menu says the charge and the state");
    PASS_EQUAL([lines[1] title], @"Source: Battery", "and the power source");
#if defined(__linux__)
    PASS_EQUAL([lines[2] title], @"2h 39m remaining", "and the time left");
#endif
    PASS_EQUAL([[lines lastObject] title], @"Open Energy Preferences...",
               "the last line opens the Energy pane");

    NSMenuItem *stay = LineWithAction(lines, @selector(toggleStayAwakeAtLidClose:));
    PASS(stay != nil && [stay isEnabled] && [stay state] == NSOffState,
         "Stay awake at lid close is offered, unchecked");
    [battery toggleStayAwakeAtLidClose:stay];
    stay = LineWithAction(Open(battery), @selector(toggleStayAwakeAtLidClose:));
    PASS([stay state] == NSOnState, "checked once armed");
    [battery->lid close];
    stay = LineWithAction(Open(battery), @selector(toggleStayAwakeAtLidClose:));
    PASS([stay state] == NSOffState, "and unchecked once the lid closed");
    [battery release];

    NoLidBattery *noLid = [[NoLidBattery alloc] init];
    stay = LineWithAction(Open(noLid), @selector(toggleStayAwakeAtLidClose:));
    PASS(stay != nil && ![stay isEnabled],
         "without lid handling the line is there but disabled");
    [noLid release];
    END_SET("Battery: refreshed after start, redrawn on a new icon")
}

static void TestBrightness(void)
{
    START_SET("Brightness")
    backlight = [FakeBacklight new];
    backlight->current = 50;
    backlight->maximum = 100;
    FakeBrightness *brightness = [[FakeBrightness alloc] init];
    NSArray *lines = Open(brightness);
    PASS_EQUAL(Titles(lines), (@[ @"Brightness 50%", @"-", @"Increase", @"Decrease", @"-",
                                  @"Open Display Preferences..." ]),
               "the menu has the level, brighter, darker and the Display pane");
    [[LineWithAction(lines, @selector(brightnessUp:)) target]
        performSelector:@selector(brightnessUp:) withObject:nil];
    PASS(backlight->current == 64, "Increase goes a seventh up (%d)", backlight->current);
    backlight->current = 3;
    Open(brightness);
    [brightness performSelector:@selector(brightnessDown:) withObject:nil];
    PASS(backlight->current == 1, "Decrease never goes quite dark (%d)", backlight->current);
    backlight->current = 80;
    [[NSNotificationCenter defaultCenter] postNotificationName:@"BrightnessChanged" object:nil];
    PASS_EQUAL([Titles(Open(brightness)) firstObject], @"Brightness 80%",
               "the brightness keys' change is read");
    PASS(class_getInstanceVariable([BrightnessStatusItem class], "_refresher") == NULL, "nothing is read on a timer");
    [brightness release];
    END_SET("Brightness")
}

static void TestKeyboard(void)
{
    START_SET("Keyboard")
    /* Kept: the item reads them again later, off this pool. */
    savedKeyboard = [@{@"layout": @"de"} retain];
    keyboardMenu = [@[ @{@"layout": @"us"} ] retain];
    FakeKeyboard *keyboard = [[FakeKeyboard alloc] init];
    NSStatusItem *item = [keyboard item];
    PASS([item length] == 0.0, "with one layout to switch to the item takes no room");
    keyboardMenu = [@[ @{@"layout": @"us"}, @{@"layout": @"de"} ] retain];
    [keyboard refresh];
    PASS_EQUAL([[item button] title], @"DE", "with two it shows the layout's code");
    PASS(fabs([item length] - OldWidth(@"DE", 0)) < 0.01, "as wide as the old extra");
    NSArray *lines = Open(keyboard);
    PASS([lines count] == 4 && [lines[1] state] == NSOnState && [lines[0] state] == NSOffState,
         "the menu lists the layouts, the one in use checked");
    PASS_EQUAL([[lines lastObject] title], @"Open Keyboard Preferences...",
               "and opens the Keyboard pane");
    savedKeyboard = [@{@"layout": @"fr"} retain];
    [keyboard refresh];
    lines = Open(keyboard);
    PASS([lines count] == 5 && [lines[0] state] == NSOnState,
         "a layout in use but not in the menu is listed first, checked");
    PASS_EQUAL([[item button] title], @"FR", "and shown on the bar");
    [keyboard release];
    END_SET("Keyboard")
}

static void TestSound(void)
{
    START_SET("Sound")
    sound = [FakeSound new];
    sound->volume = 0.5f;
    FakeSoundItem *item = [[FakeSoundItem alloc] init];
    PASS_EQUAL(Titles(Open(item)), (@[ @"Sound: Unavailable", @"JACK: starting..." ]),
               "before the sound system is found the menu says so");
    PASS(SpinUntil(^BOOL { return [Titles(Open(item)) count] > 2; }),
         "the sound system is found off the main thread");
    NSArray *lines = Open(item);
    PASS_EQUAL(Titles(lines), (@[ @"Volume 50%", @"JACK: starting...", @"-", @"Mute", @"Volume Up",
                                  @"Volume Down", @"-", @"Open Sound Preferences..." ]),
               "the menu has the volume, JACK, mute, louder, quieter and the pane");
    NSImage *medium = [[[item item] button] image];
    [item performSelector:@selector(toggleMute:) withObject:nil];
    lines = Open(item);
    PASS(sound->muted && [lines[3] state] == NSOnState && ![lines[4] isEnabled],
         "Mute mutes, is checked, and louder is off");
    PASS([[[item item] button] image] != medium, "the bar shows the muted icon");
    [item performSelector:@selector(toggleMute:) withObject:nil];
    [item performSelector:@selector(volumeUp:) withObject:nil];
    PASS(fabsf(sound->volume - (0.5f + 0.99f / 7.0f)) < 0.001f, "Volume Up goes a seventh up");
    sound->volume = 0.02f;
    [item performSelector:@selector(volumeDown:) withObject:nil];
    PASS(fabsf(sound->volume - 0.01f) < 0.001f, "Volume Down never goes quite silent");
    sound->volume = 0.9f;
    [[NSNotificationCenter defaultCenter] postNotificationName:@"SoundVolumeChanged" object:nil];
    PASS_EQUAL([Titles(Open(item)) firstObject], @"Volume 90%", "the volume keys' change is read");
    jackStatus = @{JackStatusState: JackStateRunning, JackStatusSampleRate: @44100,
                   JackStatusBufferFrames: @512};
    PASS_EQUAL(Titles(Open(item))[1], @"JACK: running, 44.1 kHz, 512 frames",
               "JACK running: its rate and frames, as the old extra");
    jackStatus = nil;
    [item release];
    END_SET("Sound")
}

static void TestBluetooth(void)
{
    START_SET("Bluetooth")
    stack = [FakeStack new];
    PASS([[FakeBluetooth alloc] init] == nil, "without the stack's tools there is no item");
    stack->installed = YES;
    stack->on = YES;
    FakeBluetooth *bluetooth = [[FakeBluetooth alloc] init];
    PASS(SpinUntil(^BOOL {
             return [Titles(Open(bluetooth)) containsObject:@"Turn Bluetooth Off"];
         }),
         "the stack is read off the main thread");
    NSArray *titles = Titles(Open(bluetooth));
    PASS([titles[0] isEqual:@"Bluetooth: On"] && [titles containsObject:@"Headset"]
             && [[titles lastObject] isEqual:@"Open Bluetooth Preferences..."],
         "the menu has the radio, the connected device and the pane (%s)",
         [[titles description] UTF8String]);
    [bluetooth performSelector:@selector(turnBluetoothOff:) withObject:nil];
    PASS(SpinUntil(^BOOL {
             return [Titles(Open(bluetooth)) containsObject:@"Turn Bluetooth On"];
         }),
         "turning the radio off is read back");
    PASS([Refresher(bluetooth) interval] == 60.0, "the stack is read once a minute");
    [bluetooth release];
    END_SET("Bluetooth")
}

/* With German as the session's language each menu says what the old
   extra says.  In this tool the items' bundle is the tool, which carries
   the bundles' tables (the makefile's resources). */
static void TestGerman(void)
{
    START_SET("in German")
    MBTestUseLanguage(@"German", [NSBundle mainBundle]);
    FakeCPU *cpu = [[FakeCPU alloc] init];
    PASS_EQUAL(Titles(Open(cpu)), @[ @"CPU: 0%" ], "CPU (the same words in German)");
    [cpu release];

    FakeRAM *ram = [[FakeRAM alloc] init];
    ram->total = 8ULL * 1024 * 1024;
    ram->used = 2ULL * 1024 * 1024;
    [ram refresh];
    PASS_EQUAL([Titles(Open(ram)) firstObject], @"Arbeitsspeicher: 25%", "RAM");
    [ram release];

    LidBattery *battery = [[LidBattery alloc] init];
    battery->sysfs = [Battery(@"0", @"Discharging", @"70") retain];
    [battery refresh];
    NSArray *titles = Titles(Open(battery));
    PASS([titles[0] isEqual:@"70% (Wird entladen)"] && [titles[1] isEqual:@"Stromquelle: Batterie"]
         && [titles containsObject:@"Beim Zuklappen wach bleiben"]
         && [[titles lastObject] isEqual:@"Einstellungen für Energie öffnen..."],
         "Battery (%s)", [[titles description] UTF8String]);
    [battery release];

    backlight->current = 50;
    FakeBrightness *brightness = [[FakeBrightness alloc] init];
    PASS_EQUAL(Titles(Open(brightness)), (@[ @"Helligkeit 50%", @"-", @"Heller", @"Dunkler", @"-",
                                             @"Einstellungen für Bildschirm öffnen..." ]),
               "Brightness");
    [brightness release];

    FakeKeyboard *keyboard = [[FakeKeyboard alloc] init];
    PASS_EQUAL([Titles(Open(keyboard)) lastObject], @"Einstellungen für Tastatur öffnen...", "Keyboard");
    [keyboard release];

    sound->volume = 0.5f;
    sound->muted = NO;
    jackStatus = @{JackStatusState: JackStateRunning, JackStatusSampleRate: @48000,
                   JackStatusBufferFrames: @256};
    FakeSoundItem *item = [[FakeSoundItem alloc] init];
    SpinUntil(^BOOL { return [Titles(Open(item)) count] > 2; });
    PASS_EQUAL(Titles(Open(item)), (@[ @"Lautstärke 50%", @"JACK: aktiv, 48 kHz, 256 Frames", @"-",
                                       @"Ton aus", @"Lauter", @"Leiser", @"-",
                                       @"Einstellungen für Ton öffnen..." ]),
               "Sound, the JACK line too");
    jackStatus = @{JackStatusState: JackStateFailed};
    PASS_EQUAL(Titles(Open(item))[1], @"JACK: Fehler, siehe Protokoll", "and JACK failing");
    jackStatus = nil;
    [item release];

    stack->on = YES;
    FakeBluetooth *bluetooth = [[FakeBluetooth alloc] init];
    PASS(SpinUntil(^BOOL { return [Titles(Open(bluetooth)) containsObject:@"Bluetooth deaktivieren"]; })
         && [Titles(Open(bluetooth))[0] isEqual:@"Bluetooth: Ein"]
         && [[Titles(Open(bluetooth)) lastObject] isEqual:@"Einstellungen für Bluetooth öffnen..."],
         "Bluetooth (%s)", [[Titles(Open(bluetooth)) description] UTF8String]);
    [bluetooth release];
    MBTestUseLanguage(@"English", [NSBundle mainBundle]);
    END_SET("in German")
}

/* What each built bundle carries: its principal class, its icons and the
   old extras' strings in German and Japanese. */
static void TestBundles(void)
{
    START_SET("the built bundles")
    NSDictionary *icons = @{@"Battery": @"battery-charging", @"CPU": @"cpu", @"RAM": @"ram",
                            @"Brightness": @"brightness", @"Keyboard": @"",
                            @"Sound": @"volume-muted", @"Bluetooth": @"bluetooth-off"};
    for (NSString *name in icons) {
        NSString *path = [NSString stringWithFormat:@"%@/../../StatusItems/%@/%@.bundle",
            [[NSFileManager defaultManager] currentDirectoryPath], name, name];
        NSBundle *bundle = [NSBundle bundleWithPath:path];
        NSString *class = [[bundle infoDictionary] objectForKey:@"NSPrincipalClass"];
        PASS_EQUAL(class, [name stringByAppendingString:@"StatusItem"], "%s names its class",
                   [name UTF8String]);
        PASS([[bundle bundleIdentifier] hasPrefix:@"io.github.gershwin-desktop.statusitem."],
             "%s is a status item", [name UTF8String]);
        if ([icons[name] length] > 0) {
            NSImage *image = [[[NSImage alloc]
                initWithContentsOfFile:[bundle pathForImageResource:icons[name]]] autorelease];
            PASS(image != nil && [[image representations] count] == 2,
                 "%s carries its icon in two sizes", [name UTF8String]);
        }
        NSString *german = [bundle pathForResource:@"Localizable" ofType:@"strings" inDirectory:nil
                                   forLocalization:@"German"];
        NSDictionary *strings = [[NSString stringWithContentsOfFile:german] propertyListFromStringsFileFormat];
        PASS_EQUAL(strings[@"Volume %d%%"], @"Lautstärke %d%%", "%s speaks German",
                   [name UTF8String]);
        NSString *japanese = [bundle pathForResource:@"Localizable" ofType:@"strings" inDirectory:nil
                                     forLocalization:@"Japanese"];
        PASS([[[NSString stringWithContentsOfFile:japanese] propertyListFromStringsFileFormat]
                 count] > 50, "%s speaks Japanese", [name UTF8String]);
    }
    END_SET("the built bundles")
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    pid_t xvfb = MBTestXvfbStart();
    if (xvfb == 0) {
        printf("SKIP: t_StatusItems needs Xvfb\n");
        [pool release];
        return 0;
    }
    [NSApplication sharedApplication];
    [[NSUserDefaults standardUserDefaults]
        removePersistentDomainForName:[[NSProcessInfo processInfo] processName]];
    ChangeCounter *counter = [ChangeCounter new];
    [[NSNotificationCenter defaultCenter] addObserver:counter selector:@selector(changed:)
                                                 name:SBStatusBarDidChangeNotification object:nil];
    TestBase();
    TestRAM();
    TestBattery();
    TestBrightness();
    TestKeyboard();
    TestSound();
    TestBluetooth();
    TestGerman();
    TestBundles();
    MBTestXvfbStop(xvfb);
    [pool release];
    return 0;
}
