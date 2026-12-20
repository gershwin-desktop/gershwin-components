/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The freedesktop tray (PLAN "Status items" part 5): the pure parts of
   MBTrayModel (addresses, pixmaps, icon files, clicks, properties, the
   watcher's lists) headless, then MBTrayHost live on a private bus
   (dbus-daemon started here) against Tests/Clients/tray-client: the
   watcher and its properties and signals, an item shown as a status item
   with its icon, tool tip and menu, the clicks, a changed item, a Passive
   one, two of one program, the registration by object path, an item that
   goes with its program, and a host of another program's watcher that
   takes the name over when that one goes.  The live sets need a display
   for the toolkit (DISPLAY, else a private Xvfb) and dbus-daemon; without
   them they say SKIP. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MBTrayModel.h"
#import "MBTrayHost.h"
#import "MBDBus.h"
#import "StatusBarHost.h"
#import "MBTestXvfb.h"
#include <fcntl.h>
#include <limits.h>
#include <signal.h>
#include <stdlib.h>

#pragma mark - The pure parts

static NSArray *TestPixmap(int width, int height, NSUInteger bytes)
{
    return @[ @(width), @(height), [NSMutableData dataWithLength:bytes] ];
}

static void TestAddresses(void)
{
    START_SET("addresses and names")
    NSString *service = nil;
    NSString *path = nil;
    PASS(MBTrayParseAddress(@"org.kde.StatusNotifierItem-7-1", @":1.4", &service, &path)
         && [service isEqualToString:@"org.kde.StatusNotifierItem-7-1"]
         && [path isEqualToString:@"/StatusNotifierItem"],
         "a bus name alone serves at /StatusNotifierItem");
    PASS(MBTrayParseAddress(@"/org/ayatana/NotificationItem/x", @":1.4", &service, &path)
         && [service isEqualToString:@":1.4"]
         && [path isEqualToString:@"/org/ayatana/NotificationItem/x"],
         "an object path alone is the registering program's");
    PASS(MBTrayParseAddress(@":1.9/StatusNotifierItem", nil, &service, &path)
         && [service isEqualToString:@":1.9"] && [path isEqualToString:@"/StatusNotifierItem"],
         "name/path, as watchers list items");
    PASS(!MBTrayParseAddress(@"", @":1.4", &service, &path)
         && !MBTrayParseAddress(@"nodots", @":1.4", &service, &path)
         && !MBTrayParseAddress(@"a.b/", @":1.4", &service, &path)
         && !MBTrayParseAddress(@"/x", nil, &service, &path)
         && !MBTrayParseAddress((NSString *)@7, @":1.4", &service, &path),
         "nonsense is refused");
    PASS([MBTrayItemKey(@":1.9", @"/StatusNotifierItem") isEqualToString:@":1.9/StatusNotifierItem"],
         "the key is name and path");
    PASS([MBTrayAutosaveName(@" nm-applet ") isEqualToString:@"Tray nm-applet"]
         && [MBTrayAutosaveName(@"") isEqualToString:@"Tray item"]
         && [MBTrayAutosaveName(nil) isEqualToString:@"Tray item"],
         "autosave names keep tray items apart from Menu's own");
    END_SET("addresses and names")
}

static void TestPixmaps(void)
{
    START_SET("pixmaps")
    NSArray *three = @[ TestPixmap(16, 16, 16 * 16 * 4), TestPixmap(22, 22, 22 * 22 * 4),
                        TestPixmap(32, 32, 32 * 32 * 4) ];
    PASS(MBTrayPixmapIndex(three, 18) == 0, "the nearest size wins");
    PASS(MBTrayPixmapIndex(three, 19) == 1, "of two as near, the larger");
    PASS(MBTrayPixmapIndex(three, 64) == 2, "the largest for a large bar");
    NSArray *broken = @[ TestPixmap(16, 16, 10), TestPixmap(0, 0, 0), @"x", TestPixmap(22, 22, 22 * 22 * 4) ];
    PASS(MBTrayPixmapIndex(broken, 16) == 3, "pixmaps whose data does not fit are left out");
    PASS(MBTrayPixmapIndex(@[], 16) == NSNotFound && MBTrayPixmapIndex(nil, 16) == NSNotFound,
         "none, nothing");
    PASS(MBTrayPixmapIndex(@[ TestPixmap(2048, 2048, 2048 * 2048 * 4) ], 16) == NSNotFound,
         "a huge pixmap is no icon");

    unsigned char argb[8] = { 128, 255, 0, 10, 255, 1, 2, 3 };
    NSArray *two = @[ @2, @1, [NSData dataWithBytes:argb length:8] ];
    NSInteger width = 0;
    NSInteger height = 0;
    NSData *rgba = MBTrayPixmapRGBA(two, &width, &height);
    const unsigned char *p = [rgba bytes];
    PASS(width == 2 && height == 1 && [rgba length] == 8, "the size comes along");
    PASS(p != NULL && p[0] == 128 && p[1] == 0 && p[2] == 5 && p[3] == 128,
         "network byte order ARGB becomes premultiplied RGBA");
    PASS(p != NULL && p[4] == 1 && p[5] == 2 && p[6] == 3 && p[7] == 255,
         "an opaque pixel keeps its color");
    PASS(MBTrayPixmapRGBA(TestPixmap(2, 2, 15), &width, &height) == nil, "a short pixmap is refused");
    END_SET("pixmaps")
}

static void Touch(NSString *path)
{
    [[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                              withIntermediateDirectories:YES attributes:nil error:NULL];
    [[NSData data] writeToFile:path atomically:NO];
}

static void TestIconFiles(void)
{
    START_SET("icon files")
    NSString *base = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"t_Tray-%d", (int)getpid()]];
    NSString *icons = [base stringByAppendingPathComponent:@"share/icons"];
    NSString *own = [base stringByAppendingPathComponent:@"own"];
    Touch([icons stringByAppendingPathComponent:@"hicolor/16x16/apps/foo.png"]);
    Touch([icons stringByAppendingPathComponent:@"hicolor/24x24/apps/foo.png"]);
    Touch([icons stringByAppendingPathComponent:@"hicolor/scalable/apps/foo.svg"]);
    Touch([icons stringByAppendingPathComponent:@"Other/status/22/bar.png"]);
    Touch([icons stringByAppendingPathComponent:@"Another/22x22/status/foo.png"]);
    Touch([base stringByAppendingPathComponent:@"share/pixmaps/flat.png"]);
    Touch([own stringByAppendingPathComponent:@"hicolor/22x22@2/apps/mine.png"]);
    NSArray *roots = @[ own, icons ];
    NSString *found = MBTrayIconFile(@"foo", roots, 22);
    PASS([found hasSuffix:@"hicolor/24x24/apps/foo.png"], "hicolor first, the nearest size");
    PASS([MBTrayIconFile(@"foo", roots, 12) hasSuffix:@"hicolor/16x16/apps/foo.png"],
         "a smaller bar, the smaller size");
    PASS([MBTrayIconFile(@"bar", roots, 22) hasSuffix:@"Other/status/22/bar.png"],
         "other themes, folders by context first too");
    PASS([MBTrayIconFile(@"flat", roots, 22) hasSuffix:@"share/pixmaps/flat.png"],
         "the pixmaps folder last");
    PASS([MBTrayIconFile(@"mine", roots, 44) hasSuffix:@"22x22@2/apps/mine.png"],
         "the item's own theme folder, doubled sizes counted doubled");
    NSString *absolute = [icons stringByAppendingPathComponent:@"hicolor/16x16/apps/foo.png"];
    PASS([MBTrayIconFile(absolute, @[], 22) isEqualToString:absolute], "an absolute path as it is");
    PASS(MBTrayIconFile(@"none", roots, 22) == nil && MBTrayIconFile(@"", roots, 22) == nil
         && MBTrayIconFile(@"../foo", roots, 22) == nil
         && MBTrayIconFile([icons stringByAppendingPathComponent:@"hicolor/scalable/apps/foo.svg"],
                           @[], 22) == nil,
         "nothing for no icon, a path out of the themes or an SVG");
    NSArray *system = MBTrayIconRoots(own);
    PASS([system count] >= 2 && [system[0] isEqualToString:own]
         && [system containsObject:@"/usr/share/icons"],
         "the item's own folder, then the system's");
    [[NSFileManager defaultManager] removeItemAtPath:base error:NULL];
    END_SET("icon files")
}

