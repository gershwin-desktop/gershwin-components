/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBMediaHub.h"
#import "MBMPRIS.h"
#import "MBDOThread.h"
#import "GSMediaPlayer2.h"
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

@implementation MBMediaHub
{
    MBMPRIS *_mpris;
    MBDOThread *_thread;
    NSString *_nativeName;
    NSString *_serviceName;
    /* Main thread only. */
    NSDictionary *_native;
    NSString *_picked;
    /* DO thread only. */
    NSConnection *_nativeConnection;
    id _nativeProxy;
    BOOL _subscribed;
}

- (instancetype)initWithMPRIS:(MBMPRIS *)mpris thread:(MBDOThread *)thread
                   nativeName:(NSString *)name
{
    self = [super init];
    if (self) {
        _mpris = mpris;
        _thread = thread;
        _nativeName = [name copy];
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
    [_thread serve:self name:serviceName registered:nil];
    [self readNativeSoon];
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
    if (_native != nil) {
        [players addObject:_native];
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
    if ([player[@"native"] boolValue]) {
        [_thread perform:^{
            [self tellNative:command];
        }];
    } else {
        NSString *name = player[@"identifier"];
        [self onMain:^{
            [self->_mpris send:command to:name];
        }];
    }
    return YES;
}

#pragma mark The native player, on the DO thread

- (void)readNativeSoon
{
    [_thread perform:^{
        [self readNative];
    }];
}

- (id)nativeProxy
{
    __weak MBMediaHub *weakSelf = self;
    NSConnection *connection = [_thread connectionTo:_nativeName died:^{
        [weakSelf nativeGone];
    }];
    if (connection != _nativeConnection) {
        _nativeConnection = connection;
        _nativeProxy = [connection rootProxy];
        [_nativeProxy setProtocolForProxy:@protocol(GSMediaPlayer2)];
        _subscribed = NO;
    }
    return _nativeProxy;
}

- (void)nativeGone
{
    [_thread dropConnectionTo:_nativeName];
    _nativeConnection = nil;
    _nativeProxy = nil;
    [self takeNative:nil];
}

- (void)readNative
{
    NSDictionary *entry = nil;
    @try {
        id<GSMediaPlayer2> player = [self nativeProxy];
        if (player != nil) {
            NSString *identity = [player identity];
            NSString *status = [player playbackStatus];
            if (![@[ GSMediaPlayer2Playing, GSMediaPlayer2Paused ] containsObject:status]) {
                status = GSMediaPlayer2Stopped;
            }
            entry = @{ @"identifier": _nativeName,
                       @"identity": [identity length] > 0 ? identity : @"Player",
                       @"playbackStatus": status, @"title": @"", @"artist": @"",
                       @"native": @YES };
            /* By name: a connection cannot be sent over Distributed
               Objects here (Q357).  A player without the method would
               raise, so it is asked first. */
            if (!_subscribed && [(id)player respondsToSelector:@selector(subscribeWatcher:)]) {
                _subscribed = [player subscribeWatcher:_serviceName];
            }
        }
    } @catch (NSException *e) {
        [self nativeGone];
        return;
    }
    [self takeNative:entry];
}

- (void)tellNative:(NSString *)command
{
    NSString *method = [[[command substringToIndex:1] lowercaseString]
                           stringByAppendingString:[command substringFromIndex:1]];
    SEL selector = NSSelectorFromString(method);
    @try {
        id player = [self nativeProxy];
        if (player == nil) {
            [self takeNative:nil];
            return;
        }
        /* One of the six commands without arguments (send:). */
        ((void (*)(id, SEL))(void (*)(void))objc_msgSend)(player, selector);
    } @catch (NSException *e) {
        /* The player quit meanwhile: the command is dropped (Q358). */
        [self nativeGone];
    }
}

- (void)takeNative:(NSDictionary *)entry
{
    [self onMain:^{
        if (entry != self->_native && ![entry isEqual:self->_native]) {
            self->_native = entry;
            [self rebuild];
        }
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
    [self readNativeSoon];
}

/* The native player's push (GSMediaPlayer2's stateDidChange). */
- (oneway void)stateDidChange
{
    [self readNativeSoon];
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
