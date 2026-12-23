/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The GMenu source against a program played by the test: a window with the
   properties GTK sets, and the interfaces it exports on a second
   connection to a private bus. */

#import "MBTestBus.h"
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MBDBus.h"
#import "MBGMenuSource.h"
#import "MBMenuNode.h"
#import "MBTestXvfb.h"
#include <X11/Xatom.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>

@interface Collector : NSObject <MBGMenuSourceDelegate>
@property (nonatomic, retain) MBMenuNode *menu;
@property (nonatomic) unsigned long window;
@property (nonatomic) NSUInteger menus;
@property (nonatomic) BOOL lost;
@property (nonatomic, copy) NSString *client;
@property (nonatomic, copy) NSString *gone;
@end

@implementation Collector
- (void)gmenuSource:(MBGMenuSource *)source hasMenu:(MBMenuNode *)menu
          forWindow:(unsigned long)window client:(NSString *)client
{
    self.menu = menu;
    self.window = window;
    self.client = client;
    self.menus++;
}
- (void)gmenuSource:(MBGMenuSource *)source lostMenuOfWindow:(unsigned long)window
             client:(NSString *)client
{
    self.lost = YES;
}
- (void)gmenuSource:(MBGMenuSource *)source clientGone:(NSString *)client
{
    self.gone = client;
}
@end

/* What the program was asked to run or to stop announcing. */
static NSMutableArray *calls;