static void TestClicks(void)
{
    START_SET("clicks")
    PASS(MBTrayClickAction(MBTrayButtonLeft, YES, NO) == MBTrayActionOpenMenu
         && MBTrayClickAction(MBTrayButtonRight, YES, NO) == MBTrayActionOpenMenu
         && MBTrayClickAction(MBTrayButtonLeft, YES, YES) == MBTrayActionOpenMenu,
         "an item with a menu opens it with either button");
    PASS(MBTrayClickAction(MBTrayButtonLeft, NO, NO) == MBTrayActionActivate
         && MBTrayClickAction(MBTrayButtonRight, NO, NO) == MBTrayActionContextMenu,
         "without one: left activates, right asks for the context menu");
    PASS(MBTrayClickAction(MBTrayButtonLeft, NO, YES) == MBTrayActionContextMenu,
         "an item that is only a menu asks for it on the left button");
    PASS(MBTrayClickAction(MBTrayButtonMiddle, YES, NO) == MBTrayActionSecondaryActivate
         && MBTrayClickAction(MBTrayButtonMiddle, NO, YES) == MBTrayActionSecondaryActivate,
         "the middle button is the secondary activation");
    END_SET("clicks")
}

static void TestProperties(void)
{
    START_SET("properties")
    MBTrayItemState *empty = [MBTrayItemState stateWithProperties:nil];
    PASS([empty.identifier isEqualToString:@""] && [empty.status isEqualToString:@"Active"]
         && empty.shown && empty.menuPath == nil && !empty.itemIsMenu
         && [empty.iconPixmaps count] == 0,
         "nothing said: an active item without menu or icon");
    NSArray *pixmaps = @[ TestPixmap(16, 16, 1024) ];
    MBTrayItemState *full = [MBTrayItemState stateWithProperties:@{
        @"Id": @"app", @"Title": @"App", @"Status": @"Passive", @"IconName": @"app-icon",
        @"IconPixmap": pixmaps, @"Menu": @"/MenuBar", @"ItemIsMenu": @YES,
        @"IconThemePath": @"/opt/app/icons",
        @"ToolTip": @[ @"", @[], @"Tip", @"More text" ] }];
    PASS([full.identifier isEqualToString:@"app"] && [full.title isEqualToString:@"App"]
         && [full.iconName isEqualToString:@"app-icon"] && [full.iconPixmaps isEqual:pixmaps]
         && [full.menuPath isEqualToString:@"/MenuBar"] && full.itemIsMenu
         && [full.iconThemePath isEqualToString:@"/opt/app/icons"],
         "every property read");
    PASS(!full.shown, "a Passive item is not shown");
    PASS([full.toolTip isEqualToString:@"Tip\nMore text"], "the tool tip's title and text");
    MBTrayItemState *odd = [MBTrayItemState stateWithProperties:@{
        @"Title": @"Only title", @"Status": @"Sleeping", @"Menu": @"/NO_DBUSMENU",
        @"IconPixmap": @"none", @"ToolTip": @"wrong", @"Id": @7 }];
    PASS([odd.status isEqualToString:@"Active"] && odd.menuPath == nil
         && [odd.iconPixmaps count] == 0 && [odd.toolTip isEqualToString:@"Only title"]
         && [odd.identifier isEqualToString:@""],
         "unknown values: active, no menu, the title as tool tip");
    PASS([MBTrayItemState stateWithProperties:@{ @"Menu": @"/" }].menuPath == nil,
         "the root path is no menu");
    MBTrayItemState *attention = [MBTrayItemState stateWithProperties:@{
        @"Status": @"NeedsAttention", @"IconName": @"calm", @"AttentionIconName": @"alarm" }];
    MBTrayItemState *noAttentionIcon = [MBTrayItemState stateWithProperties:@{
        @"Status": @"NeedsAttention", @"IconName": @"calm" }];
    PASS(attention.shown && [[attention shownIconName] isEqualToString:@"alarm"]
         && [[noAttentionIcon shownIconName] isEqualToString:@"calm"]
         && [[full shownIconName] isEqualToString:@"app-icon"],
         "NeedsAttention shows the attention icon when there is one");
    END_SET("properties")
}

