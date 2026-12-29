/* t_MenuBridge.m - the bridge between a stand-in Menu and a stand-in helper. */

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTTestFolder.h"
#import "Testing.h"
#import "BTMenuBridge.h"
#import "BTWindowProcess.h"
#import "../../../Menu/Sources/Common/GNUStepMenuIPC.h"

#include <signal.h>
#include <sys/wait.h>

pid_t BTProcessOfWindow(unsigned int xWindow)
{
    return xWindow == 700 ? getpid() : 0;
}

/* Plays Wine: the "program" it starts is a shell script. */
@interface TestPrefix : BTPrefix
{
@public
    NSString *script;
}
@end

@implementation TestPrefix

- (NSString *)winePath
{
    return script;
}

- (BOOL)isRunning
{
    return YES;
}

@end

@interface TestMenu : NSObject <GSGNUstepMenuServer>
{
@public
    NSDictionary *data;
    NSString *client;
    NSUInteger updates;
    BOOL unregistered;
}
@end

@implementation TestMenu

- (oneway void)updateMenuForWindow:(bycopy NSNumber *)windowId menuData:(bycopy NSDictionary *)menuData
                        clientName:(bycopy NSString *)clientName
{
    [data release];
    data = [windowId intValue] == 700 ? [menuData copy] : nil;
    [client release];
    client = [clientName copy];
    updates++;
}

- (oneway void)unregisterWindow:(bycopy NSNumber *)windowId clientName:(bycopy NSString *)clientName
{
    (void)clientName;
    unregistered = unregistered || [windowId intValue] == 700;
}

- (oneway void)updateMenuEnabledStatesForWindow:(bycopy NSNumber *)windowId menuData:(bycopy NSDictionary *)menuData
                                     clientName:(bycopy NSString *)clientName
{
    (void)windowId;
    (void)menuData;
    (void)clientName;
}

- (oneway void)updateMenuForApplication:(bycopy NSDictionary *)menuData clientName:(bycopy NSString *)clientName
{
    (void)menuData;
    (void)clientName;
}

- (oneway void)unregisterApplication:(bycopy NSString *)clientName
{
    (void)clientName;
}

- (oneway void)updateApplicationMenuEnabledStates:(bycopy NSDictionary *)menuData clientName:(bycopy NSString *)clientName
{
    (void)menuData;
    (void)clientName;
}

- (oneway void)blinkMenuTitle:(bycopy NSString *)title clientName:(bycopy NSString *)clientName
{
    (void)title;
    (void)clientName;
}

@end

typedef BOOL (^Condition)(void);

static BOOL waitFor(NSTimeInterval seconds, Condition condition)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (!condition() && [end timeIntervalSinceNow] > 0) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        [pool release];
    }
    return condition();
}

static BOOL firstItemEnabled(NSDictionary *data)
{
    NSDictionary *file = [[data objectForKey:@"items"] objectAtIndex:0];
    return [[[[[file objectForKey:@"submenu"] objectForKey:@"items"] objectAtIndex:0]
             objectForKey:@"enabled"] boolValue];
}

/* Answers like a helper with one window, 65, and writes down what it is
   asked.  "quiet" beside it makes it answer nothing more. */
static NSString * const helperScript =
    @"#!/bin/sh\n"
    @"cd \"$(dirname \"$0\")\"\n"
    @"menu() { printf 'menu %s 65 700 1 3\\n0 16 1 &File\\n1 %s 2 &New\\tCtrl+N\\n1 0 3 Open\\n' \"$1\" \"$2\"; }\n"
    @"echo 'active 65'; menu 0 0; menu 0 0\n"
    @"printf 'menu 0 66 999 1 2\\n0 16 1 A\\n1 0 1 B\\n'\n"
    @"while read -r verb serial rest; do\n"
    @"  echo \"$verb $serial $rest\" >> asked\n"
    @"  [ -e quiet ] && continue\n"
    @"  case $verb in\n"
    @"    read) if [ -e hold ]; then echo 'enabled 65 0'; echo \"done $serial 65 busy\"; else menu $serial \"$(cat flags)\"; fi;;\n"
    @"    choose) echo \"done $serial 65 ok\";;\n"
    @"  esac\n"
    @"done\n"
    @"echo ended >> asked\n";

