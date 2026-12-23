/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The D-Bus module and the DBusMenu source live, on a private bus
   (dbus-daemon started here) and a private Xvfb, against
   Tests/Clients/dbusmenu-client in each mode the A/B scenarios use:
   default, children on AboutToShow, late export after 600 and 3000 ms
   (and of the window in front, R1), layout update, no Quit, properties only; and the wrapper's own rules:
   calls served while a reply is pending, unknown methods answered at once,
   the 2 s bound, wrong argument types.  With MB_DBUS_TREES=DIR each
   mode's menus are written there as the inspector describes them, after
   the application menu rules (for the comparison with the old Menu). */

#import "MBTestBus.h"
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MBDBus.h"
#import "MBDBusMenuSource.h"
#import "MBMenuNode.h"
#import "MBNormalizeMenu.h"
#import "MBTestXvfb.h"
#include <fcntl.h>
#include <limits.h>
#include <signal.h>
#include <stdlib.h>

#pragma mark - Helpers

@interface Collector : NSObject <MBDBusMenuSourceDelegate>
@property (nonatomic, retain) NSMutableArray *events;
@end

@implementation Collector
- (void)dbusMenuSource:(MBDBusMenuSource *)source didReceive:(MBDBusMenuEvent *)event
{
    [self.events addObject:event];
}
@end

/* A running dbusmenu-client and what it printed so far. */
@interface Client : NSObject
@property (nonatomic, retain) NSTask *task;
@property (nonatomic, assign) int fd;
@property (nonatomic, retain) NSMutableString *output;
@property (nonatomic, assign) unsigned long window;
/* Events before this index belong to earlier clients: X reuses a gone
   client's window ids. */
@property (nonatomic, assign) NSUInteger since;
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
- (BOOL)said:(NSString *)line
{
    [self drain];
    return [[self.output componentsSeparatedByString:@"\n"] containsObject:line];
}
@end

static NSMutableArray *clients;
static Collector *collector;
static NSString *clientPath;

static BOOL Wait(BOOL (^condition)(void), NSTimeInterval seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (!condition()) {
        if ([end timeIntervalSinceNow] < 0) {
            return NO;
        }
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
        for (Client *client in clients) {
            [client drain];
        }
    }
    return YES;
}

static Client *Start(NSArray *arguments)
{
    Client *client = [[Client new] autorelease];
    client.output = [NSMutableString string];
    client.since = [collector.events count];
    NSPipe *pipe = [NSPipe pipe];
    NSTask *task = [[NSTask new] autorelease];
    [task setLaunchPath:clientPath];
    [task setArguments:arguments];
    /* NSProcessInfo keeps the environment of the start, before the private
       display and bus were set, so pass both explicitly. */
    NSMutableDictionary *environment
        = [[[[NSProcessInfo processInfo] environment] mutableCopy] autorelease];
    environment[@"DISPLAY"] = [NSString stringWithUTF8String:getenv("DISPLAY")];
    environment[@"DBUS_SESSION_BUS_ADDRESS"]
        = [NSString stringWithUTF8String:getenv("DBUS_SESSION_BUS_ADDRESS")];
    [task setEnvironment:environment];
    [task setStandardOutput:pipe];
    client.task = task;
    client.fd = [[pipe fileHandleForReading] fileDescriptor];
    fcntl(client.fd, F_SETFL, fcntl(client.fd, F_GETFL) | O_NONBLOCK);
    /* The read end must stay open as long as the client. */
    [[pipe fileHandleForReading] retain];
    [task launch];
    [clients addObject:client];
    Wait(^BOOL {
        [client drain];
        return [client.output rangeOfString:@"ready\n"].location != NSNotFound;
    }, 10);
    NSScanner *scanner = [NSScanner scannerWithString:client.output];
    long long window = 0;
    if ([scanner scanString:@"window" intoString:NULL] && [scanner scanLongLong:&window]) {
        client.window = (unsigned long)window;
    }
    return client;
}

static void Stop(Client *client)
{
    if ([client.task isRunning]) {
        [client.task terminate];
        [client.task waitUntilExit];
    }
}

