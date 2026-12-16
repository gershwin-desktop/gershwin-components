/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The media status item (S13) on MenuNext's own media hub, as Menu loads
   it: on a private dbus-daemon with Tests/Clients/mpris-client players
   and a private Xvfb.  No player: no room on the bar; a player: the
   readout of its state (play, pause, stop), the menu with what plays and
   the commands, commands reaching the player through the hub, the state
   asked for shown at once, two players to choose from, the menu in the
   old extra's German, and the item gone again when the players quit.  Every name carries the test's pid; no
   sound is made. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MBDBus.h"
#import "MBDOThread.h"
#import "MBMPRIS.h"
#import "MBMediaHub.h"
#import "StatusBarHost.h"
#import "MBTestXvfb.h"
#import "MBTestLanguage.h"
#include <fcntl.h>
#include <signal.h>
#include <stdlib.h>

/* A running mpris-client and what it printed so far. */
@interface Client : NSObject
@property (nonatomic, retain) NSTask *task;
@property (nonatomic, retain) NSFileHandle *input, *output;
@property (nonatomic, retain) NSMutableString *printed;
@end

@implementation Client
- (BOOL)said:(NSString *)line
{
    char buffer[4096];
    ssize_t n;
    while ((n = read([self.output fileDescriptor], buffer, sizeof(buffer))) > 0) {
        [self.printed appendString:[[[NSString alloc] initWithBytes:buffer length:(NSUInteger)n
                                                           encoding:NSUTF8StringEncoding] autorelease]];
    }
    return [[self.printed componentsSeparatedByString:@"\n"] containsObject:line];
}
- (void)type:(NSString *)line
{
    [self.input writeData:[[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
}
@end

static NSString *ClientsDir;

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
    client.printed = [NSMutableString string];
    NSPipe *output = [NSPipe pipe];
    NSPipe *input = [NSPipe pipe];
    NSTask *task = [[NSTask new] autorelease];
    [task setLaunchPath:[ClientsDir stringByAppendingPathComponent:@"mpris-client"]];
    [task setArguments:arguments];
    /* NSProcessInfo keeps the environment of the start, before the private
       bus was set. */
    NSMutableDictionary *environment = [[[[NSProcessInfo processInfo] environment] mutableCopy] autorelease];
    environment[@"DBUS_SESSION_BUS_ADDRESS"] = [NSString stringWithUTF8String:getenv("DBUS_SESSION_BUS_ADDRESS")];
    [task setEnvironment:environment];
    [task setStandardOutput:output];
    [task setStandardInput:input];
    client.task = task;
    client.input = [input fileHandleForWriting];
    client.output = [output fileHandleForReading];
    fcntl([client.output fileDescriptor], F_SETFL, fcntl([client.output fileDescriptor], F_GETFL) | O_NONBLOCK);
    [task launch];
    Wait(^BOOL { return [client said:@"ready"]; }, 10);
    return client;
}

static void Stop(Client *client)
{
    if ([client.task isRunning]) {
        kill([client.task processIdentifier], SIGKILL);
        [client.task waitUntilExit];
    }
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

/* Whether the button shows the bundle's icon of that name. */
static BOOL Shows(NSStatusItem *item, NSBundle *bundle, NSString *name)
{
    NSImage *wanted = [[[NSImage alloc] initWithContentsOfFile:[bundle pathForImageResource:name]] autorelease];
    NSImage *shown = [[item button] image];
    return shown != nil && wanted != nil && [[shown TIFFRepresentation] isEqual:[wanted TIFFRepresentation]];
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

static NSMenuItem *Choose(NSStatusItem *item, NSString *title)
{
    Titles(item);
    for (NSMenuItem *entry in [[item menu] itemArray]) {
        if ([[entry title] isEqualToString:title]) {
            [NSApp sendAction:[entry action] to:[entry target] from:entry];
            return entry;
        }
    }
    return nil;
}

int main(int argc, char **argv)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    ClientsDir = [[[[[NSString stringWithUTF8String:argv[0]] stringByDeletingLastPathComponent]
                     stringByAppendingPathComponent:@"../../Clients/obj"] stringByStandardizingPath] retain];
    if (![[NSFileManager defaultManager]
            isExecutableFileAtPath:[ClientsDir stringByAppendingPathComponent:@"mpris-client"]]) {
        system("cd ../Clients && gmake > /dev/null 2>&1");
    }
    pid_t bus = StartBus();
    pid_t xvfb = bus != 0 ? MBTestXvfbStart() : 0;
    if (xvfb == 0) {
        printf("SKIP: no dbus-daemon or no Xvfb\n");
        [pool release];
        return 0;
    }
    [NSApplication sharedApplication];
    MBDBus *dbus = [MBDBus sessionBus];
    [dbus start];
    NSBundle *bundle = [NSBundle bundleWithPath:[[[NSFileManager defaultManager] currentDirectoryPath] stringByAppendingPathComponent:@"../../StatusItems/Media/Media.bundle"]];
    id media = nil;
    NSStatusItem *item = nil;
    MBMediaHub *hub = nil;

    START_SET("no player")
        PASS([bundle load] && [bundle principalClass] != Nil, "Media.bundle loads");
        PASS([bundle pathForImageResource:@"media-play"] != nil
             && [bundle pathForImageResource:@"media-previous"] != nil, "with its icons");
        /* MenuNext loads its status items before it starts the hub. */
        media = [[[bundle principalClass] alloc] init];
        item = [SBStatusBarItems([NSStatusBar systemStatusBar]) lastObject];
        MBMPRIS *mpris = [[[MBMPRIS alloc] initWithBus:dbus] autorelease];
        MBDOThread *thread = [[MBDOThread alloc] init];
        hub = [[MBMediaHub alloc] initWithMPRIS:mpris thread:thread
            nativeName:[NSString stringWithFormat:@"t_MediaStatusItem.Player.%d", (int)getpid()]];
        [hub startServing:[NSString stringWithFormat:@"t_MediaStatusItem.Control.%d", (int)getpid()]];
        PASS(media != nil && item != nil, "it finds the hub of the program, started after the item");
        PASS([item length] == 0 && [[item button] image] == nil && [item isVisible],
             "no player: no room on the bar, visibility untouched");
        PASS(([Titles(item) isEqual:@[ @"No Media Player Running" ]]), "the menu says so");
    END_SET("no player")

    Client *first = Start(@[ @"--name", @"first", @"--identity", @"First Player", @"--status", @"Playing",
                             @"--title", @"A Track", @"--artist", @"One" ]);
    START_SET("a player")
        PASS(Wait(^BOOL { return [item length] == NSVariableStatusItemLength && Shows(item, bundle, @"media-play"); }, 5),
             "a playing player: the item shows the play symbol");
        PASS_EQUAL([[item button] toolTip], @"First Player", "named in its tool tip");
        PASS(([Titles(item) isEqual:@[ @"A Track - One", @"", @"Pause", @"Next", @"Previous", @"Stop" ]]),
             "the menu: what plays, then the commands");
        PASS([[[item menu] itemAtIndex:2] image] != nil, "the commands with their icons");
        Choose(item, @"Next");
        PASS(Wait(^BOOL { return [first said:@"command Next"]; }, 5), "Next reaches the player through the hub");
        Choose(item, @"Pause");
        PASS(Shows(item, bundle, @"media-pause"), "Pause shows the paused state at once");
        PASS(Wait(^BOOL { return [first said:@"command PlayPause"]; }, 5), "and reaches the player");
        PASS(Wait(^BOOL { return [[[hub currentPlayer] playbackStatus] isEqual:@"Paused"]; }, 5)
             && Shows(item, bundle, @"media-pause"), "which confirms it");
        PASS([Titles(item) containsObject:@"Play"], "a paused player is offered Play");
        [first type:@"status Stopped"];
        PASS(Wait(^BOOL { return Shows(item, bundle, @"media-stop"); }, 5), "a player's own change follows");
        [first type:@"title "];
        PASS(Wait(^BOOL { return [Titles(item) containsObject:@"First Player"]; }, 5),
             "without a title the player is named instead");
    END_SET("a player")

    Client *second = Start(@[ @"--name", @"second", @"--identity", @"Second Player", @"--status", @"Paused" ]);
    START_SET("two players")
        PASS(Wait(^BOOL { return [Titles(item) containsObject:@"Second Player"]; }, 5), "both are offered");
        NSMutableArray *ticks = [NSMutableArray array];
        for (NSMenuItem *entry in [[item menu] itemArray]) {
            if ([entry representedObject] != nil) {
                [ticks addObject:[NSString stringWithFormat:@"%@ %d", [entry title], (int)[entry state]]];
            }
        }
        PASS(([ticks isEqual:@[ @"First Player 1", @"Second Player 0" ]]), "the current one ticked");
        NSMenuItem *picked = Choose(item, @"Second Player");
        PASS(picked != nil && [[[hub currentPlayer] identity] isEqual:@"Second Player"]
             && Shows(item, bundle, @"media-pause"), "picking one shows its state");
        Choose(item, @"Stop");
        PASS(Wait(^BOOL { return [second said:@"command Stop"]; }, 5), "the commands go to the picked one");
    END_SET("two players")

    START_SET("in German")
        MBTestUseLanguage(@"German", bundle);
        NSArray *titles = Titles(item);
        PASS(([[titles subarrayWithRange:NSMakeRange(2, 4)]
                  isEqual:@[ @"Wiedergabe", @"Nächster Titel", @"Vorheriger Titel", @"Stopp" ]]),
             "the commands as the old extra says them (%s)", [[titles description] UTF8String]);
    END_SET("in German")

    START_SET("the players quit")
        Stop(first);
        Stop(second);
        PASS(Wait(^BOOL { return [item length] == 0 && [[item button] image] == nil; }, 5),
             "the item takes no room again");
        PASS(([Titles(item) isEqual:@[ @"Kein Medienprogramm aktiv" ]]), "and says so in German");
        MBTestUseLanguage(@"English", bundle);
    END_SET("the players quit")

    [media release];
    kill(bus, SIGTERM);
    /* Last: the toolkit's display goes with it. */
    MBTestXvfbStop(xvfb);
    [pool release];
    return 0;
}
