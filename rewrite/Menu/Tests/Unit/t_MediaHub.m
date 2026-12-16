/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The media hub (S9): the pure rules (current player Q359, the list as
   text Q360, player names Q346, odd values Q353), then live on a private
   dbus-daemon against Tests/Clients/mpris-client (a player there before
   the hub, one that starts later, odd values, invalidated properties,
   refused commands and names Q345, a player that quits, a picked player
   forgotten, no change no notification Q361, a lost bus Q350) and over
   Distributed Objects against Tests/Clients/native-player (found on a
   refresh, subscribed by name Q357, commands, pushed changes without a
   poll Q356, gone when it quits, a player without subscribeWatcher:),
   GSMediaControl as a program sees it, and the old Menu's media status
   item (Media.gsmenuextra, when installed; on a private Xvfb) showing
   the hub's players.
   Every name carries the test's pid, so nothing of a running Menu is
   touched; no sound is made. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MBDBus.h"
#import "MBDOThread.h"
#import "MBMPRIS.h"
#import "MBMediaHub.h"
#import "MBTestXvfb.h"
#include <fcntl.h>
#include <signal.h>
#include <stdlib.h>

/* A running stand-in and what it printed so far. */
@interface Client : NSObject
@property (nonatomic, retain) NSTask *task;
@property (nonatomic, retain) NSFileHandle *input;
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
- (BOOL)said:(NSString *)line
{
    [self drain];
    return [[self.output componentsSeparatedByString:@"\n"] containsObject:line];
}
- (void)type:(NSString *)line
{
    [self.input writeData:[[line stringByAppendingString:@"\n"]
                              dataUsingEncoding:NSUTF8StringEncoding]];
}
@end

/* What the old Menu's media status item answers (GSMenuExtra). */
@protocol OldStatusItem <NSObject>
- (void)menuExtraDidLoad;
- (void)menuExtraWillUnload;
- (BOOL)isHiddenFromMenuBar;
- (NSMenu *)menu;
@end

static NSString *ClientsDir;
static int Notifications;

@interface Counter : NSObject
@end

@implementation Counter
- (void)changed:(NSNotification *)note
{
    Notifications++;
}
@end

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