/* The newest menu event of the client's window, nil when there is none. */
static MBDBusMenuEvent *MenuOf(Client *client)
{
    NSArray *events = collector.events;
    for (NSUInteger i = [events count]; i > client.since; i--) {
        MBDBusMenuEvent *event = events[i - 1];
        if (event.kind == MBDBusMenuEventMenu && event.window == client.window) {
            return event;
        }
    }
    return nil;
}

static BOOL HasEvent(MBDBusMenuEventKind kind, unsigned long window)
{
    for (MBDBusMenuEvent *event in collector.events) {
        if (event.kind == kind && (window == 0 || event.window == window)) {
            return YES;
        }
    }
    return NO;
}

static MBMenuNode *Child(MBMenuNode *node, NSString *title)
{
    for (MBMenuNode *child in node.children) {
        if ([child.title isEqualToString:title]) {
            return child;
        }
    }
    return nil;
}

/* Titles, one level deep: "File(New,Open,-,Quit)". */
static NSString *Outline(MBMenuNode *root)
{
    NSMutableArray *menus = [NSMutableArray array];
    for (MBMenuNode *menu in root.children) {
        NSMutableArray *items = [NSMutableArray array];
        for (MBMenuNode *item in menu.children) {
            [items addObject:[item isSeparator] ? @"-" : item.title];
        }
        [menus addObject:[NSString stringWithFormat:@"%@(%@)", menu.title,
                                                    [items componentsJoinedByString:@","]]];
    }
    return [menus componentsJoinedByString:@" "];
}

/* The inspector's description of a node (MenuInspector's keys). */
static NSDictionary *Described(MBMenuNode *node)
{
    if ([node isSeparator]) {
        return @{ @"separator": @YES };
    }
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[@"title"] = node.title;
    d[@"enabled"] = @(node.enabled);
    if ([node.keyEquivalent length] > 0) {
        d[@"key"] = node.keyEquivalent;
        NSMutableArray *names = [NSMutableArray array];
        NSUInteger mask = node.modifiers;
        if (mask & NSControlKeyMask) {
            [names addObject:@"control"];
        }
        if (mask & NSAlternateKeyMask) {
            [names addObject:@"alternate"];
        }
        if (mask & NSShiftKeyMask) {
            [names addObject:@"shift"];
        }
        if (mask & NSCommandKeyMask) {
            [names addObject:@"command"];
        }
        d[@"modifiers"] = names;
    }
    if (node.state == MBMenuStateOn) {
        d[@"state"] = @"on";
    } else if (node.state == MBMenuStateMixed) {
        d[@"state"] = @"mixed";
    }
    if (node.children != nil) {
        NSMutableArray *items = [NSMutableArray array];
        for (MBMenuNode *child in node.children) {
            [items addObject:Described(child)];
        }
        d[@"submenu"] = @{ @"title": node.submenuTitle ?: node.title, @"items": items };
    }
    return d;
}

static void Dump(NSString *mode, MBMenuNode *root)
{
    const char *dir = getenv("MB_DBUS_TREES");
    if (dir == NULL || root == nil) {
        return;
    }
    /* The program's name as the old Menu gives this stand-in. */
    MBMenuNode *named = MBNormalizeProgramMenu([root nodeWithTitle:@"Dbusmenu Client"]);
    NSMutableArray *items = [NSMutableArray array];
    for (MBMenuNode *menu in named.children) {
        [items addObject:Described(menu)];
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:items
                                                   options:NSJSONWritingPrettyPrinted error:NULL];
    [data writeToFile:[NSString stringWithFormat:@"%s/%@.json", dir, mode] atomically:YES];
}

/* Runs the client with arguments and waits for its menus (seconds). */
static MBDBusMenuEvent *MenusOfClient(Client *client, NSTimeInterval seconds)
{
    Wait(^BOOL {
        return MenuOf(client) != nil;
    }, seconds);
    return MenuOf(client);
}

static int IgnoreXErrors(Display *display, XErrorEvent *error)
{
    return 0;
}