static void TestWatcherList(void)
{
    START_SET("the watcher's lists")
    MBTrayWatcherList *list = [[MBTrayWatcherList new] autorelease];
    PASS([list addItem:@"org.a-1/StatusNotifierItem" owner:@":1.5"]
         && [list addItem:@":1.6/org/ayatana/x" owner:@":1.6"]
         && ![list addItem:@"org.a-1/StatusNotifierItem" owner:@":1.5"]
         && ![list addItem:@"" owner:@":1.5"],
         "items once each");
    PASS([[list items] isEqual:(@[ @"org.a-1/StatusNotifierItem", @":1.6/org/ayatana/x" ])]
         && [[list ownerOfItem:@":1.6/org/ayatana/x"] isEqualToString:@":1.6"],
         "in registration order, with their programs");
    PASS([[list removeItemsOfName:@":1.5"] isEqual:(@[ @"org.a-1/StatusNotifierItem" ])],
         "a program that leaves takes its items");
    PASS([list addItem:@"org.b-2/StatusNotifierItem" owner:@":1.7"]
         && [[list removeItemsOfName:@"org.b-2"] isEqual:(@[ @"org.b-2/StatusNotifierItem" ])],
         "an item goes with its own bus name too");
    PASS([[list removeItemsOfName:@":1.99"] count] == 0, "another program's leaving changes nothing");
    PASS(![list hasHosts] && [list addHost:@"org.kde.StatusNotifierHost-1" owner:@":1.8"]
         && ![list addHost:@"org.kde.StatusNotifierHost-1" owner:@":1.8"] && [list hasHosts],
         "hosts once each");
    PASS([list removeHostsOfName:@":1.8"] == 1 && ![list hasHosts], "a host goes with its program");
    END_SET("the watcher's lists")
}