static Client *Start(NSString *tool, NSArray *arguments)
{
    Client *client = [[Client new] autorelease];
    client.output = [NSMutableString string];
    NSPipe *output = [NSPipe pipe];
    NSPipe *input = [NSPipe pipe];
    NSTask *task = [[NSTask new] autorelease];
    [task setLaunchPath:[ClientsDir stringByAppendingPathComponent:tool]];
    [task setArguments:arguments];
    /* NSProcessInfo keeps the environment of the start, before the private
       bus was set. */
    NSMutableDictionary *environment
        = [[[[NSProcessInfo processInfo] environment] mutableCopy] autorelease];
    environment[@"DBUS_SESSION_BUS_ADDRESS"]
        = [NSString stringWithUTF8String:getenv("DBUS_SESSION_BUS_ADDRESS")];
    [task setEnvironment:environment];
    [task setStandardOutput:output];
    [task setStandardInput:input];
    client.task = task;
    client.input = [input fileHandleForWriting];
    client.fd = [[output fileHandleForReading] fileDescriptor];
    fcntl(client.fd, F_SETFL, fcntl(client.fd, F_GETFL) | O_NONBLOCK);
    [[output fileHandleForReading] retain];
    [task launch];
    Wait(^BOOL {
        return [client said:@"ready"];
    }, 10);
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

static NSDictionary *Player(MBMediaHub *hub, NSString *identifier)
{
    for (NSDictionary *player in hub.playerList) {
        if ([player[@"identifier"] isEqual:identifier]) {
            return player;
        }
    }
    return nil;
}

static void TestRules(void)
{
    START_SET("the rules")
        NSDictionary *a = @{ @"identifier": @"a", @"playbackStatus": @"Paused" };
        NSDictionary *b = @{ @"identifier": @"b", @"playbackStatus": @"Playing" };
        NSDictionary *c = @{ @"identifier": @"c", @"playbackStatus": @"Stopped" };
        PASS(MBMediaCurrentPlayer(@[ a, b, c ], @"c") == c, "the picked player while it runs (Q359)");
        PASS(MBMediaCurrentPlayer(@[ a, b, c ], @"gone") == b, "else the one that plays");
        PASS(MBMediaCurrentPlayer(@[ a, c ], nil) == a, "else the first");
        PASS(MBMediaCurrentPlayer(@[], nil) == nil, "none without players");
        PASS_EQUAL(MBMediaPlayersText(@[]), @"()", "no players travel as () (Q360)");
        NSString *text = MBMediaPlayersText(@[ a, b ]);
        id back = [NSPropertyListSerialization
            propertyListWithData:[text dataUsingEncoding:NSUTF8StringEncoding]
                         options:NSPropertyListImmutable format:NULL error:NULL];
        PASS(([back isEqual:@[ a, b ]]), "the list as text reads back as the list");
        id none = [NSPropertyListSerialization
            propertyListWithData:[@"()" dataUsingEncoding:NSUTF8StringEncoding]
                         options:NSPropertyListImmutable format:NULL error:NULL];
        PASS([none isKindOfClass:[NSArray class]] && [none count] == 0, "and () as an empty list");

        PASS(MBMPRISIsPlayerName(@"org.mpris.MediaPlayer2.vlc"), "a player's bus name");
        PASS(!MBMPRISIsPlayerName(@"org.mpris.MediaPlayer2."), "the bare prefix is none (Q346)");
        PASS(!MBMPRISIsPlayerName(@"org.mpris.MediaPlayer2"), "nor the root name");
        PASS(!MBMPRISIsPlayerName(@"org.freedesktop.DBus") && !MBMPRISIsPlayerName(nil),
             "nor another name");

        NSDictionary *odd = MBMPRISPlayer(@"org.mpris.MediaPlayer2.odd", @{ @"Identity": @42 },
                                          @{ @"PlaybackStatus": @[ @7, @"Playing" ],
                                             @"Metadata": @{ @"xesam:artist": @[ @1, @2 ],
                                                             @"xesam:title": @3 } });
        PASS_EQUAL(odd[@"identity"], @"odd", "an odd identity names the player after its bus name");
        PASS_EQUAL(odd[@"playbackStatus"], @"Stopped", "an odd status is Stopped (Q353)");
        PASS([odd[@"title"] isEqual:@""] && [odd[@"artist"] isEqual:@""],
             "odd metadata is empty");
        NSDictionary *fine = MBMPRISPlayer(@"org.mpris.MediaPlayer2.fine", @{ @"Identity": @"Fine" },
                                           @{ @"PlaybackStatus": @"Playing",
                                              @"Metadata": @{ @"xesam:artist": @[ @"A", @"B" ],
                                                              @"xesam:title": @"T" } });
        PASS(([fine isEqual:@{ @"identifier": @"org.mpris.MediaPlayer2.fine", @"identity": @"Fine",
                              @"playbackStatus": @"Playing", @"title": @"T", @"artist": @"A, B",
                              @"native": @NO }]),
             "a player as GSMediaControl lists it, the artists joined");
        PASS_EQUAL(MBMPRISPlayer(@"org.mpris.MediaPlayer2.x", @{}, @{})[@"playbackStatus"],
                   @"Stopped", "no status is Stopped");
    END_SET("the rules")
}

int main(int argc, char **argv)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    ClientsDir = [[[[[NSString stringWithUTF8String:argv[0]] stringByDeletingLastPathComponent]
                     stringByAppendingPathComponent:@"../../Clients/obj"]
                    stringByStandardizingPath] retain];
    TestRules();

    if (![[NSFileManager defaultManager]
            isExecutableFileAtPath:[ClientsDir stringByAppendingPathComponent:@"mpris-client"]]) {
        system("cd ../Clients && gmake > /dev/null 2>&1");
    }
    pid_t bus = StartBus();
    if (bus == 0) {
        printf("SKIP: no dbus-daemon for the live sets\n");
        [pool release];
        return 0;
    }
    NSString *nativeName = [NSString stringWithFormat:@"t_MediaHub.Player.%d", (int)getpid()];
    NSString *controlName = [NSString stringWithFormat:@"t_MediaHub.Control.%d", (int)getpid()];
    Counter *counter = [[Counter new] autorelease];
    [[NSNotificationCenter defaultCenter] addObserver:counter selector:@selector(changed:)
                                                 name:MediaHubChangedNotification object:nil];

    /* There before the hub (Q347). */
    Client *first = Start(@"mpris-client", @[ @"--name", @"first", @"--identity", @"First Player",
                                              @"--status", @"Playing", @"--title", @"A Track",
                                              @"--artist", @"One", @"--artist", @"Two" ]);
    MBDBus *dbus = [MBDBus sessionBus];
    [dbus start];
    MBMPRIS *mpris = [[[MBMPRIS alloc] initWithBus:dbus] autorelease];
    MBDOThread *thread = [[MBDOThread alloc] init];
    MBMediaHub *hub = [[MBMediaHub alloc] initWithMPRIS:mpris thread:thread nativeName:nativeName];
    [hub startServing:controlName];
    NSString *firstName = @"org.mpris.MediaPlayer2.first";
    pid_t xvfb = 0;

    START_SET("MPRIS players")
        PASS(Wait(^BOOL { return Player(hub, firstName) != nil; }, 5),
             "a player there before the hub is found");
        NSDictionary *player = Player(hub, firstName);
        PASS(([player isEqual:@{ @"identifier": firstName, @"identity": @"First Player",
                                @"playbackStatus": @"Playing", @"title": @"A Track",
                                @"artist": @"One, Two", @"native": @NO }]),
             "with what it plays");
        PASS(Notifications > 0, "the change is posted");
        PASS([hub.current[@"identifier"] isEqual:firstName], "it is the current player");

        PASS([hub send:@"PlayPause"], "a command goes to the current player");
        PASS(Wait(^BOOL { return [first said:@"command PlayPause"]; }, 5), "and arrives");
        PASS(Wait(^BOOL { return [Player(hub, firstName)[@"playbackStatus"] isEqual:@"Paused"]; }, 5),
             "its PropertiesChanged updates the list");

        Client *odd = Start(@"mpris-client", @[ @"--name", @"odd", @"--odd" ]);
        NSString *oddName = @"org.mpris.MediaPlayer2.odd";
        PASS(Wait(^BOOL { return Player(hub, oddName) != nil; }, 5),
             "a player that starts later is found by NameOwnerChanged");
        PASS([Player(hub, oddName)[@"identity"] isEqual:@"odd"]
             && [Player(hub, oddName)[@"playbackStatus"] isEqual:@"Stopped"],
             "odd values do not stop it (Q353)");

        Client *inval = Start(@"mpris-client", @[ @"--name", @"inval", @"--invalidate" ]);
        NSString *invalName = @"org.mpris.MediaPlayer2.inval";
        PASS(Wait(^BOOL { return Player(hub, invalName) != nil; }, 5), "a third player");
        [inval type:@"status Playing"];
        PASS(Wait(^BOOL { return [Player(hub, invalName)[@"playbackStatus"] isEqual:@"Playing"]; }, 5),
             "a property named without its value is read again");
        PASS([hub.current[@"identifier"] isEqual:invalName], "the playing one is current");
        PASS(([[hub.playerList valueForKey:@"identifier"]
                 isEqual:@[ firstName, invalName, oddName ]]), "sorted by bus name");

        PASS([hub usePlayer:firstName] && [hub.current[@"identifier"] isEqual:firstName],
             "a picked player is current at once");
        PASS(![hub usePlayer:@"org.mpris.MediaPlayer2.nosuchplayer"], "an unknown one cannot be picked");
        PASS(![hub send:@"Raise"] && ![hub send:@"Quit"], "only the transport commands (Q345)");
        PASS(![mpris send:@"Play" to:@"org.freedesktop.DBus"]
             && ![mpris send:@"Play" to:@"org.mpris.MediaPlayer2."]
             && ![mpris send:@"Play" to:@"org.mpris.MediaPlayer2.nosuchplayer"]
             && ![mpris send:@"Play" to:nil],
             "only to known players");
        [hub next];
        PASS(Wait(^BOOL { return [first said:@"command Next"]; }, 5), "the picked player gets them");

        int before = Notifications;
        [hub refresh];
        Wait(^BOOL { return NO; }, 0.5);
        PASS(Notifications == before, "reading the same again posts nothing (Q361)");

        Stop(first);
        PASS(Wait(^BOOL { return Player(hub, firstName) == nil; }, 5), "a player that quits is gone");
        PASS([hub.current[@"identifier"] isEqual:invalName], "and its pick is forgotten");
        Stop(odd);
        Stop(inval);
        PASS(Wait(^BOOL { return [hub.playerList count] == 0; }, 5), "no players, an empty list");
        PASS(![hub send:@"Play"] && hub.current == nil, "and nothing to send to");
    END_SET("MPRIS players")

    START_SET("the native player")
        Client *native = Start(@"native-player", @[ @"-serviceName", nativeName, @"-identity",
                                                    @"Native Stand-in", @"-status", @"Paused" ]);
        /* As Player asks when it starts. */
        [hub refresh];
        PASS(Wait(^BOOL { return Player(hub, nativeName) != nil; }, 5), "found on a refresh");
        PASS(([Player(hub, nativeName) isEqual:@{ @"identifier": nativeName,
                                                 @"identity": @"Native Stand-in",
                                                 @"playbackStatus": @"Paused", @"title": @"",
                                                 @"artist": @"", @"native": @YES }]),
             "as a native player");
        PASS(Wait(^BOOL { return [native said:[@"subscribed " stringByAppendingString:controlName]]; },
                  5), "told to push its changes to the service's name (Q357)");
        PASS([hub play], "play goes to it");
        PASS(Wait(^BOOL { return [native said:@"command play"]; }, 5), "and arrives over DO");
        PASS(Wait(^BOOL { return [Player(hub, nativeName)[@"playbackStatus"] isEqual:@"Playing"]; },
                  5), "its push updates the list");
        [native type:@"status Stopped"];
        PASS(Wait(^BOOL { return [Player(hub, nativeName)[@"playbackStatus"] isEqual:@"Stopped"]; },
                  5), "a change of its own arrives without a poll (Q356)");

        NSDistantObject *proxy = [NSConnection rootProxyForConnectionWithRegisteredName:controlName
                                                                                   host:nil];
        [proxy setProtocolForProxy:@protocol(GSMediaControl)];
        [[proxy connectionForProxy] setReplyTimeout:2];
        [[proxy connectionForProxy] setRequestTimeout:2];
        id<GSMediaControl> control = (id<GSMediaControl>)proxy;
        PASS(control != nil && [control hasPlayers], "GSMediaControl answers a program");
        NSArray *listed = GSMediaControlPlayers(control);
        PASS([listed isKindOfClass:[NSArray class]] && [listed count] == 1
             && [[listed[0] objectForKey:@"identifier"] isEqual:nativeName]
             && [[listed[0] objectForKey:@"native"] boolValue],
             "its player list reads back as real objects");
        PASS_EQUAL([control identity], @"Native Stand-in", "the current player's identity");
        PASS([control next], "a command from a program");
        PASS(Wait(^BOOL { return [native said:@"command next"]; }, 5), "reaches the player");
        PASS(![control usePlayer:@"nobody"], "an unknown player cannot be picked over DO");

        PASS([MediaHub sharedHub] == hub, "the old status item finds the hub");
        MediaPlayerEntry *entry = [hub currentPlayer];
        PASS([entry.identity isEqual:@"Native Stand-in"] && entry.native
             && [[hub knownPlayers] count] == 1,
             "with its players as entries");

        Stop(native);
        PASS(Wait(^BOOL { return Player(hub, nativeName) == nil; }, 5),
             "a native player that quits is gone (its connection died)");

        Client *old = Start(@"native-player", @[ @"-serviceName", nativeName, @"-old", @"YES" ]);
        [hub refresh];
        PASS(Wait(^BOOL { return Player(hub, nativeName) != nil; }, 5),
             "a player without subscribeWatcher: is found");
        PASS([hub stop], "and steered");
        PASS(Wait(^BOOL { return [old said:@"command stop"]; }, 5), "without raising");
        PASS(![old said:[@"subscribed " stringByAppendingString:controlName]],
             "and is not asked to subscribe");
        Stop(old);
        PASS(Wait(^BOOL { return Player(hub, nativeName) == nil; }, 5), "gone again");
    END_SET("the native player")

    START_SET("the old media status item")
        NSBundle *bundle = [NSBundle bundleWithPath:@"/System/Library/MenuExtras/Media.gsmenuextra"];
        /* Its menu is a window: a private display for it. */
        xvfb = bundle != nil ? MBTestXvfbStart() : 0;
        if (bundle == nil || xvfb == 0 || ![bundle load]) {
            printf("SKIP: the old Menu's media status item is not installed, or no Xvfb\n");
        } else {
            [NSApplication sharedApplication];
            Client *shown = Start(@"mpris-client", @[ @"--name", @"shown", @"--identity",
                                                      @"Shown Player", @"--status", @"Playing" ]);
            PASS(Wait(^BOOL { return [hub.playerList count] == 1; }, 5), "a player to show");
            id<OldStatusItem> item = [[[bundle principalClass] alloc] init];
            [item menuExtraDidLoad];
            PASS(![item isHiddenFromMenuBar], "the status item shows itself");
            NSMenu *menu = [item menu];
            NSArray *titles = [[menu itemArray] valueForKey:@"title"];
            PASS([titles containsObject:@"Shown Player"] && [titles containsObject:@"Pause"],
                 "its menu names the player and offers Pause");
            for (NSMenuItem *menuItem in [menu itemArray]) {
                if ([[menuItem title] isEqualToString:@"Next"]) {
                    [[menuItem target] performSelector:[menuItem action] withObject:menuItem];
                }
            }
            PASS(Wait(^BOOL { return [shown said:@"command Next"]; }, 5),
                 "and its Next reaches the player through the hub");
            [item menuExtraWillUnload];
            [item release];
            Stop(shown);
        }
    END_SET("the old media status item")

    START_SET("a lost bus")
        Client *last = Start(@"mpris-client", @[ @"--name", @"last" ]);
        PASS(Wait(^BOOL { return [hub.playerList count] == 1; }, 5), "a player");
        kill(bus, SIGTERM);
        PASS(Wait(^BOOL { return [hub.playerList count] == 0; }, 5),
             "a lost bus empties the list (Q350)");
        Stop(last);
    END_SET("a lost bus")

    /* Last: the toolkit's display goes with it. */
    MBTestXvfbStop(xvfb);
    [pool release];
    return 0;
}
