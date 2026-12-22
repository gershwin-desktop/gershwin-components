/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The notifications status item (S13) as Menu loads it, on a private
   dbus-daemon and a private Xvfb, driven as a program would drive it
   (gdbus): the bundle serves org.freedesktop.Notifications, a Notify
   shows its bubble and lands in the bell's menu, CloseNotification takes
   the bubble away, Do Not Disturb strikes the bell through, holds
   bubbles back and is kept in the defaults, Clear History empties the
   menu, and a second server leaves the name to the first and says so;
   the menus also in the old extra's German.
   The server's rules themselves are tested in Menu/Tests/Unit
   (t_Notification*), whose files the bundle compiles unchanged. */

#import <AppKit/AppKit.h>
#import <GNUstepGUI/GSTheme.h>
#import "Testing.h"
#import "StatusBarHost.h"
#import "MBTestXvfb.h"
#import "MBTestLanguage.h"
#include <math.h>
#include <signal.h>
#include <stdlib.h>

static BOOL Wait(BOOL (^condition)(void), NSTimeInterval seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (!condition()) {
        if ([end timeIntervalSinceNow] < 0) {
            return NO;
        }
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    return YES;
}

static pid_t StartBus(void)
{
    FILE *out = popen("dbus-daemon --session --fork --print-address=1 --print-pid=1", "r");
    char address[512] = "", pid[32] = "";
    BOOL read = out != NULL && fgets(address, sizeof(address), out) != NULL
                && fgets(pid, sizeof(pid), out) != NULL;
    if (out != NULL) {
        pclose(out);
    }
    if (!read) {
        return 0;
    }
    address[strcspn(address, "\n")] = '\0';
    setenv("DBUS_SESSION_BUS_ADDRESS", address, 1);
    return (pid_t)atoi(pid);
}

/* A method of the server called as a program calls it, the run loop
   running meanwhile (the server hands each call to the main thread). */
static NSString *Call(NSString *method, NSArray *arguments)
{
    NSTask *task = [[NSTask new] autorelease];
    NSPipe *output = [NSPipe pipe];
    NSMutableDictionary *environment = [[[[NSProcessInfo processInfo] environment] mutableCopy] autorelease];
    environment[@"DBUS_SESSION_BUS_ADDRESS"] = [NSString stringWithUTF8String:getenv("DBUS_SESSION_BUS_ADDRESS")];
    [task setEnvironment:environment];
    [task setLaunchPath:@"/usr/bin/env"];
    [task setArguments:[@[ @"gdbus", @"call", @"--session", @"--timeout", @"5", @"--dest",
                           @"org.freedesktop.Notifications", @"--object-path", @"/org/freedesktop/Notifications",
                           @"--method", [@"org.freedesktop.Notifications." stringByAppendingString:method] ]
                           arrayByAddingObjectsFromArray:arguments]];
    [task setStandardOutput:output];
    [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    [task launch];
    Wait(^BOOL { return ![task isRunning]; }, 10);
    NSData *data = [[output fileHandleForReading] readDataToEndOfFile];
    return [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
}

static NSString *Notify(NSString *summary, NSString *body)
{
    return Call(@"Notify", @[ @"t_Notifications", @"uint32 0", @"", summary, body, @"@as []", @"@a{sv} {}", @"int32 -1" ]);
}

/* The bubbles on screen: plain panels (menus are panels of their own
   class). */
static NSUInteger Bubbles(void)
{
    NSUInteger count = 0;
    for (NSWindow *window in [NSApp windows]) {
        if ([window class] == [NSPanel class] && [window isVisible]) {
            count++;
        }
    }
    return count;
}

static NSArray *Titles(NSStatusItem *item)
{
    NSMenu *menu = [item menu];
    [(id)[menu delegate] menuNeedsUpdate:menu];
    /* The toolkit titles separators with dashes; they read as empty here. */
    NSMutableArray *titles = [NSMutableArray array];
    for (NSMenuItem *entry in [menu itemArray]) {
        [titles addObject:[entry isSeparatorItem] ? @"" : [entry title]];
    }
    return titles;
}

static void Choose(NSStatusItem *item, NSString *title)
{
    Titles(item);
    NSMenuItem *entry = (NSMenuItem *)[[item menu] itemWithTitle:title];
    [NSApp sendAction:[entry action] to:[entry target] from:entry];
}

/* The presenter's colors, read from the bundle (1 is normal urgency). */
@interface NSObject (GWPresenterColors)
+ (NSColor *)backgroundColorForUrgency:(NSInteger)urgency;
+ (NSColor *)textColorForRow:(NSUInteger)row;
@end

/* Perceived brightness, 0 to 1. */
static CGFloat Brightness(NSColor *color)
{
    NSColor *rgb = [color colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
    return 0.299 * [rgb redComponent] + 0.587 * [rgb greenComponent] + 0.114 * [rgb blueComponent];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    pid_t bus = StartBus();
    pid_t xvfb = bus != 0 ? MBTestXvfbStart() : 0;
    if (xvfb == 0 || system("command -v gdbus > /dev/null") != 0) {
        printf("SKIP: no dbus-daemon, Xvfb or gdbus\n");
        [pool release];
        return 0;
    }
    [NSApplication sharedApplication];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults removeObjectForKey:@"GWNotificationsDoNotDisturb"];
    NSBundle *bundle = [NSBundle bundleWithPath:[[[NSFileManager defaultManager] currentDirectoryPath] stringByAppendingPathComponent:@"../../StatusItems/Notifications/Notifications.bundle"]];
    id server = nil;
    NSStatusItem *item = nil;

    START_SET("the server")
        PASS([bundle load] && [bundle principalClass] != Nil, "Notifications.bundle loads");
        server = [[[bundle principalClass] alloc] init];
        item = [SBStatusBarItems([NSStatusBar systemStatusBar]) lastObject];
        PASS(item != nil && [[item button] image] != nil, "its item shows the bell");
        PASS([Call(@"GetServerInformation", @[]) rangeOfString:@"Gershwin Notifications"].location != NSNotFound,
             "it serves org.freedesktop.Notifications");
        PASS(([Titles(item) isEqual:@[ @"Do Not Disturb", @"Hide Automatically", @"", @"No Recent Notifications" ]]),
             "the menu before any notification");
    END_SET("the server")

    START_SET("a notification")
        NSString *reply = Notify(@"Build finished", @"All twelve tests passed");
        PASS([reply hasPrefix:@"(uint32 "], "Notify answers with an identifier");
        PASS(Wait(^BOOL { return Bubbles() == 1; }, 5), "its bubble shows");
        NSArray *titles = Titles(item);
        PASS([titles containsObject:@"Build finished"] && [[titles lastObject] isEqual:@"Clear History"],
             "and its summary is in the bell's menu, with Clear History");
        NSString *identifier = [[reply substringFromIndex:8] stringByTrimmingCharactersInSet:
                                   [NSCharacterSet characterSetWithCharactersInString:@",) \n"]];
        Call(@"CloseNotification", @[ identifier ]);
        PASS(Wait(^BOOL { return Bubbles() == 0; }, 5), "CloseNotification takes the bubble away");
        PASS([Titles(item) containsObject:@"Build finished"], "the history keeps it");
        NSString *longer = [@"" stringByPaddingToLength:60 withString:@"x" startingAtIndex:0];
        Notify(longer, @"");
        PASS(Wait(^BOOL { return [Titles(item) containsObject:
                                      [[longer substringToIndex:47] stringByAppendingString:@"..."]]; }, 5),
             "a long summary is cut in the menu");
        Wait(^BOOL { return Bubbles() == 1; }, 5);
    END_SET("a notification")

    START_SET("colors from the theme (S42)")
        Class presenter = [bundle classNamed:@"GWNotificationPresenter"];
        NSColor *background = [presenter backgroundColorForUrgency:1];
        PASS(Brightness(background) == Brightness([NSColor textBackgroundColor])
             && Brightness([presenter textColorForRow:0]) == Brightness([NSColor textColor]),
             "a banner is drawn in the theme's text colors");
        PASS(fabs(Brightness([presenter textColorForRow:2]) - Brightness(background)) > 0.3,
             "its dimmest line stays readable");
        /* A dark theme: the system colors change, the banner follows. */
        NSColorList *system = [NSColorList colorListNamed:@"System"];
        [system setColor:[NSColor colorWithCalibratedWhite:0.12 alpha:1.0] forKey:@"textBackgroundColor"];
        [system setColor:[NSColor colorWithCalibratedWhite:0.95 alpha:1.0] forKey:@"textColor"];
        /* What a theme's activation tells NSColor, which then reads the
           system list again. */
        [[NSNotificationCenter defaultCenter] postNotificationName:GSThemeDidActivateNotification
                                                            object:[GSTheme theme]];
        PASS(Brightness([presenter backgroundColorForUrgency:1]) < 0.3
             && Brightness([presenter textColorForRow:2]) > 0.6,
             "under a dark theme the banner is dark with light text");
    END_SET("colors from the theme (S42)")

    START_SET("Do Not Disturb")
        NSImage *bell = [[item button] image];
        Choose(item, @"Do Not Disturb");
        PASS([[item button] image] != bell && [[item button] image] != nil, "the bell is struck through");
        PASS([defaults boolForKey:@"GWNotificationsDoNotDisturb"], "and the choice is kept");
        Titles(item);
        PASS([[[item menu] itemWithTitle:@"Do Not Disturb"] state] == NSOnState, "the menu ticks it");
        NSUInteger before = Bubbles();
        Notify(@"Held back", @"");
        PASS(Wait(^BOOL { return [Titles(item) containsObject:@"Held back"]; }, 5)
             && Bubbles() == before, "a notification goes to the history without a bubble");
        Choose(item, @"Do Not Disturb");
        PASS([[item button] image] == bell && ![defaults boolForKey:@"GWNotificationsDoNotDisturb"],
             "off again: the plain bell");
        Choose(item, @"Clear History");
        PASS([Titles(item) containsObject:@"No Recent Notifications"], "Clear History empties the menu");
    END_SET("Do Not Disturb")

    START_SET("in German")
        MBTestUseLanguage(@"German", bundle);
        PASS(([Titles(item) isEqual:@[ @"Nicht stören", @"Automatisch ausblenden", @"",
                                       @"Keine neuen Mitteilungen" ]]),
             "the menu as the old extra says it");
    END_SET("in German")

    START_SET("a second server")
        id second = [[[bundle principalClass] alloc] init];
        NSStatusItem *secondItem = [SBStatusBarItems([NSStatusBar systemStatusBar]) lastObject];
        NSArray *titles = Titles(secondItem);
        PASS(secondItem != item && ([titles isEqual:@[ @"Mitteilungen werden nicht angezeigt",
                                                       @"Ein anderer Mitteilungsdienst ist bereits aktiv." ]]),
             "leaves the name to the first and says so, in German too (%s)",
             [[titles description] UTF8String]);
        MBTestUseLanguage(@"English", bundle);
        PASS([Call(@"GetServerInformation", @[]) rangeOfString:@"Gershwin"].location != NSNotFound,
             "the first still answers");
        [second release];
    END_SET("a second server")

    [server release];
    kill(bus, SIGTERM);
    MBTestXvfbStop(xvfb);
    [pool release];
    return 0;
}