#pragma mark - Live

@interface Client : NSObject
@property (nonatomic, retain) NSTask *task;
@property (nonatomic, assign) int fd;
@property (nonatomic, retain) NSMutableString *output;
@end

@implementation Client
- (void)drain
{
    char buffer[4096];
    ssize_t n;
    while ((n = read(self.fd, buffer, sizeof(buffer))) > 0) {
        [self.output appendString:[[[NSString alloc] initWithBytes:buffer length:(NSUInteger)n
                                                          encoding:NSUTF8StringEncoding]
                                      autorelease]];
    }
}
- (BOOL)said:(NSString *)prefix
{
    [self drain];
    for (NSString *line in [self.output componentsSeparatedByString:@"\n"]) {
        if ([line hasPrefix:prefix]) {
            return YES;
        }
    }
    return NO;
}
- (NSString *)service
{
    [self drain];
    for (NSString *line in [self.output componentsSeparatedByString:@"\n"]) {
        if ([line hasPrefix:@"service "]) {
            return [line substringFromIndex:8];
        }
    }
    return nil;
}
@end

static NSString *clientPath;
static NSMutableArray *clients;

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

static Client *Start(NSArray *arguments)
{
    Client *client = [[Client new] autorelease];
    client.output = [NSMutableString string];
    NSPipe *pipe = [NSPipe pipe];
    NSTask *task = [[NSTask new] autorelease];
    [task setLaunchPath:clientPath];
    [task setArguments:arguments];
    /* NSProcessInfo keeps the environment of the start, before the
       private bus was set. */
    NSMutableDictionary *environment
        = [[[[NSProcessInfo processInfo] environment] mutableCopy] autorelease];
    environment[@"DBUS_SESSION_BUS_ADDRESS"]
        = [NSString stringWithUTF8String:getenv("DBUS_SESSION_BUS_ADDRESS")];
    [task setEnvironment:environment];
    [task setStandardOutput:pipe];
    client.task = task;
    client.fd = [[pipe fileHandleForReading] fileDescriptor];
    fcntl(client.fd, F_SETFL, fcntl(client.fd, F_GETFL) | O_NONBLOCK);
    [[pipe fileHandleForReading] retain];
    [task launch];
    [clients addObject:client];
    return client;
}