/* The bridge lives in another process than Menu, here as on the desktop. */
static int runBridge(NSString *root)
{
    TestPrefix *prefix = [[TestPrefix alloc] initWithDirectory:root wineDirectory:root];
    prefix->script = [[root stringByAppendingPathComponent:@"wine"] retain];
    BTMenuBridge *bridge = [[BTMenuBridge alloc] initWithPrefix:prefix programs:root];
    if (![bridge startWithError:NULL]) {
        return 1;
    }
    NSString *stop = [root stringByAppendingPathComponent:@"stop"];
    waitFor(60, ^{ return [[NSFileManager defaultManager] fileExistsAtPath:stop]; });
    [bridge stop];
    int status = 0;
    pid_t child = wait(&status);
    /* Only one helper was started. */
    return child > 0 && wait(&status) < 0 ? 0 : 2;
}

static NSConnection *startMenu(TestMenu *menu)
{
    NSConnection *server = [[[NSConnection alloc] init] autorelease];
    [server setRootObject:menu];
    return [server registerName:@"io.github.gershwin-desktop.MenuServer"] ? server : nil;
}

/* The same program again, in another role. */
static pid_t runAs(const char *program, const char *role, NSString *root)
{
    pid_t process = fork();
    if (process == 0) {
        execl(program, program, role, [root fileSystemRepresentation], NULL);
        _exit(127);
    }
    return process;
}