static pid_t StartBus(void)
{
    FILE *out = popen(MB_TEST_BUS_COMMAND, "r");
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

#pragma mark - The wrapper

static void TestWrapper(void)
{
    START_SET("the wrapper")
        MBDBus *a = [MBDBus sessionBus];
        MBDBus *b = [MBDBus sessionBus];
        [a start];
        [b start];
        PASS(a != nil && b != nil && [a.uniqueName hasPrefix:@":"], "two connections");
        __block int pings = 0;
        [a exportPath:@"/t" handler:^BOOL(MBDBusMessage *call) {
            if ([call.member isEqualToString:@"Ping"]) {
                pings++;
                [call reply:@"s" arguments:@[ @"pong" ]];
                return YES;
            }
            return NO;
        }];
        [b exportPath:@"/t" handler:^BOOL(MBDBusMessage *call) {
            if ([call.member isEqualToString:@"Echo"]) {
                [call reply:@"a{sv}(is)ay" arguments:call.arguments];
                return YES;
            }
            if ([call.member isEqualToString:@"CallBack"]) {
                /* B asks A before it answers A: neither may wait for the
                   other (Q139). */
                [b call:a.uniqueName path:@"/t" interface:@"t.T" method:@"Ping" signature:nil
                    arguments:nil reply:^(MBDBusMessage *reply, NSString *error) {
                        [call reply:@"s" arguments:@[ [reply.arguments firstObject] ?: @"none" ]];
                    }];
                return YES;
            }
            /* Never answered: the caller's bound ends the wait. */
            return [call.member isEqualToString:@"Never"];
        }];
        __block MBDBusMessage *echo = nil;
        NSDictionary *dict = @{ @"label": @"x", @"enabled": @YES };
        NSData *bytes = [@"png" dataUsingEncoding:NSUTF8StringEncoding];
        [a call:b.uniqueName path:@"/t" interface:@"t.T" method:@"Echo" signature:@"a{sv}(is)ay"
            arguments:@[ dict, @[ @7, @"seven" ], bytes ]
            reply:^(MBDBusMessage *reply, NSString *error) {
                echo = [reply retain];
            }];
        PASS(Wait(^BOOL { return echo != nil; }, 5), "a call is answered");
        PASS([echo.arguments count] == 3 && [echo.arguments[0] isEqual:dict]
             && [echo.arguments[1] isEqual:(@[ @7, @"seven" ])]
             && [echo.arguments[2] isEqual:bytes],
             "dictionaries, structs, variants and bytes both ways");

        __block NSString *answer = nil;
        [a call:b.uniqueName path:@"/t" interface:@"t.T" method:@"CallBack" signature:nil
            arguments:nil reply:^(MBDBusMessage *reply, NSString *error) {
                answer = [[reply.arguments firstObject] retain];
            }];
        PASS(Wait(^BOOL { return answer != nil; }, 5) && [answer isEqual:@"pong"] && pings == 1,
             "a call is served while a reply is pending (Q139)");

        __block NSString *unknown = nil;
        NSDate *asked = [NSDate date];
        [a call:b.uniqueName path:@"/t" interface:@"t.T" method:@"Nothing" signature:nil
            arguments:nil reply:^(MBDBusMessage *reply, NSString *error) {
                unknown = [error retain];
            }];
        PASS(Wait(^BOOL { return unknown != nil; }, 5)
             && [unknown isEqual:@"org.freedesktop.DBus.Error.UnknownMethod"]
             && -[asked timeIntervalSinceNow] < 1, "an unknown method is answered at once (Q144)");

        __block NSString *timedOut = nil;
        asked = [NSDate date];
        [a call:b.uniqueName path:@"/t" interface:@"t.T" method:@"Never" signature:nil
            arguments:nil reply:^(MBDBusMessage *reply, NSString *error) {
                timedOut = [error retain];
            }];
        PASS(Wait(^BOOL { return timedOut != nil; }, 6) && -[asked timeIntervalSinceNow] > 1.5
             && -[asked timeIntervalSinceNow] < 4, "a call not answered ends after 2 s");

        __block NSString *invalid = nil;
        __block BOOL inside = YES;
        [a call:b.uniqueName path:@"/t" interface:@"t.T" method:@"Echo" signature:@"i"
            arguments:@[ @"not a number" ] reply:^(MBDBusMessage *reply, NSString *error) {
                invalid = [error retain];
                PASS(!inside, "a failed call is answered from the run loop, not inside the call");
            }];
        inside = NO;
        PASS(Wait(^BOOL { return invalid != nil; }, 2)
             && [invalid isEqual:@"org.freedesktop.DBus.Error.InvalidArgs"],
             "an argument of the wrong type fails the call (Q165)");
        [a close];
        [b close];
    END_SET("the wrapper")
}

#pragma mark - The source

int main(int argc, char **argv)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    char resolved[PATH_MAX];
    NSString *tool = [NSString stringWithUTF8String:realpath(argv[0], resolved) ? resolved : argv[0]];
    NSString *unit = [[tool stringByDeletingLastPathComponent] stringByDeletingLastPathComponent];
    clientPath = [[unit stringByAppendingPathComponent:@"../Clients/obj/dbusmenu-client"]
                     stringByStandardizingPath];
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:clientPath]) {
        system([[NSString stringWithFormat:@"gmake -s -C '%@/../Clients' >/dev/null", unit]
                   UTF8String]);
    }
    pid_t xvfb = MBTestXvfbStart();
    pid_t bus = StartBus();
    clients = [[NSMutableArray alloc] init];
    collector = [Collector new];
    collector.events = [NSMutableArray array];
    BOOL ready = xvfb != 0 && bus != 0
        && [[NSFileManager defaultManager] isExecutableFileAtPath:clientPath];
    PASS(ready, "a private Xvfb, a private bus and dbusmenu-client");
    if (!ready) {
        MBTestXvfbStop(xvfb);
        if (bus != 0) {
            kill(bus, SIGTERM);
        }
        return 1;
    }

    TestWrapper();

    Display *display = XOpenDisplay(NULL);
    /* As on Menu's X thread, a window that went away is no reason to exit. */
    XSetErrorHandler(IgnoreXErrors);
    MBDBus *menuBus = [MBDBus sessionBus];
    MBDBus *other = [MBDBus sessionBus];
    [menuBus start];
    [other start];
    MBDBusMenuSource *source = [[MBDBusMenuSource alloc] initWithBus:menuBus];
    source.delegate = collector;
    /* The test's own connection stands for the X thread. */
    source.xCommand = ^(void (^command)(Display *)) {
        command(display);
    };
    [source start];

    START_SET("the registrar")
        PASS(Wait(^BOOL { return source.ownsRegistrar; }, 5), "Menu owns the registrar name");
        __block NSString *xml = nil;
        [other call:MBDBusMenuRegistrarName path:@"/com/canonical/AppMenu/Registrar"
            interface:@"org.freedesktop.DBus.Introspectable" method:@"Introspect" signature:nil
            arguments:nil reply:^(MBDBusMessage *reply, NSString *error) {
                xml = [[reply.arguments firstObject] retain];
            }];
        PASS(Wait(^BOOL { return xml != nil; }, 5)
             && [xml rangeOfString:@"RegisterWindow"].location != NSNotFound, "Introspect");
        __block NSArray *none = nil;
        [other call:MBDBusMenuRegistrarName path:@"/com/canonical/AppMenu/Registrar"
            interface:@"com.canonical.AppMenu.Registrar" method:@"GetMenuForWindow"
            signature:@"u" arguments:@[ @12345 ] reply:^(MBDBusMessage *reply, NSString *error) {
                none = [reply.arguments retain];
            }];
        PASS(Wait(^BOOL { return none != nil; }, 5) && [none isEqual:(@[ @"", @"/" ])],
             "GetMenuForWindow of an unknown window");
        Atom type;
        int format;
        unsigned long count = 0, after;
        unsigned char *data = NULL;
        XGetWindowProperty(display, DefaultRootWindow(display),
                           XInternAtom(display, "_KDE_GLOBAL_MENU_AVAILABLE", False), 0, 1, False,
                           AnyPropertyType, &type, &format, &count, &after, &data);
        PASS(count == 1, "global menus announced on the root window (Q138)");
        if (data != NULL) {
            XFree(data);
        }
    END_SET("the registrar")

    START_SET("a submenu that opens (Q168)")
        Client *client = Start(@[ @"--fill-on-opened" ]);
        MBDBusMenuEvent *event = MenusOfClient(client, 10);
        MBMenuNode *view = Child(event.menu, @"View");
        [source openSubmenu:view forWindow:client.window];
        PASS_EQUAL(Outline(MenuOf(client).menu), @"File(New,Open,-,Quit) Edit(Cut,Copy,Paste) "
                                                  @"View(Zoom In,Zoom Out,Page)",
                   "what the program fills in then is there at once");
        PASS([client said:@"about-to-show 3"] && [client said:@"event 3 opened"],
             "told in both ways");
        [source closeSubmenu:view forWindow:client.window];
        PASS(Wait(^BOOL { return [client said:@"event 1003 closed"]; }, 5),
             "and of the closing, by the id it has by then");
        [source openSubmenu:view forWindow:client.window];
        MBMenuNode *filled = Child(MenuOf(client).menu, @"View");
        PASS([filled.children count] == 4, "filled at each opening");
        [source activate:[filled.children lastObject] forWindow:client.window timestamp:0];
        PASS(Wait(^BOOL { return [client said:@"activated 1501"]; }, 5),
             "of two items with one title the chosen one runs");

        kill([client.task processIdentifier], SIGSTOP);
        NSUInteger count = [collector.events count];
        NSDate *start = [NSDate date];
        [source openSubmenu:view forWindow:client.window];
        NSTimeInterval waited = -[start timeIntervalSinceNow];
        PASS(waited > 0.4 && waited < 0.8, "a stopped program holds it up shortly (%.2f s)",
             waited);
        start = [NSDate date];
        [source openSubmenu:view forWindow:client.window];
        PASS(-[start timeIntervalSinceNow] < 0.1, "and only once");
        PASS([collector.events count] == count, "its menus stay as they were");
        kill([client.task processIdentifier], SIGCONT);
        Wait(^BOOL { return [collector.events count] > count; }, 5);
        [source openSubmenu:view forWindow:client.window];
        PASS([Child(MenuOf(client).menu, @"View").children count] >= 6,
             "running again, it is asked as before");
        Stop(client);
        PASS(Wait(^BOOL { return HasEvent(MBDBusMenuEventUnregister, client.window); }, 5),
             "it unregisters");
        [collector.events removeAllObjects];

        client = Start(@[ @"--children-on-about-to-show" ]);
        event = MenusOfClient(client, 10);
        start = [NSDate date];
        [source openSubmenu:Child(event.menu, @"Edit") forWindow:client.window];
        PASS([Child(MenuOf(client).menu, @"Edit").children count] == 3
             && -[start timeIntervalSinceNow] < 0.4,
             "a program that says nothing changed is read all the same");
        Stop(client);
        Wait(^BOOL { return HasEvent(MBDBusMenuEventUnregister, client.window); }, 5);
        [collector.events removeAllObjects];
    END_SET("a submenu that opens (Q168)")

    START_SET("default")
        Client *client = Start(@[]);
        MBDBusMenuEvent *event = MenusOfClient(client, 10);
        PASS(event != nil, "the menus arrive without being asked");
        PASS_EQUAL(Outline(event.menu), @"File(New,Open,-,Quit) Edit(Cut,Copy,Paste) "
                                         @"View(Zoom In,Zoom Out)", "the whole tree");
        MBMenuNode *quit = Child(Child(event.menu, @"File"), @"Quit");
        PASS([quit.keyEquivalent isEqual:@"q"] && quit.modifiers == NSCommandKeyMask,
             "Control-Q is shown as Command-Q");
        PASS([event.client hasPrefix:@":"] && event.pid == [client.task processIdentifier],
             "the client is the unique name, the pid the program's");
        Dump(@"default", event.menu);
        __block NSArray *found = nil;
        [other call:MBDBusMenuRegistrarName path:@"/com/canonical/AppMenu/Registrar"
            interface:@"com.canonical.AppMenu.Registrar" method:@"GetMenuForWindow"
            signature:@"u" arguments:@[ @(client.window) ]
            reply:^(MBDBusMessage *reply, NSString *error) {
                found = [reply.arguments retain];
            }];
        PASS(Wait(^BOOL { return found != nil; }, 5) && [found[0] isEqual:event.client],
             "GetMenuForWindow names the program");

        MBMenuNode *open = Child(Child(event.menu, @"File"), @"Open");
        [source activate:open forWindow:client.window timestamp:1234];
        PASS(Wait(^BOOL { return [client said:@"activated 11"]; }, 5), "Event clicked arrives");
        NSMutableDictionary *token = [[open.token mutableCopy] autorelease];
        token[@"id"] = @99;
        MBMenuNode *stale = [[[MBMenuNode alloc] initWithTitle:@"Open" role:MBMenuRoleItem
                                                 keyEquivalent:nil modifiers:0 enabled:YES
                                                         state:MBMenuStateOff children:nil
                                                         token:token] autorelease];
        [source activate:stale forWindow:client.window timestamp:0];
        PASS(Wait(^BOOL { return [[client.output componentsSeparatedByString:@"activated 11"]
                                      count] == 3; }, 5),
             "an item with an old id is found by its titles (Q162)");

        [source aboutToShow:Child(event.menu, @"Edit") forWindow:client.window];
        PASS(Wait(^BOOL { return [client said:@"about-to-show 2"]; }, 5),
             "AboutToShow before a submenu opens");

        NSUInteger before = [collector.events count];
        Stop(client);
        PASS(Wait(^BOOL { return HasEvent(MBDBusMenuEventUnregister, client.window); }, 5),
             "a program that ends unregisters its window");
        PASS(Wait(^BOOL {
            for (NSUInteger i = before; i < [collector.events count]; i++) {
                if (((MBDBusMenuEvent *)collector.events[i]).kind == MBDBusMenuEventClientGone) {
                    return NO;
                }
            }
            return YES;
        }, 0.3), "nothing left to forget after it unregistered");
    END_SET("default")

    START_SET("a program that dies (Q161)")
        Client *client = Start(@[]);
        MBDBusMenuEvent *event = MenusOfClient(client, 10);
        kill([client.task processIdentifier], SIGKILL);
        [client.task waitUntilExit];
        PASS(event != nil && Wait(^BOOL {
            for (MBDBusMenuEvent *each in collector.events) {
                if (each.kind == MBDBusMenuEventClientGone && [each.client isEqual:event.client]) {
                    return YES;
                }
            }
            return NO;
        }, 5), "its registrations go when it leaves the bus");
    END_SET("a program that dies (Q161)")

    START_SET("children on AboutToShow (Q156)")
        Client *client = Start(@[ @"--children-on-about-to-show" ]);
        MBDBusMenuEvent *event = MenusOfClient(client, 10);
        PASS_EQUAL(Outline(event.menu), @"File(New,Open,-,Quit) Edit(Cut,Copy,Paste) "
                                         @"View(Zoom In,Zoom Out)", "the submenus are filled");
        PASS([client said:@"about-to-show 1"] && [client said:@"about-to-show 2"]
             && [client said:@"about-to-show 3"], "AboutToShow for items 1, 2 and 3");
        Dump(@"children", event.menu);
        Stop(client);
    END_SET("children on AboutToShow (Q156)")

    START_SET("layout update (Q153, Q158)")
        Client *client = Start(@[ @"--layout-update-after", @"1" ]);
        MBDBusMenuEvent *first = MenusOfClient(client, 10);
        Dump(@"layout-before", first.menu);
        PASS(Wait(^BOOL {
            return Child(Child(MenuOf(client).menu, @"File"), @"Open Changed") != nil;
        }, 10), "the changed label arrives");
        MBMenuNode *edit = Child(MenuOf(client).menu, @"Edit");
        PASS(first != nil && ![Child(edit, @"Copy") enabled], "the disabled item arrives");
        Dump(@"layout-after", MenuOf(client).menu);
        Stop(client);
    END_SET("layout update (Q153, Q158)")

    START_SET("late export (Q155)")
        for (NSString *ms in @[ @"600", @"3000" ]) {
            Client *client = Start(@[ @"--late-export", ms ]);
            MBDBusMenuEvent *event = MenusOfClient(client, 12);
            PASS(event != nil && [client said:@"exported"],
                 "the menus arrive once the program exported");
            PASS(Child(event.menu, @"View") != nil, "the whole tree");
            Dump([@"late-export-" stringByAppendingString:ms], event.menu);
            Stop(client);
        }
    END_SET("late export (Q155)")

    START_SET("late export of the window in front (Q155, R1)")
        /* The window is in front while its program has not exported: the
           user waits for the menus, which must come right after the export,
           not at the next step of the backoff (0.2, 0.6, 1.4 s after the
           registration: an export at 1 s waited 0.4 s). */
        Client *client = Start(@[ @"--late-export", @"1000" ]);
        [source windowCameForward:client.window];
        PASS(Wait(^BOOL { return [client said:@"exported"]; }, 5), "the program exports");
        NSDate *exported = [NSDate date];
        MBDBusMenuEvent *event = MenusOfClient(client, 5);
        NSTimeInterval after = [[NSDate date] timeIntervalSinceDate:exported];
        PASS(event != nil && after < 0.2,
             "the menus come within 0.2 s of the export (%.0f ms)", after * 1000.0);
        Stop(client);

        /* In the background the backoff alone asks: no reading every
           0.05 s for a window nobody looks at. */
        [source windowCameForward:0];
        client = Start(@[ @"--late-export", @"1000" ]);
        PASS(Wait(^BOOL { return [client said:@"exported"]; }, 5), "another program exports");
        exported = [NSDate date];
        event = MenusOfClient(client, 5);
        after = [[NSDate date] timeIntervalSinceDate:exported];
        PASS(event != nil && after > 0.15,
             "a window in the background waits for the backoff (%.0f ms)", after * 1000.0);
        Stop(client);

        /* A program that exports after the backoff gave up (6.2 s) gets its
           menus when its window comes forward, at once: the wait is bounded
           per coming forward, not in time. */
        client = Start(@[ @"--late-export", @"7000" ]);
        PASS(Wait(^BOOL { return [client said:@"exported"]; }, 10), "a program exports late");
        PASS(!Wait(^BOOL { return MenuOf(client) != nil; }, 0.8),
             "in the background, after the backoff, nobody asks");
        [source windowCameForward:client.window];
        exported = [NSDate date];
        event = MenusOfClient(client, 5);
        after = [[NSDate date] timeIntervalSinceDate:exported];
        PASS(event != nil && after < 0.2,
             "coming forward, its menus are read at once (%.0f ms)", after * 1000.0);
        Stop(client);

        /* In front, the 0.05 s readings stop after lateExportWait, then the
           backoff takes over; coming forward again starts them again. */
        source.lateExportWait = 0.3;
        client = Start(@[ @"--late-export", @"9000" ]);
        [source windowCameForward:client.window];
        PASS(Wait(^BOOL { return [client said:@"exported"]; }, 12), "a program exports very late");
        PASS(!Wait(^BOOL { return MenuOf(client) != nil; }, 0.5),
             "after the wait and the backoff, nobody asks even in front");
        [source windowCameForward:0];
        [source windowCameForward:client.window];
        event = MenusOfClient(client, 2);
        PASS(event != nil, "coming forward again asks again");
        source.lateExportWait = 10.0;
        [source windowCameForward:0];
        Stop(client);
    END_SET("late export of the window in front (Q155, R1)")

    START_SET("no quit")
        Client *client = Start(@[ @"--no-quit" ]);
        MBDBusMenuEvent *event = MenusOfClient(client, 10);
        PASS_EQUAL(Outline(event.menu), @"File(New,Open) Edit(Cut,Copy,Paste) "
                                         @"View(Zoom In,Zoom Out)", "no Quit");
        Dump(@"no-quit", event.menu);
        Stop(client);
    END_SET("no quit")

    START_SET("properties only (Q152)")
        Client *client = Start(@[ @"--props-only" ]);
        PASS(!Wait(^BOOL { return MenuOf(client) != nil; }, 1),
             "no registration, no menus by themselves");
        [source requestMenuForWindow:client.window];
        MBDBusMenuEvent *event = MenusOfClient(client, 10);
        PASS(event != nil && Child(event.menu, @"View") != nil,
             "asked for, the menus are read from the X properties");
        PASS([event.client hasPrefix:@":"], "the client is the program's unique name");
        Dump(@"props-only", event.menu);
        Stop(client);
    END_SET("properties only (Q152)")

    START_SET("a reused window id (Q151)")
        Client *client = Start(@[]);
        MBDBusMenuEvent *event = MenusOfClient(client, 10);
        __block BOOL answered = NO;
        [other call:MBDBusMenuRegistrarName path:@"/com/canonical/AppMenu/Registrar"
            interface:@"com.canonical.AppMenu.Registrar" method:@"RegisterWindow"
            signature:@"uo" arguments:@[ @(client.window), @"/no/menu" ]
            reply:^(MBDBusMessage *reply, NSString *error) {
                answered = error == nil;
            }];
        PASS(event != nil && Wait(^BOOL { return answered; }, 5), "another program registers it");
        BOOL dropped = NO;
        for (MBDBusMenuEvent *each in collector.events) {
            dropped = dropped || (each.kind == MBDBusMenuEventUnregister
                                  && each.window == client.window
                                  && [each.client isEqual:event.client]);
        }
        PASS(dropped, "the first program's menus are dropped for it");
        NSUInteger count = [collector.events count];
        Stop(client);
        Wait(^BOOL { return NO; }, 0.5);
        BOOL touched = NO;
        for (NSUInteger i = count; i < [collector.events count]; i++) {
            MBDBusMenuEvent *each = collector.events[i];
            touched = touched || (each.kind == MBDBusMenuEventUnregister
                                  && each.window == client.window);
        }
        PASS(!touched, "the first program's late unregister does not touch the new one");
        __block NSArray *found = nil;
        [other call:MBDBusMenuRegistrarName path:@"/com/canonical/AppMenu/Registrar"
            interface:@"com.canonical.AppMenu.Registrar" method:@"GetMenuForWindow"
            signature:@"u" arguments:@[ @(client.window) ]
            reply:^(MBDBusMessage *reply, NSString *error) {
                found = [reply.arguments retain];
            }];
        PASS(Wait(^BOOL { return found != nil; }, 5) && [found[1] isEqual:@"/no/menu"],
             "the window is the new program's");
    END_SET("a reused window id (Q151)")

    START_SET("window 0 (Q150)")
        __block BOOL answered = NO;
        NSUInteger count = [collector.events count];
        [other call:MBDBusMenuRegistrarName path:@"/com/canonical/AppMenu/Registrar"
            interface:@"com.canonical.AppMenu.Registrar" method:@"RegisterWindow"
            signature:@"uo" arguments:@[ @0, @"/menu" ]
            reply:^(MBDBusMessage *reply, NSString *error) {
                answered = error == nil;
            }];
        PASS(Wait(^BOOL { return answered; }, 5) && [collector.events count] == count,
             "answered and ignored");
    END_SET("window 0 (Q150)")

    for (Client *client in clients) {
        Stop(client);
    }
    [menuBus close];
    [other close];
    XCloseDisplay(display);
    kill(bus, SIGTERM);
    MBTestXvfbStop(xvfb);
    [pool release];
    return 0;
}