static void Stop(Client *client)
{
    if ([client.task isRunning]) {
        [client.task terminate];
        [client.task waitUntilExit];
    }
}

static pid_t StartBus(void)
{
    FILE *out = popen("dbus-daemon --session --fork --print-address=1 --print-pid=1 2>/dev/null",
                      "r");
    char address[512] = "";
    char pidText[32] = "";
    if (out == NULL || fgets(address, sizeof(address), out) == NULL
        || fgets(pidText, sizeof(pidText), out) == NULL) {
        if (out != NULL) {
            pclose(out);
        }
        return 0;
    }
    pclose(out);
    address[strcspn(address, "\n")] = '\0';
    setenv("DBUS_SESSION_BUS_ADDRESS", address, 1);
    return (pid_t)atoi(pidText);
}

/* What a call on bus answered (the first argument), waiting for it. */
static id Ask(MBDBus *bus, NSString *service, NSString *path, NSString *interface,
              NSString *method, NSString *signature, NSArray *arguments)
{
    __block id answer = nil;
    __block BOOL done = NO;
    [bus call:service path:path interface:interface method:method signature:signature
        arguments:arguments reply:^(MBDBusMessage *reply, NSString *error) {
            answer = [[reply.arguments firstObject] retain];
            done = YES;
        }];
    Wait(^BOOL { return done; }, 5);
    return [answer autorelease];
}

static id WatcherProperty(MBDBus *bus, NSString *name)
{
    return Ask(bus, @"org.kde.StatusNotifierWatcher", @"/StatusNotifierWatcher",
               @"org.freedesktop.DBus.Properties", @"Get", @"ss",
               @[ @"org.kde.StatusNotifierWatcher", name ]);
}

/* The status item of the tray item with this autosave name. */
static NSStatusItem *ItemNamed(MBTrayHost *host, NSString *name)
{
    for (NSStatusItem *item in [host statusItems]) {
        if ([[item autosaveName] isEqualToString:name]) {
            return item;
        }
    }
    return nil;
}

/* The color of an image's middle pixel: 'r', 'g', or '?'. */
static char MiddleColor(NSImage *image)
{
    NSBitmapImageRep *rep = nil;
    for (id candidate in [image representations]) {
        if ([candidate isKindOfClass:[NSBitmapImageRep class]]) {
            rep = candidate;
        }
    }
    NSColor *color = [rep colorAtX:[rep pixelsWide] / 2 y:[rep pixelsHigh] / 2];
    color = [color colorUsingColorSpaceName:NSDeviceRGBColorSpace];
    if ([color redComponent] > 0.9 && [color greenComponent] < 0.1) {
        return 'r';
    }
    if ([color greenComponent] > 0.9 && [color redComponent] < 0.1) {
        return 'g';
    }
    return '?';
}

