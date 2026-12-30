/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GSMediaPlayer2.h"
#import "GSMediaControl.h"

#include <unistd.h>

// Player answers at once or not at all: a media player is either running
// or it is not, and a client waiting longer only holds up whatever it was
// doing (Whisper's dictation service blocks on this call).
static const NSTimeInterval kRequestTimeout = 3.0;

// The players this process paused, by name, until +resumePlayer.
static NSMutableArray *pausedServices = nil;

@implementation GSMediaPlayer2Server

+ (NSString *)serviceNameForThisProcess
{
    return [NSString stringWithFormat:@"%@%@.%d", GSMediaPlayer2ServicePrefix,
            [[NSProcessInfo processInfo] processName], (int)getpid()];
}

- (id)initWithPlayer:(id<GSMediaPlayer2>)aPlayer
{
    if ((self = [super init]) != nil) {
        player = aPlayer;
    }
    return self;
}

- (void)dealloc
{
    [self stop];
    [controlName release];
    [super dealloc];
}

- (void)setControlServiceName:(NSString *)name
{
    [controlName autorelease];
    controlName = [name copy];
}

- (NSString *)serviceName
{
    return serviceName;
}

- (BOOL)start
{
    if (connection != nil) {
        return YES;
    }
    NSString *name = [[self class] serviceNameForThisProcess];
    NSConnection *served = [[NSConnection alloc] init];
    [served setRootObject:player];
    BOOL registered = NO;
    @try {
        registered = [served registerName:name];
    } @catch (NSException *e) {
        NSLog(@"GSMediaPlayer2: cannot register %@: %@", name, e);
    }
    if (!registered) {
        [served invalidate];
        [served release];
        return NO;
    }
    /* Also while an alert or a menu is open, so neither stalls Menu or a
       client that asked for silence.  NSRunLoopCommonModes would not do
       it: GNUstep runs no loop in that mode.  The modes by their values
       (NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode), so a player
       without AppKit can use this too. */
    [served addRequestMode:@"NSModalPanelRunLoopMode"];
    [served addRequestMode:@"NSEventTrackingRunLoopMode"];
    connection = served;
    serviceName = [name copy];
    [[NSDistributedNotificationCenter defaultCenter] addObserver:self
                                                        selector:@selector(controlDidStart:)
                                                            name:GSMediaControlDidStartNotification
                                                          object:nil];
    [self announce];
    return YES;
}

- (void)stop
{
    if (connection == nil) {
        return;
    }
    [[NSDistributedNotificationCenter defaultCenter] removeObserver:self];
    @try {
        [connection registerName:nil];
    } @catch (NSException *e) {
    }
    [connection invalidate];
    [connection release];
    connection = nil;
    [serviceName release];
    serviceName = nil;
}

- (void)controlDidStart:(NSNotification *)note
{
    [self announce];
}

- (void)announce
{
    if (serviceName == nil) {
        return;
    }
    @try {
        id<GSMediaControl> control = GSMediaControlProxyNamed(controlName ?: GSMediaControlServiceName);
        if ([(id)control respondsToSelector:@selector(addPlayer:)]) {
            [control addPlayer:serviceName];
        }
    } @catch (NSException *e) {
        /* Menu is not running or went away; it asks again when it
           starts (GSMediaControlDidStartNotification). */
    }
}

@end

@implementation GSMediaPlayer2Client

+ (NSString *)clientToken
{
    static NSString *token = nil;
    if (token == nil) {
        token = [[NSString alloc] initWithFormat:@"%@-%d",
                 [[NSProcessInfo processInfo] processName], (int)getpid()];
    }
    return token;
}

+ (id<GSMediaPlayer2>)proxyForService:(NSString *)name
{
    if ([name length] == 0) {
        return nil;
    }
    @try {
        NSDistantObject *proxy =
            [NSConnection rootProxyForConnectionWithRegisteredName:name host:nil];
        if (proxy == nil) {
            return nil;   // no player of that name is running
        }
        [proxy setProtocolForProxy:@protocol(GSMediaPlayer2)];
        NSConnection *connection = [proxy connectionForProxy];
        [connection setRequestTimeout:kRequestTimeout];
        [connection setReplyTimeout:kRequestTimeout];
        // The same client can ask from more than one thread (a service
        // entry point runs on a connection thread of its own)
        [connection enableMultipleThreads];
        return (id<GSMediaPlayer2>)proxy;
    } @catch (NSException *e) {
        NSLog(@"GSMediaPlayer2: cannot reach %@: %@", name, e);
        return nil;
    }
}

+ (NSArray *)playerServiceNames
{
    NSMutableArray *names = [NSMutableArray array];
    NSArray *players = nil;
    @try {
        players = GSMediaControlPlayers(GSMediaControlProxy());
    } @catch (NSException *e) {
        return names;
    }
    for (NSDictionary *each in players) {
        NSString *identifier = [each objectForKey:@"identifier"];
        if ([[each objectForKey:@"native"] boolValue] && [identifier isKindOfClass:[NSString class]]
            && [identifier hasPrefix:GSMediaPlayer2ServicePrefix]) {
            [names addObject:identifier];
        }
    }
    return names;
}

+ (BOOL)pausePlayer
{
    NSString *token = [self clientToken];
    if (pausedServices == nil) {
        pausedServices = [[NSMutableArray alloc] init];
    }
    for (NSString *name in [self playerServiceNames]) {
        if ([pausedServices containsObject:name]) {
            continue;
        }
        @try {
            id<GSMediaPlayer2> remote = [self proxyForService:name];
            if (remote != nil && [remote pauseForClient:token]) {
                [pausedServices addObject:name];
            }
        } @catch (NSException *e) {
            NSLog(@"GSMediaPlayer2: %@ did not answer: %@", name, e);
        }
    }
    return [pausedServices count] > 0;
}

+ (BOOL)resumePlayer
{
    NSString *token = [self clientToken];
    BOOL resumed = NO;
    for (NSString *name in pausedServices) {
        @try {
            id<GSMediaPlayer2> remote = [self proxyForService:name];
            if (remote != nil && [remote resumeForClient:token]) {
                resumed = YES;
            }
        } @catch (NSException *e) {
            NSLog(@"GSMediaPlayer2: %@ did not answer: %@", name, e);
        }
    }
    [pausedServices removeAllObjects];
    return resumed;
}

@end
