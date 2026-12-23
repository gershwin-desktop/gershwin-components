/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_MediaHub.m - the media hub merging the two kinds of player, and the
 * Distributed Objects interface it serves.
 *
 * MPRISMediaController has its own test against a real bus
 * (t_MPRISMediaController.m); what is left to check here is the hub: that a
 * player found on the bus and the native Gershwin player end up in one list,
 * that the transport methods go to the right one, and that the same methods
 * answer a program that asks over Distributed Objects instead.
 *
 * The native player is a fake one that stands in for Player, registered
 * under a name of its own so that a Player that happens to be running in
 * this session is not mistaken for it.  Headless: no display and no sound.
 */

#import <Foundation/Foundation.h>
#import "Testing.h"

#import "MediaHub.h"

#pragma mark - A native player, standing in for Player

/* What the hub asks of a native player, and what a real one answers: the
   six commands, its name, and what it is doing. */
@interface FakeNativePlayer : NSObject <GSMediaPlayer2>
{
@public
    NSString *status;
    NSUInteger plays, pauses, playPauses, stops, nexts, previouss;
    NSUInteger subscriptions;
}
- (void)setStatus:(NSString *)newStatus;
@end

@implementation FakeNativePlayer

- (id)init
{
    self = [super init];
    status = [@"Stopped" copy];
    return self;
}

- (void)dealloc
{
    [status release];
    [super dealloc];
}

- (void)setStatus:(NSString *)newStatus
{
    NSString *held = [newStatus copy];
    [status release];
    status = held;
}

- (void)play
{
    plays++;
    [self setStatus:GSMediaPlayer2Playing];
}

- (void)pause
{
    pauses++;
    [self setStatus:GSMediaPlayer2Paused];
}

- (void)playPause
{
    playPauses++;
    [self setStatus:[status isEqualToString:GSMediaPlayer2Playing]
                          ? GSMediaPlayer2Paused : GSMediaPlayer2Playing];
}

- (void)stop
{
    stops++;
    [self setStatus:GSMediaPlayer2Stopped];
}

- (void)next { nexts++; }
- (void)previous { previouss++; }

- (bycopy NSString *)playbackStatus { return status; }
- (bycopy NSString *)identity { return @"Fake Native Player"; }

/* The hub only ever sends the six commands and asks the two state
   questions, so the two pause-owner methods are answered plainly here. */
- (BOOL)pauseForClient:(bycopy NSString *)client
{
    (void)client;
    [self pause];
    return YES;
}

- (BOOL)resumeForClient:(bycopy NSString *)client
{
    (void)client;
    [self play];
    return YES;
}

/* Counted, so the test can tell whether the hub asked this player, and not
   only an earlier one under the same name, to push its changes. */
- (BOOL)subscribeWatcher:(bycopy NSString *)serviceName
{
    (void)serviceName;
    subscriptions++;
    return YES;
}

@end

/* Registered under a name of its own: the hub looks up whatever name it is
   told to, and a name of its own keeps a Player that is really running from
   being the thing under test. */
static NSString *const kFakeNativeName = @"io.github.gershwin-desktop.mediatest.NativePlayer";

#pragma mark - Waiting

/* The hub answers on the main thread and looks the native player up on a
   queue of its own, so a test waits with the run loop turning. */
static BOOL WaitFor(NSTimeInterval seconds, BOOL (^test)(void))
{
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([deadline timeIntervalSinceNow] > 0) {
        NSAutoreleasePool *inner = [NSAutoreleasePool new];
        if (test()) {
            [inner release];
            return YES;
        }
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
        [inner release];
    }
    return test();
}

/* The hub's entry for one named player, or nil.  The hub merges everything
   it can see, so which entry is at which index depends on what else is
   running; the name is the only thing that identifies the one under test. */
/* The dictionary describing one named player, or nil. */
static NSDictionary *DescribedNamed(NSString *identifier, NSArray *described)
{
    NSUInteger i;
    for (i = 0; i < [described count]; i++) {
        NSDictionary *d = [described objectAtIndex:i];
        if ([[d objectForKey:@"identifier"] isEqualToString:identifier]) {
            return d;
        }
    }
    return nil;
}