static void TestLive(void)
{
    MBDBus *menuBus = [MBDBus sessionBus];
    MBDBus *other = [MBDBus sessionBus];
    [menuBus start];
    [other start];
    __block NSMutableArray *announced = [[NSMutableArray alloc] init];
    for (NSString *member in @[ @"StatusNotifierItemRegistered", @"StatusNotifierItemUnregistered",
                                @"StatusNotifierHostRegistered" ]) {
        [other addMatch:@{ @"interface": @"org.kde.StatusNotifierWatcher", @"member": member }
                handler:^(MBDBusMessage *signal) {
                    [announced addObject:[@[ member ] arrayByAddingObjectsFromArray:signal.arguments]];
                }];
    }
    MBTrayHost *host = [[MBTrayHost alloc] initWithBus:menuBus];

    START_SET("the watcher")
    [host start];
    PASS(Wait(^BOOL { return host.ownsWatcher; }, 5), "Menu provides the watcher");
    PASS([WatcherProperty(other, @"IsStatusNotifierHostRegistered") isEqual:@YES]
         && [WatcherProperty(other, @"ProtocolVersion") isEqual:@0]
         && [WatcherProperty(other, @"RegisteredStatusNotifierItems") isEqual:@[]],
         "its properties: a host (Menu), version 0, no items");
    NSDictionary *all = Ask(other, @"org.kde.StatusNotifierWatcher", @"/StatusNotifierWatcher",
                            @"org.freedesktop.DBus.Properties", @"GetAll", @"s",
                            @[ @"org.kde.StatusNotifierWatcher" ]);
    PASS([all count] == 3, "GetAll answers all three");
    PASS([Ask(other, @"org.kde.StatusNotifierWatcher", @"/StatusNotifierWatcher",
              @"org.freedesktop.DBus.Introspectable", @"Introspect", nil, nil)
             rangeOfString:@"RegisterStatusNotifierItem"].location != NSNotFound,
         "it describes itself");
    END_SET("the watcher")

    START_SET("an item")
    Client *client = Start(@[]);
    PASS(Wait(^BOOL { return [client said:@"registered"]; }, 5), "the item registers");
    NSString *key = [[client service] stringByAppendingString:@"/StatusNotifierItem"];
    PASS(Wait(^BOOL { return ItemNamed(host, @"Tray tray-client") != nil; }, 5),
         "it becomes a status item named after its Id");
    NSStatusItem *item = ItemNamed(host, @"Tray tray-client");
    PASS([[[item button] toolTip] isEqualToString:@"Tray Client Tip\nStand-in item"],
         "with the item's tool tip");
    NSImage *image = [[item button] image];
    CGFloat size = MAX(16.0, [[NSStatusBar systemStatusBar] thickness] - 4.0);
    PASS(image != nil && [image size].height == size && [[[item button] title] length] == 0,
         "its pixmap as the icon, the bar's icon size, no title");
    PASS(MiddleColor(image) == 'r', "the pixels as the program sent them");
    PASS([item length] == NSVariableStatusItemLength && [item isVisible], "shown");
    PASS(Wait(^BOOL {
             return [WatcherProperty(other, @"RegisteredStatusNotifierItems") isEqual:@[ key ]];
         }, 5),
         "the watcher lists it as name/path");
    PASS(Wait(^BOOL {
             return [announced containsObject:@[ @"StatusNotifierItemRegistered", key ]];
         }, 5),
         "and announces it");

    PASS(Wait(^BOOL { return [item menu] != nil; }, 5), "its menu becomes the status item's");
    NSArray *entries = [[item menu] itemArray];
    PASS([entries count] == 3 && [[entries[0] title] isEqualToString:@"Open Tray Client"]
         && [entries[1] isSeparatorItem] && [[entries[2] title] isEqualToString:@"More"]
         && [[[[entries[2] submenu] itemArray] valueForKey:@"title"] isEqual:@[ @"Inner" ]],
         "the menu the program serves over DBusMenu, submenus too");
    [[[item menu] delegate] menuWillOpen:[item menu]];
    PASS(Wait(^BOOL { return [client said:@"about-to-show 0"]; }, 5),
         "the program is told the menu opens");
    if ([entries count] > 0) {
        [[entries[0] target] performSelector:[entries[0] action] withObject:entries[0]];
    }
    PASS(Wait(^BOOL { return [client said:@"clicked 1"]; }, 5), "a chosen item reaches the program");
    [host click:item button:MBTrayButtonLeft x:5 y:22];
    [host click:item button:MBTrayButtonRight x:5 y:22];
    Wait(^BOOL { return NO; }, 0.3);
    PASS(![client said:@"activate"] && ![client said:@"context-menu"],
         "with a menu, the left and right buttons call nothing (the host opens it)");
    [host click:item button:MBTrayButtonMiddle x:7 y:22];
    PASS(Wait(^BOOL { return [client said:@"secondary-activate 7 22"]; }, 5),
         "the middle button is SecondaryActivate");
    [host scroll:item delta:-120 horizontal:NO];
    PASS(Wait(^BOOL { return [client said:@"scroll -120 vertical"]; }, 5), "the wheel scrolls");

    Stop(client);
    PASS(Wait(^BOOL { return ItemNamed(host, @"Tray tray-client") == nil; }, 5),
         "the item goes when its program ends");
    PASS(![SBStatusBarItems([NSStatusBar systemStatusBar]) containsObject:item],
         "its status item left the bar");
    PASS(Wait(^BOOL {
             return [announced containsObject:@[ @"StatusNotifierItemUnregistered", key ]]
                 && [WatcherProperty(other, @"RegisteredStatusNotifierItems") isEqual:@[]];
         }, 5),
         "the watcher announces it gone and lists it no more");
    END_SET("an item")

    START_SET("an item without a menu")
    Client *plain = Start(@[ @"--no-menu", @"--id", @"plain", @"--register-path" ]);
    PASS(Wait(^BOOL { return ItemNamed(host, @"Tray plain") != nil; }, 5),
         "an item registered by its object path shows");
    NSStatusItem *item = ItemNamed(host, @"Tray plain");
    [host click:item button:MBTrayButtonLeft x:3 y:22];
    PASS(Wait(^BOOL { return [plain said:@"activate 3 22"]; }, 5), "a left click activates it");
    [host click:item button:MBTrayButtonRight x:4 y:22];
    PASS(Wait(^BOOL { return [plain said:@"context-menu 4 22"]; }, 5),
         "a right click asks for its context menu");
    PASS([item menu] == nil, "it has no menu of Menu's");
    Stop(plain);
    Client *menuOnly = Start(@[ @"--no-menu", @"--item-is-menu", @"--id", @"menuonly" ]);
    PASS(Wait(^BOOL { return ItemNamed(host, @"Tray menuonly") != nil; }, 5), "ItemIsMenu shows");
    [host click:ItemNamed(host, @"Tray menuonly") button:MBTrayButtonLeft x:1 y:22];
    PASS(Wait(^BOOL { return [menuOnly said:@"context-menu 1 22"]; }, 5),
         "a left click on an item that is a menu asks for the menu");
    Stop(menuOnly);
    END_SET("an item without a menu")

    START_SET("changes")
    Client *passive = Start(@[ @"--status", @"Passive", @"--id", @"quiet", @"--change-after", @"700" ]);
    PASS(Wait(^BOOL { return ItemNamed(host, @"Tray quiet") != nil; }, 5), "a Passive item is read");
    NSStatusItem *item = ItemNamed(host, @"Tray quiet");
    PASS([item length] == 0 && SBStatusItemRequestedWidth(item) == 0, "but takes no room");
    PASS(Wait(^BOOL { return [passive said:@"changed"]; }, 5)
         && Wait(^BOOL { return [item length] == NSVariableStatusItemLength; }, 5),
         "NewStatus NeedsAttention shows it");
    PASS(Wait(^BOOL { return MiddleColor([[item button] image]) == 'g'; }, 5),
         "NewIcon brings the new pixmap");
    Stop(passive);
    Client *one = Start(@[ @"--id", @"twin" ]);
    Client *two = Start(@[ @"--id", @"twin" ]);
    PASS(Wait(^BOOL {
             return ItemNamed(host, @"Tray twin") != nil && ItemNamed(host, @"Tray twin 2") != nil;
         }, 5),
         "two items of one Id get names of their own");
    Stop(one);
    Stop(two);
    Client *named = Start(@[ @"--icon-name", @"no-such-icon", @"--title", @"Named", @"--id", @"named" ]);
    PASS(Wait(^BOOL { return ItemNamed(host, @"Tray named") != nil; }, 5)
         && [[[ItemNamed(host, @"Tray named") button] title] isEqualToString:@"Named"]
         && [[ItemNamed(host, @"Tray named") button] image] == nil,
         "an icon that cannot be found: the title stands in");
    Stop(named);
    END_SET("changes")

    START_SET("a host of another watcher")
    MBDBus *secondBus = [MBDBus sessionBus];
    [secondBus start];
    MBTrayHost *second = [[MBTrayHost alloc] initWithBus:secondBus];
    Client *shared = Start(@[ @"--id", @"shared", @"--no-menu" ]);
    PASS(Wait(^BOOL { return [shared said:@"registered"]; }, 5), "an item at the first watcher");
    [second start];
    PASS(Wait(^BOOL { return [[second statusItems] count] == 1; }, 5) && !second.ownsWatcher,
         "a second host shows the first watcher's items");
    [host release];
    host = nil;
    [menuBus close];
    PASS(Wait(^BOOL { return second.ownsWatcher; }, 5), "it takes the watcher over when that goes");
    PASS([[second statusItems] count] == 1
         && Wait(^BOOL {
                return [[WatcherProperty(other, @"RegisteredStatusNotifierItems") lastObject]
                           hasPrefix:[shared service]];
            }, 5),
         "keeping the item, which it lists now");
    Stop(shared);
    PASS(Wait(^BOOL { return [[second statusItems] count] == 0; }, 5), "and drops it when it goes");
    [second release];
    [secondBus close];
    END_SET("a host of another watcher")
    [announced release];
    [other close];
}

