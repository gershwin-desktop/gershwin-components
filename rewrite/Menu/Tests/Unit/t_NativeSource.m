/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The native menu source against real clients: this tool started again
   as child processes ("client <server> <prefix> <mode>"), each a program
   with a menu client of its own, talking to the source over a private
   server name.  Pushes, updates, states, unregistering, the push gate,
   activation by path, the requests of an opening menu, pushes of the own
   process ignored, and clients that hang, die or are killed: none blocks
   the main thread or ends the server. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "GNUStepMenuIPC.h"
#import "MBDOThread.h"
#import "MBMenuNode.h"
#import "MBNativeSource.h"
#include <signal.h>
#include <stdlib.h>
#include <limits.h>
#include <unistd.h>

#pragma mark - The client side (child process)

static NSDictionary *Data(NSString *title, NSArray *titles)
{
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *item in titles) {
        [items addObject:@{@"title": item, @"enabled": @YES}];
    }
    return @{@"title": title, @"items": @[
        @{@"title": @"Program", @"submenu": @{@"title": @"Program", @"items": @[
            @{@"title": @"About", @"enabled": @YES}]}},
        @{@"title": @"File", @"submenu": @{@"title": @"File", @"items": items}}
    ]};
}

@interface TestClient : NSObject <GSGNUstepMenuClient>
@property (nonatomic, retain) id server;
@property (nonatomic, copy) NSString *name;
@property (nonatomic) BOOL hangs;
@end

@implementation TestClient

- (oneway void)activateMenuItemAtPath:(NSArray *)indexPath forWindow:(NSNumber *)windowId
{
    NSString *title = [NSString stringWithFormat:@"activated %@ %@", windowId,
                                                 [indexPath componentsJoinedByString:@"."]];
    [self.server updateMenuForApplication:Data(title, @[]) clientName:self.name];
}

- (oneway void)requestMenuUpdateForWindow:(NSNumber *)windowId
{
    NSString *title = [NSString stringWithFormat:@"requested %@", windowId];
    [self.server updateMenuForWindow:windowId menuData:Data(title, @[ @"New" ])
                          clientName:self.name];
}

- (bycopy id)validateMenuStateForWindow:(NSNumber *)windowId
{
    if (self.hangs) {
        sleep(30);
    }
    return @[ @[ @"New", @NO, @1 ] ];
}

- (oneway void)requestApplicationMenuUpdate
{
}

- (bycopy id)refreshedMenuDataForWindow:(NSNumber *)windowId
{
    return Data(@"refreshed", @[ @"New", @"Open Recent" ]);
}

- (oneway void)menuBarDidBeginTracking
{
}

@end

