/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBMediaHub.h"
#import "MBMPRIS.h"
#import "MBDOThread.h"
#import "GSMediaPlayer2.h"
#import "GSMediaControl.h"
#import <objc/message.h>

NSString *const MediaHubChangedNotification = @"MediaHubChangedNotification";

NSDictionary *MBMediaCurrentPlayer(NSArray *players, NSString *picked)
{
    for (NSDictionary *player in players) {
        if ([player[@"identifier"] isEqual:picked]) {
            return player;
        }
    }
    for (NSDictionary *player in players) {
        if ([player[@"playbackStatus"] isEqual:GSMediaPlayer2Playing]) {
            return player;
        }
    }
    return [players firstObject];
}

NSString *MBMediaPlayersText(NSArray *players)
{
    NSData *data = nil;
    if ([players count] > 0) {
        data = [NSPropertyListSerialization dataWithPropertyList:players
                                                          format:NSPropertyListXMLFormat_v1_0
                                                         options:0 error:NULL];
    }
    if (data == nil) {
        return @"()";
    }
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

@implementation MediaPlayerEntry

- (instancetype)initWithPlayer:(NSDictionary *)player
{
    self = [super init];
    /* Into the read-only properties' variables, key by key. */
    [self setValuesForKeysWithDictionary:player];
    return self;
}

@end

@interface MBMediaHub ()
@property (atomic, readwrite, copy) NSArray *playerList;
@property (atomic, readwrite, copy) NSDictionary *current;
@end

static __weak MBMediaHub *MBSharedHub;

/* A native player's connection, on the DO thread. */
@interface MBNativeLink : NSObject
@property (nonatomic, strong) NSConnection *connection;
@property (nonatomic, strong) id proxy;
@property (nonatomic) BOOL subscribed;
@end

@implementation MBNativeLink
@end

@implementation MBMediaHub
{
    MBMPRIS *_mpris;
    MBDOThread *_thread;
    NSString *_serviceName;
    /* Main thread only: the native players' entries by name, and their
       names in the order they announced themselves. */
    NSMutableDictionary *_natives;
    NSMutableArray *_nativeOrder;
    NSString *_picked;
    /* DO thread only: the native players announced and not gone. */
    NSMutableDictionary *_links;
}

- (instancetype)initWithMPRIS:(MBMPRIS *)mpris thread:(MBDOThread *)thread
{
    self = [super init];
    if (self) {
        _mpris = mpris;
        _thread = thread;
        _natives = [NSMutableDictionary dictionary];
        _nativeOrder = [NSMutableArray array];
        _links = [NSMutableDictionary dictionary];
        _runLoopModes = @[ NSDefaultRunLoopMode ];
        _playerList = @[];
    }
    return self;
}

- (void)startServing:(NSString *)serviceName
{
    MBSharedHub = self;
    _serviceName = [serviceName copy];
    __weak MBMediaHub *weakSelf = self;
    _mpris.changed = ^{
        [weakSelf rebuild];
    };
    [_mpris start];
    /* The native players that run already say their names again once
       the service answers (GSMediaControlDidStartNotification). */
    [_thread serve:self name:serviceName registered:^{
        [[NSDistributedNotificationCenter defaultCenter]
            postNotificationName:GSMediaControlDidStartNotification
                          object:nil
                        userInfo:nil
              deliverImmediately:YES];
    }];
}

/* Main-thread work: at once on the main thread (the status item reads
   the result right after), from the DO thread through the run loop. */
- (void)onMain:(void (^)(void))block
{
    if ([NSThread isMainThread]) {
        block();
        return;
    }
    [self performSelectorOnMainThread:@selector(run:) withObject:[block copy] waitUntilDone:NO
                                modes:self.runLoopModes];
}

- (void)run:(void (^)(void))block
{
    block();
}

- (void)rebuild
{
    NSMutableArray *players = [NSMutableArray arrayWithArray:_mpris.players];
    for (NSString *name in _nativeOrder) {
        [players addObject:_natives[name]];
    }
    NSDictionary *current = MBMediaCurrentPlayer(players, _picked);
    /* A picked player that is gone is not waited for. */
    if (![current[@"identifier"] isEqual:_picked]) {
        _picked = nil;
    }
    BOOL changed = ![players isEqual:self.playerList]
                   || !(current == self.current || [current isEqual:self.current]);
    self.playerList = players;
    self.current = current;
    if (changed) {
        [[NSNotificationCenter defaultCenter] postNotificationName:MediaHubChangedNotification
                                                            object:self];
    }
}

- (BOOL)send:(NSString *)command
{
    NSDictionary *player = self.current;
    if (player == nil || ![MBMPRISCommands() containsObject:command]) {
        return NO;
    }
    NSString *name = player[@"identifier"];
    if ([player[@"native"] boolValue]) {
        [_thread perform:^{
            [self tell:command native:name];
        }];
    } else {
        [self onMain:^{
            [self->_mpris send:command to:name];
        }];
    }
    return YES;
}

#pragma mark The native players, on the DO thread

- (void)readNativesSoon
{
    [_thread perform:^{
        for (NSString *name in [self->_links allKeys]) {
            [self readNative:name];
        }
    }];
}

- (id)proxyForNative:(NSString *)name
{
    MBNativeLink *link = _links[name];
    if (link == nil) {
        return nil;
    }
    __weak MBMediaHub *weakSelf = self;
    NSConnection *connection = [_thread connectionTo:name died:^{
        [weakSelf nativeGone:name];
    }];
    if (connection == nil) {
        return nil;
    }
    if (connection != link.connection) {
        link.connection = connection;
        link.proxy = [connection rootProxy];
        [link.proxy setProtocolForProxy:@protocol(GSMediaPlayer2)];
        link.subscribed = NO;
    }
    return link.proxy;
}

- (void)nativeGone:(NSString *)name
{
    [_thread dropConnectionTo:name];
    [_links removeObjectForKey:name];
    [self take:nil native:name];
}

- (void)readNative:(NSString *)name
{
    NSDictionary *entry = nil;
    @try {
        id<GSMediaPlayer2> player = [self proxyForNative:name];
        if (player == nil) {
            [self nativeGone:name];
            return;
        }
        NSString *identity = [player identity];
        NSString *status = [player playbackStatus];
        if (![@[ GSMediaPlayer2Playing, GSMediaPlayer2Paused ] containsObject:status]) {
            status = GSMediaPlayer2Stopped;
        }
        entry = @{ @"identifier": name,
                   @"identity": [identity length] > 0 ? identity : name,
                   @"playbackStatus": status, @"title": @"", @"artist": @"",
                   @"native": @YES };
        /* By name: a connection cannot be sent over Distributed Objects
           here (Q357).  A player without the method would raise, so it is
           asked first. */
        MBNativeLink *link = _links[name];
        if (!link.subscribed && [(id)player respondsToSelector:@selector(subscribeWatcher:)]) {
            link.subscribed = [player subscribeWatcher:_serviceName];
        }
    } @catch (NSException *e) {
        [self nativeGone:name];
        return;
    }
    [self take:entry native:name];
}

- (void)tell:(NSString *)command native:(NSString *)name
{
    NSString *method = [[[command substringToIndex:1] lowercaseString]
                           stringByAppendingString:[command substringFromIndex:1]];
    SEL selector = NSSelectorFromString(method);
    @try {
        id player = [self proxyForNative:name];
        if (player == nil) {
            [self nativeGone:name];
            return;
        }
        /* One of the six commands without arguments (send:). */
        ((void (*)(id, SEL))(void (*)(void))objc_msgSend)(player, selector);
    } @catch (NSException *e) {
        /* The player quit meanwhile: the command is dropped (Q358). */
        [self nativeGone:name];
    }
}

- (void)take:(NSDictionary *)entry native:(NSString *)name
{
    [self onMain:^{
        NSDictionary *was = self->_natives[name];
        if (entry == was || [entry isEqual:was]) {
            return;
        }
        if (entry == nil) {
            [self->_natives removeObjectForKey:name];
            [self->_nativeOrder removeObject:name];
        } else {
            if (was == nil) {
                [self->_nativeOrder addObject:name];
            }
            self->_natives[name] = entry;
        }
        [self rebuild];
    }];
}

/* A native player's announcement (GSMediaControl's -addPlayer:), on the
   DO thread: only names of the native protocol, so a stray caller cannot
   make Menu connect anywhere else. */
- (oneway void)addPlayer:(bycopy NSString *)serviceName
{
    if (![serviceName isKindOfClass:[NSString class]]
        || ![serviceName hasPrefix:GSMediaPlayer2ServicePrefix]
        || [serviceName length] == [GSMediaPlayer2ServicePrefix length]) {
        return;
    }
    NSString *name = [serviceName copy];
    [_thread perform:^{
        if (self->_links[name] == nil) {
            self->_links[name] = [[MBNativeLink alloc] init];
        }
        [self readNative:name];
    }];
}

#pragma mark GSMediaControl, on the DO thread (and for the status item)

- (BOOL)play
{
    return [self send:@"Play"];
}

- (BOOL)pause
{
    return [self send:@"Pause"];
}

- (BOOL)playPause
{
    return [self send:@"PlayPause"];
}

- (BOOL)stop
{
    return [self send:@"Stop"];
}

- (BOOL)next
{
    return [self send:@"Next"];
}

- (BOOL)previous
{
    return [self send:@"Previous"];
}

- (BOOL)hasPlayers
{
    return [self.playerList count] > 0;
}

- (bycopy NSString *)playbackStatus
{
    return self.current[@"playbackStatus"] ?: GSMediaPlayer2Stopped;
}

- (bycopy NSString *)identity
{
    return self.current[@"identity"] ?: @"";
}

- (bycopy NSString *)playersPropertyList
{
    return MBMediaPlayersText(self.playerList);
}

- (BOOL)usePlayer:(bycopy NSString *)identifier
{
    return [self usePlayerWithIdentifier:identifier];
}

- (BOOL)usePlayerWithIdentifier:(NSString *)identifier
{
    if (![[self.playerList valueForKey:@"identifier"] containsObject:identifier]) {
        return NO;
    }
    NSString *picked = [identifier copy];
    [self onMain:^{
        self->_picked = picked;
        [self rebuild];
    }];
    return YES;
}

- (void)refresh
{
    [self onMain:^{
        [self->_mpris refresh];
    }];
    [self readNativesSoon];
}

/* A native player's push (GSMediaPlayer2's stateDidChange); it does not
   say which, and asking all of them is cheap. */
- (oneway void)stateDidChange
{
    [self readNativesSoon];
}

- (NSArray *)knownPlayers
{
    NSMutableArray *entries = [NSMutableArray array];
    for (NSDictionary *player in self.playerList) {
        [entries addObject:[[MediaPlayerEntry alloc] initWithPlayer:player]];
    }
    return entries;
}

- (id)currentPlayer
{
    NSDictionary *current = self.current;
    return current != nil ? [[MediaPlayerEntry alloc] initWithPlayer:current] : nil;
}

@end

@implementation MediaHub

+ (MBMediaHub *)sharedHub
{
    return MBSharedHub;
}

@end