int main(int argc, char **argv)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    if (argc > 2) {
        int result = 0;
        if (strcmp(argv[1], "bridge") == 0) {
            result = runBridge([NSString stringWithUTF8String:argv[2]]);
        } else {
            NSConnection *server = startMenu([[[TestMenu alloc] init] autorelease]);
            waitFor(60, ^{ return (BOOL)(server == nil); });
        }
        [pool release];
        return result;
    }
    NSString *root = newTestFolder();
    TestMenu *menu = [[TestMenu alloc] init];
    NSPortNameServer *names = [NSPortNameServer systemDefaultPortNameServer];
    if ([names portForName:@"io.github.gershwin-desktop.MenuServer"] != nil) {
        SKIP("another Menu runs for this user")
    }
    TestPrefix *prefix = [[TestPrefix alloc] initWithDirectory:root wineDirectory:root];
    prefix->script = [[root stringByAppendingPathComponent:@"wine"] retain];
    [helperScript writeToFile:prefix->script atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    chmod([prefix->script fileSystemRepresentation], 0755);
    [@"0" writeToFile:[root stringByAppendingPathComponent:@"flags"] atomically:YES
             encoding:NSUTF8StringEncoding error:NULL];
    NSString *askedPath = [root stringByAppendingPathComponent:@"asked"];

    NSError *error = nil;
    BTMenuBridge *bridge = [[BTMenuBridge alloc] initWithPrefix:prefix programs:root];
    PASS(![bridge startWithError:&error] && error != nil, "it says when the helpers are missing");
    for (NSString *name in @[@"MenuHelper64.exe", @"MenuHelper32.exe"]) {
        [@"x" writeToFile:[root stringByAppendingPathComponent:name] atomically:YES
                 encoding:NSUTF8StringEncoding error:NULL];
    }
    pid_t firstMenu = runAs(argv[0], "menu", root);
    pid_t process = runAs(argv[0], "bridge", root);
    PASS(waitFor(5, ^{ return (BOOL)([readFile(askedPath) rangeOfString:@"hide 65"].length > 0); }),
         "when Menu has the menus, the bar in the window goes away");
    kill(firstMenu, SIGKILL);
    waitpid(firstMenu, NULL, 0);
    PASS(waitFor(5, ^{ return (BOOL)([readFile(askedPath) rangeOfString:@"show 65"].length > 0); }),
         "without Menu, the window gets it back");
    NSConnection *server = startMenu(menu);
    PASS(server != nil && waitFor(5, ^{ return (BOOL)(menu->data != nil); }) && firstItemEnabled(menu->data),
         "a new Menu gets the menus again");
    NSString *name = [NSString stringWithFormat:@"io.github.gershwin-desktop.MenuClient.%d", process];
    PASS_EQUAL(menu->client, name, "from the process that has the window");
    PASS(waitFor(5, ^{ return (BOOL)([readFile(askedPath) hasSuffix:@"hide 65 \n"]); }),
         "and the bar goes away once more");
    PASS([readFile(askedPath) rangeOfString:@"hide 66"].length == 0, "but not in a window nobody knows");
    waitFor(1, ^{ return NO; });
    PASS(menu->updates == 1, "the same menus are not sent twice");

    id <GSGNUstepMenuClient> client = (id <GSGNUstepMenuClient>)[[NSConnection
        connectionWithRegisteredName:name host:nil] rootProxy];
    [(id)client activateMenuItemAtPath:(@[@0, @1]) forWindow:@700];
    PASS(waitFor(5, ^{ return (BOOL)([readFile(askedPath) rangeOfString:@" 65 3 0 1"].length > 0); }),
         "an item is passed on by its place and mark");
    [@"2" writeToFile:[root stringByAppendingPathComponent:@"flags"] atomically:YES
             encoding:NSUTF8StringEncoding error:NULL];
    waitFor(5, ^{ return (BOOL)(!firstItemEnabled(menu->data)); });
    PASS(!firstItemEnabled(menu->data), "after a command, the menus are read again");

    [@"0" writeToFile:[root stringByAppendingPathComponent:@"flags"] atomically:YES
             encoding:NSUTF8StringEncoding error:NULL];
    [NSThread sleepForTimeInterval:0.4];
    NSUInteger updates = menu->updates;
    NSDictionary *fresh = [client refreshedMenuDataForWindow:@700];
    PASS([fresh count] > 0 && firstItemEnabled(fresh), "Menu can ask for the present states and gets them");
    PASS([[client refreshedMenuDataForWindow:@700] count] == 0 && [client refreshedMenuDataForWindow:@701] == nil,
         "nothing new, and a window nobody knows");

    PASS(waitFor(2, ^{ return (BOOL)(menu->updates > updates); }) && firstItemEnabled(menu->data),
         "the states are also sent, as Menu takes only new items from the answer");

    [@"" writeToFile:[root stringByAppendingPathComponent:@"quiet"] atomically:YES
            encoding:NSUTF8StringEncoding error:NULL];
    [NSThread sleepForTimeInterval:0.4];
    NSDate *start = [NSDate date];
    fresh = [client refreshedMenuDataForWindow:@700];
    PASS([fresh count] == 0 && -[start timeIntervalSinceNow] < 0.29, "a program that hangs does not hold Menu up");
    start = [NSDate date];
    [client refreshedMenuDataForWindow:@700];
    PASS(-[start timeIntervalSinceNow] < 0.05, "and the next time not at all");

    putFile(root, @"stop", @"");
    PASS(waitFor(5, ^{ return menu->unregistered; }), "at the end, Menu is told so");
    PASS(waitFor(5, ^{ return (BOOL)([readFile(askedPath) rangeOfString:@"ended"].length > 0); }),
         "and the helper ends");
    int status = 0;
    PASS(waitpid(process, &status, 0) == process && status == 0, "only one was started, and nothing is left");
    PASS([names portForName:name] == nil, "the name is free");
    [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
    [pool release];
    return 0;
}