int main(int argc, char **argv)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    TestAddresses();
    TestPixmaps();
    TestIconFiles();
    TestClicks();
    TestProperties();
    TestWatcherList();

    char resolved[PATH_MAX];
    NSString *tool = [NSString stringWithUTF8String:realpath(argv[0], resolved) ? resolved : argv[0]];
    NSString *unit = [[tool stringByDeletingLastPathComponent] stringByDeletingLastPathComponent];
    clientPath = [[[unit stringByAppendingPathComponent:@"../Clients/obj/tray-client"]
        stringByStandardizingPath] retain];
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:clientPath]) {
        system([[NSString stringWithFormat:@"gmake -s -C '%@/../Clients' >/dev/null", unit]
                   UTF8String]);
    }
    pid_t xvfb = getenv("DISPLAY") != NULL && getenv("DISPLAY")[0] != '\0' ? 0 : MBTestXvfbStart();
    pid_t bus = StartBus();
    BOOL display = getenv("DISPLAY") != NULL && getenv("DISPLAY")[0] != '\0';
    if (!display || bus == 0 || ![[NSFileManager defaultManager] isExecutableFileAtPath:clientPath]) {
        printf("SKIP: the live sets need a display, dbus-daemon and tray-client\n");
    } else {
        [NSApplication sharedApplication];
        [[NSUserDefaults standardUserDefaults]
            removePersistentDomainForName:[[NSProcessInfo processInfo] processName]];
        clients = [[NSMutableArray alloc] init];
        TestLive();
        for (Client *client in clients) {
            Stop(client);
        }
        [[NSUserDefaults standardUserDefaults]
            removePersistentDomainForName:[[NSProcessInfo processInfo] processName]];
    }
    if (bus != 0) {
        kill(bus, SIGTERM);
    }
    if (xvfb != 0) {
        MBTestXvfbStop(xvfb);
    }
    [pool release];
    return 0;
}