static void Run(NSTimeInterval seconds)
{
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static int ClientMain(NSString *serverName, NSString *prefix, NSString *mode)
{
    TestClient *client = [[TestClient new] autorelease];
    client.name = [NSString stringWithFormat:@"%@.%d", prefix, (int)getpid()];
    client.hangs = [mode isEqualToString:@"hang"];
    NSConnection *own = [[NSConnection alloc] initWithReceivePort:[NSPort port] sendPort:nil];
    [own setRootObject:client];
    if (![own registerName:client.name]) {
        fprintf(stderr, "client: cannot register\n");
        return 1;
    }
    NSConnection *link = [NSConnection connectionWithRegisteredName:serverName host:nil];
    [link setRequestTimeout:2];
    [link setReplyTimeout:2];
    id server = [link rootProxy];
    [server setProtocolForProxy:@protocol(GSGNUstepMenuServer)];
    client.server = server;
    NSString *name = client.name;

    if ([mode isEqualToString:@"serve"]) {
        [server updateMenuForWindow:@7 menuData:Data(@"first", @[ @"New" ]) clientName:name];
        Run(0.3);
        [server updateMenuForWindow:@7 menuData:Data(@"second", @[ @"New", @"Open" ])
                         clientName:name];
        Run(0.15);
        NSDictionary *states = @{@"title": @"second", @"items": @[
            @{@"title": @"Program", @"submenu": @{@"title": @"Program", @"items": @[
                @{@"title": @"About", @"enabled": @YES}]}},
            @{@"title": @"File", @"submenu": @{@"title": @"File", @"items": @[
                @{@"title": @"New", @"enabled": @NO},
                @{@"title": @"Open", @"enabled": @YES, @"state": @1}]}}]};
        [server updateMenuEnabledStatesForWindow:@7 menuData:states clientName:name];
        [server updateMenuForApplication:Data(@"application", @[]) clientName:name];
        [server updateMenuForWindow:@8 menuData:Data(@"eight", @[]) clientName:name];
        Run(0.2);
        [server unregisterWindow:@8 clientName:name];
        [server updateMenuForWindow:@9 menuData:Data(@"b1", @[]) clientName:name];
        [server updateMenuForWindow:@9 menuData:Data(@"b2", @[]) clientName:name];
        [server updateMenuForWindow:@9 menuData:Data(@"b3", @[]) clientName:name];
        Run(0.3);
        [server unregisterApplication:name];
    } else if ([mode isEqualToString:@"busy"]) {
        [server updateMenuForWindow:@50 menuData:Data(@"busy", @[]) clientName:name];
        Run(0.5);
        /* Works for 1.5 s without a turn of its run loop. */
        [server updateMenuForApplication:Data(@"works", @[]) clientName:name];
        sleep(1);
        usleep(500000);
    } else if ([mode isEqualToString:@"hang"]) {
        [server updateMenuForWindow:@20 menuData:Data(@"hang", @[]) clientName:name];
    } else if ([mode isEqualToString:@"burst-die"]) {
        /* Crashes while the gate holds its second push (S39). */
        [server updateMenuForWindow:@40 menuData:Data(@"burst first", @[]) clientName:name];
        [server updateMenuForWindow:@40 menuData:Data(@"burst held", @[]) clientName:name];
        Run(0.02);
        _exit(0);
    } else if ([mode isEqualToString:@"die"]) {
        [server updateMenuForWindow:@30 menuData:Data(@"dying", @[]) clientName:name];
        Run(0.5);
        exit(0);
    }
    for (;;) {
        Run(60);
    }
    return 0;
}

#pragma mark - The server side (the test)

@interface Collector : NSObject <MBNativeSourceDelegate>
@property (nonatomic, retain) NSMutableArray *events;
@property (nonatomic) BOOL offMain;
@end

@implementation Collector
- (void)nativeSource:(MBNativeSource *)source didReceive:(MBNativeEvent *)event
{
    if (![NSThread isMainThread]) {
        self.offMain = YES;
    }
    [self.events addObject:event];
}
@end

static Collector *collector;
/* The longest the main thread went without its run loop turning. */
static NSTimeInterval longestGap;

static BOOL Wait(BOOL (^done)(void), NSTimeInterval timeout)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:timeout];
    NSDate *last = [NSDate date];
    while (!done() && [end timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
        NSDate *now = [NSDate date];
        longestGap = MAX(longestGap, [now timeIntervalSinceDate:last]);
        last = now;
    }
    return done();
}

static MBNativeEvent *Find(MBNativeEventKind kind, unsigned long window, NSString *client,
                           NSString *title)
{
    for (MBNativeEvent *event in collector.events) {
        if (event.kind == kind && event.window == window
            && (client == nil || [event.client isEqualToString:client])
            && (title == nil || [event.menu.title isEqualToString:title])) {
            return event;
        }
    }
    return nil;
}

static NSTask *StartClient(NSString *tool, NSString *server, NSString *prefix, NSString *mode)
{
    NSTask *task = [[NSTask new] autorelease];
    [task setLaunchPath:tool];
    [task setArguments:@[ @"client", server, prefix, mode ]];
    [task launch];
    return task;
}