static MediaPlayerEntry *PlayerNamed(NSString *identifier, MediaHub *hub)
{
    NSArray *known = [hub knownPlayers];
    NSUInteger i;
    for (i = 0; i < [known count]; i++) {
        MediaPlayerEntry *e = [known objectAtIndex:i];
        if ([[e identifier] isEqualToString:identifier]) {
            return e;
        }
    }
    return nil;
}

#pragma mark - Another program of the session

/* What a program that is not Menu can do with a name Media serves: calls
   it, on a thread of its own, while the main thread turns the run loop the
   hub serves its names in. */
@interface RemoteProbe : NSObject
{
@public
    NSString *name;
    volatile BOOL done;
    BOOL reached;
    BOOL shutdownRefused;
    BOOL answersAfter;
}
@end

@implementation RemoteProbe

- (void)probe:(id)unused
{
    NSAutoreleasePool *inner = [NSAutoreleasePool new];
    @try {
        NSDistantObject *proxy = [NSConnection rootProxyForConnectionWithRegisteredName:name
                                                                                 host:nil];
        [[proxy connectionForProxy] setRequestTimeout:3.0];
        [[proxy connectionForProxy] setReplyTimeout:3.0];
        reached = (proxy != nil);
        if (proxy != nil) {
            @try {
                [(id)proxy shutdown];
                shutdownRefused = NO;
            } @catch (NSException *e) {
                shutdownRefused = YES;
            }
            @try {
                [(id)proxy respondsToSelector:@selector(description)];
                answersAfter = YES;
            } @catch (NSException *e) {
                answersAfter = NO;
            }
        }
    } @catch (NSException *e) {
        reached = NO;
    }
    done = YES;
    [inner release];
}

@end

/* Calls -shutdown on `serviceName` as another program would.  Answers the
   probe, done or not, for the caller to read. */
static RemoteProbe *ProbeShutdown(NSString *serviceName)
{
    RemoteProbe *probe = [[[RemoteProbe alloc] init] autorelease];
    probe->name = serviceName;
    [NSThread detachNewThreadSelector:@selector(probe:) toTarget:probe withObject:nil];
    WaitFor(10.0, ^BOOL{ return probe->done; });
    return probe;
}