static BOOL Wait(BOOL (^done)(void), NSTimeInterval seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (!done() && [end timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    return done();
}

static pid_t StartBus(void)
{
    FILE *out = popen(MB_TEST_BUS_COMMAND, "r");
    char address[512] = "";
    char pid[32] = "";
    if (out == NULL || fgets(address, sizeof(address), out) == NULL
        || fgets(pid, sizeof(pid), out) == NULL) {
        return 0;
    }
    pclose(out);
    address[strcspn(address, "\n")] = '\0';
    setenv("DBUS_SESSION_BUS_ADDRESS", address, 1);
    return (pid_t)atoi(pid);
}

static MBDBusVariant *Text(NSString *text)
{
    return [MBDBusVariant variantWithValue:text signature:@"s"];
}

static MBDBusVariant *Link(unsigned group, unsigned menu)
{
    return [MBDBusVariant variantWithValue:@[ @(group), @(menu) ] signature:@"(uu)"];
}

/* The program lives in this process, so the source's waits must serve it
   too. */
@interface SharedBus : MBDBus
@end

@implementation SharedBus
- (BOOL)serveUntil:(BOOL (^)(void))done within:(NSTimeInterval)seconds
{
    return Wait(done, seconds);
}
@end

static NSString *const Menus = @"a(uuaa{sv})";
static NSString *const Actions = @"a{s(bgav)}";

static MBDBus *StartProgram(void)
{
    MBDBus *program = [[MBDBus sessionBus] retain];
    [program start];
    [program exportPath:@"/app/menubar" handler:^BOOL(MBDBusMessage *call) {
        if ([call.member isEqual:@"Start"]) {
            NSArray *groups = [call.arguments firstObject];
            NSMutableArray *menus = [NSMutableArray array];
            if ([groups containsObject:@0]) {
                [menus addObject:@[ @0, @0, @[ @{ @"label": Text(@"_File"),
                                                  @"submenu-action": Text(@"win.file"),
                                                  @":submenu": Link(4, 0) } ] ]];
            }
            if ([groups containsObject:@4]) {
                [menus addObject:@[ @4, @0, @[
                    @{ @"label": Text(@"New"), @"action": Text(@"app.new") },
                    @{ @"label": Text(@"Left"), @"action": Text(@"win.align"),
                       @"target": Text(@"left") } ] ]];
            }
            [call reply:Menus arguments:@[ menus ]];
            return YES;
        }
        if ([call.member isEqual:@"End"]) {
            [calls addObject:[NSString stringWithFormat:@"End %@",
                [[call.arguments firstObject] componentsJoinedByString:@","]]];
            [call reply:nil arguments:nil];
            return YES;
        }
        return NO;
    }];
    for (NSString *path in @[ @"/app", @"/app/window/1" ]) {
        [program exportPath:path handler:^BOOL(MBDBusMessage *call) {
            if ([call.member isEqual:@"DescribeAll"]) {
                NSDictionary *actions = [path isEqual:@"/app"]
                    ? @{ @"new": @[ @YES, @"", @[] ] }
                    : @{ @"align": @[ @YES, @"s", @[ Text(@"right") ] ] };
                [call reply:Actions arguments:@[ actions ]];
                return YES;
            }
            if ([call.member isEqual:@"SetState"]) {
                [calls addObject:[NSString stringWithFormat:@"%@ %@", call.arguments[0],
                                           call.arguments[1]]];
                [call reply:nil arguments:nil];
                if ([call.arguments[1] boolValue]) {
                    /* As GTK does, after the answer and object by object. */
                    [program emitSignal:@"/app/menubar" interface:@"org.gtk.Menus"
                                    member:@"Changed" signature:@"a(uuuuaa{sv})"
                                 arguments:@[ @[ @[ @4, @0, @0, @1, @[
                                     @{ @"label": Text(@"Recent") } ] ] ] ]];
                    [program emitSignal:path interface:@"org.gtk.Actions" member:@"Changed"
                                 signature:@"asa{sb}a{sv}a{s(bgav)}"
                                 arguments:@[ @[], @{}, @{ @"align": Text(@"left") }, @{} ]];
                }
                return YES;
            }
            if ([call.member isEqual:@"Activate"]) {
                [calls addObject:[NSString stringWithFormat:@"%@ %@(%@)", path, call.arguments[0],
                                           [call.arguments[1] componentsJoinedByString:@","]]];
                [call reply:nil arguments:nil];
                return YES;
            }
            return NO;
        }];
    }
    return program;
}

static void SetText(Display *display, Window window, const char *name, NSString *value)
{
    const char *text = [value UTF8String];
    XChangeProperty(display, window, XInternAtom(display, name, False),
                    XInternAtom(display, "UTF8_STRING", False), 8, PropModeReplace,
                    (const unsigned char *)text, (int)strlen(text));
}

static Window MakeWindow(Display *display, NSString *service)
{
    Window window = XCreateSimpleWindow(display, DefaultRootWindow(display), 0, 0, 10, 10, 0, 0, 0);
    SetText(display, window, "_GTK_UNIQUE_BUS_NAME", service);
    SetText(display, window, "_GTK_MENUBAR_OBJECT_PATH", @"/app/menubar");
    SetText(display, window, "_GTK_APPLICATION_OBJECT_PATH", @"/app");
    SetText(display, window, "_GTK_WINDOW_OBJECT_PATH", @"/app/window/1");
    XSync(display, False);
    return window;
}

static MBMenuNode *Item(Collector *collector, NSUInteger i)
{
    return [[collector.menu.children objectAtIndex:0] children][i];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    pid_t xvfb = MBTestXvfbStart();
    pid_t bus = StartBus();
    Display *display = xvfb != 0 ? XOpenDisplay(NULL) : NULL;
    PASS(display != NULL && bus != 0, "a private Xvfb and a private bus");
    if (display == NULL || bus == 0) {
        MBTestXvfbStop(xvfb);
        if (bus != 0) {
            kill(bus, SIGTERM);
        }
        return 1;
    }
    calls = [NSMutableArray new];
    MBDBus *program = StartProgram();
    MBDBus *menuBus = [SharedBus sessionBus];
    [menuBus start];
    Collector *collector = [[Collector new] autorelease];
    MBGMenuSource *source = [[MBGMenuSource alloc] initWithBus:menuBus];
    source.delegate = collector;
    source.xCommand = ^(void (^command)(Display *)) {
        command(display);
    };
    [source start];

    START_SET("a window's menus")
        Window plain = XCreateSimpleWindow(display, DefaultRootWindow(display), 0, 0, 10, 10, 0,
                                           0, 0);
        [source requestMenuForWindow:plain];
        Window window = MakeWindow(display, program.uniqueName);
        [source requestMenuForWindow:window];
        PASS(Wait(^BOOL { return collector.menu != nil; }, 5), "are read when it is asked for");
        PASS(collector.window == window && collector.menus == 1,
             "once, whole, and none for a window without");
        PASS_EQUAL(collector.client, program.uniqueName, "from its program");
        PASS([[collector.menu.children[0] title] isEqual:@"File"]
             && [Item(collector, 0).title isEqual:@"New"], "groups read as they are needed");
        PASS(Item(collector, 0).enabled && Item(collector, 1).state == MBMenuStateOff,
             "with the states of the actions");

        [source activate:Item(collector, 0) forWindow:window];
        [source activate:Item(collector, 1) forWindow:window];
        PASS(Wait(^BOOL { return [calls count] == 2; }, 5), "chosen items run");
        PASS_EQUAL([calls componentsJoinedByString:@" "], @"/app new() /app/window/1 align(left)",
                   "on the object that has the action, with their value");
        [calls removeAllObjects];

        [program emitSignal:@"/app/window/1" interface:@"org.gtk.Actions" member:@"Changed"
                  signature:@"asa{sb}a{sv}a{s(bgav)}"
                  arguments:@[ @[], @{}, @{ @"align": Text(@"left") }, @{} ]];
        PASS(Wait(^BOOL { return Item(collector, 1).state == MBMenuStateOn; }, 5),
             "a state the program changes follows (Q185)");
        [program emitSignal:@"/app/menubar" interface:@"org.gtk.Menus" member:@"Changed"
                  signature:@"a(uuuuaa{sv})"
                  arguments:@[ @[ @[ @4, @0, @0, @1, @[ @{ @"label": Text(@"Open") } ] ] ] ]];
        PASS(Wait(^BOOL { return [Item(collector, 0).title isEqual:@"Open"]; }, 5),
             "and so does an item");
        [program emitSignal:@"/app/menubar" interface:@"org.gtk.Menus" member:@"Changed"
                  signature:@"a(uuuuaa{sv})" arguments:@[ @[ @[ @0, @0, @0, @1, @[] ] ] ]];
        PASS(Wait(^BOOL { return collector.lost; }, 5), "menus taken away are gone");

        [source windowGone:window];
        PASS(Wait(^BOOL { return [calls containsObject:@"End 0,4"]; }, 5),
             "the program hears that nobody listens any more");
    END_SET("a window's menus")

    START_SET("a submenu that opens")
        [calls removeAllObjects];
        collector.menu = nil;
        Window window = MakeWindow(display, program.uniqueName);
        [source requestMenuForWindow:window];
        PASS(Wait(^BOOL { return collector.menu != nil; }, 5), "a window whose program wants to hear");
        MBMenuNode *file = [[collector.menu.children[0] retain] autorelease];
        [source openSubmenu:file forWindow:window];
        PASS([Item(collector, 0).title isEqual:@"Recent"] && Item(collector, 1).state == MBMenuStateOn,
             "has its new items and states before this returns");
        [source closeSubmenu:file forWindow:window];
        PASS(Wait(^BOOL { return [calls count] == 2; }, 5), "and hears of the closing");
        PASS_EQUAL([calls componentsJoinedByString:@" "], @"file 1 file 0", "each once");
        [source windowGone:window];
    END_SET("a submenu that opens")

    START_SET("a program that ends (Q174)")
        collector.menu = nil;
        Window window = MakeWindow(display, program.uniqueName);
        [source requestMenuForWindow:window];
        PASS(Wait(^BOOL { return collector.menu != nil; }, 5), "its menus");
        NSString *name = [[program.uniqueName copy] autorelease];
        [program close];
        PASS(Wait(^BOOL { return [collector.gone isEqual:name]; }, 5), "go with it");
        MBMenuNode *item = Item(collector, 0);
        [source activate:item forWindow:window];
        PASS(YES, "an item of it chosen late does nothing");
    END_SET("a program that ends (Q174)")

    XCloseDisplay(display);
    [menuBus close];
    kill(bus, SIGTERM);
    MBTestXvfbStop(xvfb);
    [pool release];
    return 0;
}