int main(int argc, char **argv)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    if (argc == 5 && strcmp(argv[1], "client") == 0) {
        return ClientMain([NSString stringWithUTF8String:argv[2]],
                          [NSString stringWithUTF8String:argv[3]],
                          [NSString stringWithUTF8String:argv[4]]);
    }
    char path[PATH_MAX];
    NSString *tool = [NSString stringWithUTF8String:realpath(argv[0], path) ? path : argv[0]];
    NSString *server = [NSString stringWithFormat:@"t_NativeSource.%d.Server", (int)getpid()];
    NSString *prefix = [NSString stringWithFormat:@"t_NativeSource.%d.Client", (int)getpid()];

    collector = [Collector new];
    collector.events = [NSMutableArray array];
    MBDOThread *thread = [[MBDOThread alloc] init];
    MBNativeSource *source = [[MBNativeSource alloc] initWithThread:thread serverName:server
                                                       clientPrefix:prefix];
    source.delegate = collector;
    __block BOOL registered = NO;
    [source startWithRegistered:^{
        registered = YES;
    }];

    NSTask *task = nil;
    pid_t pid = 0;
    NSString *client = nil;
    MBNativeEvent *second = nil;
    START_SET("pushes")
        PASS(Wait(^BOOL { return registered; }, 5), "the server name is registered");
        /* Kept past the set, whose pool ends with it. */
        task = [StartClient(tool, server, prefix, @"serve") retain];
        pid = [task processIdentifier];
        client = [[source clientForPID:pid] retain];
        PASS(Wait(^BOOL { return Find(MBNativeEventUnregister, 0, client, nil) != nil; }, 10),
             "the client's pushes arrive");
        PASS(!collector.offMain, "every event on the main thread");
        MBNativeEvent *first = Find(MBNativeEventMenu, 7, client, @"first");
        PASS(first != nil && first.pid == pid, "a window's menu, with the client's pid");
        PASS(!first.toolkit, "from a program of this toolkit");
        second = [Find(MBNativeEventMenu, 7, client, @"second") retain];
        PASS(second != nil && [second.menu.children count] == 2, "the menu again, changed");
        MBNativeEvent *states = Find(MBNativeEventStates, 7, client, nil);
        MBMenuNode *file = [states.menu.children objectAtIndex:1];
        PASS(states != nil && ![[file.children objectAtIndex:0] enabled]
             && ((MBMenuNode *)[file.children objectAtIndex:1]).state == MBMenuStateOn,
             "its states (Q116)");
        PASS(Find(MBNativeEventMenu, 0, client, @"application") != nil,
             "the program's own menu (window 0)");
        PASS(Find(MBNativeEventMenu, 8, client, @"eight") != nil
             && Find(MBNativeEventUnregister, 8, client, nil) != nil,
             "a window unregistered");
        PASS(Find(MBNativeEventMenu, 9, client, @"b1") != nil, "the first of a burst at once");
        PASS(Find(MBNativeEventMenu, 9, client, @"b2") == nil, "a burst's middle dropped (Q108)");
        PASS(Wait(^BOOL { return Find(MBNativeEventMenu, 9, client, @"b3") != nil; }, 3),
             "its last after the interval");

        /* The own process's pushes come from the theme's client in Menu
           itself, never a program's (S3 decision). */
        NSString *own = [source clientForPID:getpid()];
        NSConnection *link = [NSConnection connectionWithRegisteredName:server host:nil];
        [link setRequestTimeout:2];
        [link setReplyTimeout:2];
        id proxy = [link rootProxy];
        [proxy setProtocolForProxy:@protocol(GSGNUstepMenuServer)];
        [proxy updateMenuForWindow:@99 menuData:Data(@"mine", @[]) clientName:own];
        [proxy updateMenuForWindow:@98 menuData:(id)@"junk" clientName:client];
        [proxy updateMenuForWindow:@0 menuData:Data(@"zero", @[]) clientName:client];
        Wait(^BOOL { return NO; }, 0.5);
        PASS(Find(MBNativeEventMenu, 99, nil, nil) == nil, "pushes of the own process are ignored");
        PASS(Find(MBNativeEventMenu, 98, nil, nil) == nil, "malformed menu data is dropped");
        PASS(Find(MBNativeEventMenu, 0, client, @"zero") == nil, "window 0 is no window");
    END_SET("pushes")

        START_SET("requests")
            MBMenuNode *open = [[[second.menu.children objectAtIndex:1] children] objectAtIndex:1];
            [source activate:open client:client];
            PASS(Wait(^BOOL { return Find(MBNativeEventMenu, 0, client, @"activated 7 1.1") != nil; },
                      5), "activation reaches the item by its path (Q123)");
            [source requestMenuForWindow:7 pid:pid];
            PASS(Wait(^BOOL { return Find(MBNativeEventMenu, 7, client, @"requested 7") != nil; }, 5),
                 "a window's menu asked for");
            [source menuBarBeganTrackingForWindow:7 client:client];
            PASS(Wait(^BOOL { return Find(MBNativeEventFlatStates, 7, client, nil) != nil; }, 5),
                 "an opening menu asks for states (Q222)");
            MBNativeEvent *flat = Find(MBNativeEventFlatStates, 7, client, nil);
            PASS_EQUAL(flat.triples, (@[ @[ @"New", @NO, @1 ] ]), "as triples");
            PASS(Wait(^BOOL { return Find(MBNativeEventMenu, 7, client, @"refreshed") != nil; }, 5),
                 "and for the submenus it fills when used (Q117)");
        END_SET("requests")

        START_SET("a press on the bar (Q117)")
            [collector.events removeAllObjects];
            [source menuBarPressedForWindow:7 client:client];
            /* No turn of the run loop: tracking starts right after. */
            NSUInteger menu = [collector.events indexOfObjectPassingTest:
                ^BOOL(MBNativeEvent *event, NSUInteger i, BOOL *stop) {
                    return event.kind == MBNativeEventMenu;
                }];
            NSUInteger states = [collector.events indexOfObjectPassingTest:
                ^BOOL(MBNativeEvent *event, NSUInteger i, BOOL *stop) {
                    return event.kind == MBNativeEventFlatStates;
                }];
            PASS(menu != NSNotFound, "the fresh menus are there before the menu opens");
            PASS(states != NSNotFound && states > menu, "then the states of their items");
            NSUInteger count = [collector.events count];
            [source menuBarBeganTrackingForWindow:7 client:client];
            Wait(^BOOL { return NO; }, 0.3);
            PASS([collector.events count] == count, "tracking does not ask again");
            [source menuBarBeganTrackingForWindow:7 client:client];
            PASS(Wait(^BOOL { return [collector.events count] > count; }, 5),
                 "without a press, from the keyboard, it does");
        END_SET("a press on the bar (Q117)")

        START_SET("a program that is busy")
            NSTask *busy = StartClient(tool, server, prefix, @"busy");
            NSString *working = [source clientForPID:[busy processIdentifier]];
            PASS(Wait(^BOOL { return Find(MBNativeEventMenu, 50, working, @"busy") != nil; }, 10),
                 "its menu arrives");
            /* Asked once while it answers, as when its menus were shown. */
            [source requestMenuForWindow:50 pid:[busy processIdentifier]];
            PASS(Wait(^BOOL { return Find(MBNativeEventMenu, 0, working, @"works") != nil; }, 10),
                 "it works");
            NSDate *pressed = [NSDate date];
            [source menuBarPressedForWindow:50 client:working];
            NSTimeInterval held = -[pressed timeIntervalSinceNow];
            PASS(held > 0.2 && held < 0.6, "a press waits for it shortly (%.2f s)", held);
            pressed = [NSDate date];
            [source menuBarPressedForWindow:50 client:working];
            PASS(-[pressed timeIntervalSinceNow] < 0.1, "the next one does not");
            MBMenuNode *chosen = [[[second.menu.children objectAtIndex:0] children] objectAtIndex:0];
            [source activate:chosen client:working];
            PASS(Wait(^BOOL {
                     return Find(MBNativeEventMenu, 0, working, @"activated 7 0.0") != nil;
                 }, 10), "an item chosen meanwhile runs when it is done");
            Wait(^BOOL { return NO; }, 0.5);
            [collector.events removeAllObjects];
            [source menuBarPressedForWindow:50 client:working];
            PASS(Find(MBNativeEventMenu, 50, working, @"refreshed") != nil,
                 "and it is asked again like any other");
            kill([busy processIdentifier], SIGKILL);
        END_SET("a program that is busy")

        START_SET("a hanging client")
            NSTask *hang = StartClient(tool, server, prefix, @"hang");
            NSString *hanging = [source clientForPID:[hang processIdentifier]];
            PASS(Wait(^BOOL { return Find(MBNativeEventMenu, 20, hanging, @"hang") != nil; }, 10),
                 "its menu arrives");
            longestGap = 0;
            NSDate *start = [NSDate date];
            [source menuBarBeganTrackingForWindow:20 client:hanging];
            [source menuBarBeganTrackingForWindow:20 client:hanging];
            MBMenuNode *about = [[[second.menu.children objectAtIndex:0] children] objectAtIndex:0];
            [source activate:about client:client];
            PASS(Wait(^BOOL { return Find(MBNativeEventMenu, 0, client, @"activated 7 0.0") != nil; },
                      10), "another program is still served");
            NSTimeInterval waited = [[NSDate date] timeIntervalSinceDate:start];
            PASS(waited < MBDOThreadTimeout + 1.5, "after the 2 s bound of one request (%.1f s)",
                 waited);
            PASS(longestGap < 0.5, "the main thread never waited (longest %.2f s)", longestGap);
            PASS(Find(MBNativeEventFlatStates, 20, hanging, nil) == nil, "no states from it");
            kill([hang processIdentifier], SIGKILL);
            PASS(Wait(^BOOL { return Find(MBNativeEventClientGone, 0, hanging, nil) != nil; }, 10),
                 "killed, it is gone (Q110)");
            [source menuBarBeganTrackingForWindow:20 client:hanging];
            [source activate:about client:hanging];
            Wait(^BOOL { return NO; }, 0.5);
            PASS(YES, "requests to a dead client are dropped");
        END_SET("a hanging client")

        START_SET("a program that is not one of ours")
            /* A DBusMenu program (Brave) has a bus name, no object-service
               connection and no pid in it: an opening menu of it must not
               make the source think it is dead and forget its menus. */
            [source menuBarBeganTrackingForWindow:20 client:@":1.1003"];
            Wait(^BOOL { return NO; }, 1);
            PASS(Find(MBNativeEventClientGone, 0, @":1.1003", nil) == nil,
                 "an opening menu of a D-Bus program is not its end");
        END_SET("a program that is not one of ours")

        START_SET("a dying client")
            NSTask *die = StartClient(tool, server, prefix, @"die");
            NSString *dying = [source clientForPID:[die processIdentifier]];
            PASS(Wait(^BOOL { return Find(MBNativeEventMenu, 30, dying, @"dying") != nil; }, 10),
                 "its menu arrives");
            [die waitUntilExit];
            /* A message port tells of a closed peer only when something
               is sent to it; the bar asks when the program's window
               comes forward or its menu opens (S3 decision). */
            [source requestMenuForWindow:30 pid:[die processIdentifier]];
            PASS(Wait(^BOOL { return Find(MBNativeEventClientGone, 0, dying, nil) != nil; }, 10),
                 "ended, it is gone once anything is asked of it");
        END_SET("a dying client")

        START_SET("a client that dies while a push is held (S39)")
            NSTask *burst = StartClient(tool, server, prefix, @"burst-die");
            NSString *bursting = [source clientForPID:[burst processIdentifier]];
            PASS(Wait(^BOOL { return Find(MBNativeEventMenu, 40, bursting, @"burst first") != nil; },
                      10), "its first push arrives");
            [burst waitUntilExit];
            PASS(Wait(^BOOL { return Find(MBNativeEventClientGone, 0, bursting, nil) != nil; }, 5),
                 "it is gone");
            Wait(^BOOL { return NO; }, 0.5);
            PASS(Find(MBNativeEventMenu, 40, bursting, @"burst held") == nil,
                 "the push the gate held is dropped, not offered after the program ended");
        END_SET("a client that dies while a push is held (S39)")

    START_SET("dead clients")
        kill(pid, SIGKILL);
        PASS(Wait(^BOOL { return Find(MBNativeEventClientGone, 0, client, nil) != nil; }, 10),
             "the first client killed too");
        [task waitUntilExit];
    END_SET("dead clients")

    START_SET("the server after them")
        NSTask *again = StartClient(tool, server, prefix, @"hang");
        NSString *later = [source clientForPID:[again processIdentifier]];
        PASS(Wait(^BOOL { return Find(MBNativeEventMenu, 20, later, @"hang") != nil; }, 10),
             "and the server goes on serving");
        kill([again processIdentifier], SIGKILL);
        [again waitUntilExit];
    END_SET("the server after them")

    [pool release];
    return 0;
}