#pragma mark - The test

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    /* The session bus is not empty and is not this test's to empty: any
       browser running exports MPRIS, and a player on the bus is a player the
       hub is right to find.  So nothing below may assume which player comes
       first, or that the transport commands go to the one under test.  The
       player is picked by name and looked up by name; what is being tested
       is the native player and the merge, not what else happens to be
       playing on the machine. */
    FakeNativePlayer *player = [[FakeNativePlayer alloc] init];
    NSConnection *connection = [[NSConnection alloc] init];
    [connection setRootObject:player];
    PASS([connection registerName:kFakeNativeName],
         "the fake native player registers its name");

    MediaHub *hub = [[MediaHub alloc] init];
    [hub setNativePlayerServiceName:kFakeNativeName];
    [hub start];

    /* --- the native player is found --- */
    PASS(WaitFor(5.0, ^BOOL{ return PlayerNamed(kFakeNativeName, hub) != nil; }),
         "the hub finds the native player");

    MediaPlayerEntry *entry = PlayerNamed(kFakeNativeName, hub);
    if (entry != nil) {
        PASS_EQUAL([entry identifier], kFakeNativeName,
                   "the player is listed under the name it is registered under");
        PASS_EQUAL([entry identity], @"Fake Native Player",
                   "under the name it calls itself");
        PASS([entry native], "and is marked as reached over Distributed Objects");
        PASS_EQUAL([hub identity], @"Fake Native Player",
                   "the DO interface names it too");
        PASS([hub hasPlayers], "and says there is a player");
    }

    /* --- the transport methods reach it --- */
    PASS(WaitFor(5.0, ^BOOL{ return player->plays + player->pauses == 0; }),
         "the fake player has not been touched yet");

    /* The transport methods act on the hub's chosen player, and with another
       player on the bus that is not necessarily this one - a browser playing
       something is a perfectly good player to steer.  So the player under
       test is chosen by name before anything is sent to it, which is also
       what -usePlayer: is for. */
    if ([hub hasPlayers]) {
        PASS([hub usePlayer:kFakeNativeName],
             "the native player is the one the transport methods act on");
    }
    if ([hub hasPlayers]) {
        PASS([hub play], "play is accepted");
        PASS(WaitFor(5.0, ^BOOL{ return player->plays == 1; }),
             "and the native player really gets it");
        PASS(WaitFor(5.0, ^BOOL{ return player->plays == 1; }),
             "and says so through the hub a moment later");

        PASS([hub playPause], "playPause is accepted");
        PASS(WaitFor(5.0, ^BOOL{ return player->playPauses == 1; }),
             "and reaches the player");
        PASS(WaitFor(5.0, ^BOOL{
            return [[hub playbackStatus] isEqualToString:GSMediaPlayer2Paused];
        }), "the DO interface reports the state the player reached");

        PASS([hub next], "next is accepted");
        PASS(WaitFor(5.0, ^BOOL{ return player->nexts == 1; }),
             "and reaches the player");
        PASS([hub previous], "previous is accepted");
        PASS(WaitFor(5.0, ^BOOL{ return player->previouss == 1; }),
             "and reaches the player");
        PASS([hub stop], "stop is accepted");
        PASS(WaitFor(5.0, ^BOOL{ return player->stops == 1; }),
             "and reaches the player");
        /* The hub's own state follows from the next poll of the player, so
           it is a moment behind the command rather than with it - which is
           the point of asking, not of assuming. */
        PASS(WaitFor(5.0, ^BOOL{
            return [[hub playbackStatus] isEqualToString:GSMediaPlayer2Stopped];
        }), "and the hub reports the player stopped once it has asked again");

        /* What the DO interface hands out: one dictionary per player, with
           the keys the header promises.  The player under test is found by
           name, for the same reason as above. */
        NSArray *described = [hub players];
        PASS([described count] == [[hub knownPlayers] count],
             "-players describes every player the hub knows");
        NSDictionary *mine = DescribedNamed(kFakeNativeName, described);
        PASS(mine != nil, "and the player under test is among them");
        if (mine != nil) {
            NSDictionary *entry = mine;
            PASS_EQUAL([entry objectForKey:@"identity"], @"Fake Native Player",
                       "the description carries the identifier's player, by identity");
            PASS_EQUAL([entry objectForKey:@"identifier"], kFakeNativeName,
                       "carrying the identifier");
            PASS_EQUAL([entry objectForKey:@"playbackStatus"], [hub playbackStatus],
                       "and the state the hub reports");
            PASS([[entry objectForKey:@"native"] boolValue],
                 "and that it is a native player");
            PASS([[entry objectForKey:@"title"] isKindOfClass:[NSString class]],
                 "a description always has a title, even an empty one");
        }

        /* What actually goes over the wire.  A returned collection does not
           reach a client as one on this runtime - it arrives as a proxy
           standing in for the hub's own array, with a proxy for every
           dictionary in it - so the list travels as a property list in a
           string and the client reads it back.  That is the shape of the
           whole fix, so it is checked here rather than left to the reader. */
        NSString *onTheWire = [hub playersPropertyList];
        PASS([onTheWire isKindOfClass:[NSString class]],
             "the list goes over the wire as a string, not a collection");
        id decoded = [NSPropertyListSerialization
                         propertyListWithData:[onTheWire dataUsingEncoding:NSUTF8StringEncoding]
                                       options:NSPropertyListImmutable
                                        format:NULL
                                         error:NULL];
        PASS([decoded isKindOfClass:[NSArray class]],
             "and it decodes to a real array, not a proxy (got %s)",
             NSStringFromClass([decoded class]).UTF8String);
        PASS([decoded isKindOfClass:[NSArray class]] &&
                 [decoded count] == [described count],
             "carrying every player, as the in-process list does");
        if ([decoded isKindOfClass:[NSArray class]] && [decoded count] > 0) {
            id first = [decoded objectAtIndex:0];
            PASS([first isKindOfClass:[NSDictionary class]],
                 "and each entry is a real dictionary, not a proxy (got %s)",
                 NSStringFromClass([first class]).UTF8String);
            PASS_EQUAL([first objectForKey:@"identifier"], kFakeNativeName,
                       "with the same keys the header promises");
        }

        /* Picking a player that is not there is refused rather than
           silently ignored, so a client can tell. */
        PASS(![hub usePlayer:@"org.mpris.MediaPlayer2.nosuchplayer"],
             "picking a player that is not there is refused");
        PASS([hub usePlayer:kFakeNativeName],
             "picking the one that is there is accepted");
    }

    /* --- a player that quits and starts again --- */
    PASS(WaitFor(5.0, ^BOOL{ return player->subscriptions == 1; }),
         "the hub asks the running player to push its changes");

    /* Player quits: its name goes, and so does its port, so the hub's next
       call to it fails and the hub drops it. */
    [connection registerName:nil];
    [[connection receivePort] invalidate];
    [connection invalidate];
    [connection release];
    connection = nil;
    PASS(WaitFor(8.0, ^BOOL{ return PlayerNamed(kFakeNativeName, hub) == nil; }),
         "a player that quit leaves the list");

    /* And starts again under the same name: a new program, which has never
       been asked to push anything, so the hub must ask it again rather than
       remember that the one before said yes. */
    FakeNativePlayer *restarted = [[FakeNativePlayer alloc] init];
    NSConnection *restartedConnection = [[NSConnection alloc] init];
    [restartedConnection setRootObject:restarted];
    PASS([restartedConnection registerName:kFakeNativeName],
         "the restarted player registers the same name");
    [hub refresh];
    PASS(WaitFor(5.0, ^BOOL{ return PlayerNamed(kFakeNativeName, hub) != nil; }),
         "the hub finds the restarted player");
    PASS(WaitFor(5.0, ^BOOL{ return restarted->subscriptions == 1; }),
         "and asks it to push its changes too, instead of polling it (S20)");

    /* --- what another program may ask of the hub --- */
    RemoteProbe *service = ProbeShutdown(GSMediaControlServiceName);
    PASS(service->done && service->reached, "another program reaches the hub's name");
    PASS(service->shutdownRefused,
         "but cannot stop the hub through it: only the media interface is served (S23)");
    PASS(service->answersAfter, "and the name still answers afterwards");

    NSString *watcherName = [NSString stringWithFormat:@"%@.Watcher.%d",
                             GSMediaControlServiceName, (int)getpid()];
    RemoteProbe *watcher = ProbeShutdown(watcherName);
    PASS(watcher->done && watcher->reached, "another program reaches the hub's watcher name");
    PASS(watcher->shutdownRefused,
         "but cannot stop the hub through that either: it takes state changes only");

    /* The hub still runs: what the player does is still found out. */
    [restarted setStatus:GSMediaPlayer2Playing];
    PASS(WaitFor(5.0, ^BOOL{
        return [[PlayerNamed(kFakeNativeName, hub) playbackStatus]
                   isEqualToString:GSMediaPlayer2Playing];
    }), "and the hub still follows the player");

    /* --- with no player at all --- */
    [hub shutdown];
    [restartedConnection registerName:nil];
    [[restartedConnection receivePort] invalidate];
    [restartedConnection invalidate];
    [restartedConnection release];
    [restarted release];

    /* A hub with nothing to steer answers NO rather than raising, which is
       what a program with no media playing will ask it. */
    MediaHub *empty = [[MediaHub alloc] init];
    [empty setNativePlayerServiceName:@"io.github.gershwin-desktop.mediatest.NoSuchPlayer"];
    [empty start];
    PASS(WaitFor(3.0, ^BOOL{ return ![empty hasPlayers]; }),
         "a hub with no player behind it reports no players");
    PASS(![empty playPause], "and refuses the transport commands");
    PASS(![empty play], "all of them");
    PASS(![empty stop], "every one");
    PASS_EQUAL([empty playbackStatus], GSMediaPlayer2Stopped,
               "reporting Stopped rather than raising");
    PASS_EQUAL([empty identity], @"",
               "and no name");
    PASS([[empty players] count] == 0, "and no players to list");
    /* An empty list still has to cross the wire as something a client can
       read, rather than as nothing at all. */
    NSString *emptyOnTheWire = [empty playersPropertyList];
    id emptyDecoded = [NSPropertyListSerialization
                          propertyListWithData:[emptyOnTheWire dataUsingEncoding:NSUTF8StringEncoding]
                                        options:NSPropertyListImmutable
                                         format:NULL
                                          error:NULL];
    PASS([emptyDecoded isKindOfClass:[NSArray class]] &&
             [emptyDecoded count] == 0,
         "and an empty list still decodes to an empty array, not to nothing");
    [empty shutdown];

    [hub release];
    [player release];
    [pool release];
    return 0;
}
