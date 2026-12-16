/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A stand-in for a native player (Player): it serves GSMediaPlayer2 over
 * Distributed Objects under a name, takes the transport commands, and
 * tells the watcher a hub subscribed by name of every change.  It makes no
 * sound.  Switches are user defaults, given as -name VALUE:
 *
 *   -serviceName NAME   the name it registers (Player's by default)
 *   -identity TEXT      what it calls itself ("Native Player")
 *   -status S           Playing, Paused or Stopped (Stopped)
 *   -old YES            a player from before subscribeWatcher:, which it
 *                       does not have
 *   -announce YES       asks the media control service for a refresh once
 *                       it serves, as Player does
 *
 * stdout, one line each: "ready", "command METHOD", "subscribed NAME",
 * "told NAME".  stdin, one line each: "status S", "quit".
 */

#import <Foundation/Foundation.h>
#import "GSMediaControl.h"

static void Say(NSString *line)
{
    printf("%s\n", [line UTF8String]);
    fflush(stdout);
}

@interface StandInPlayer : NSObject
@property (nonatomic, copy) NSString *status;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *watcher;
@end

@implementation StandInPlayer

- (void)become:(NSString *)status
{
    if ([status isEqualToString:self.status]) {
        return;
    }
    self.status = status;
    if (self.watcher == nil) {
        return;
    }
    @try {
        id watcher = [NSConnection rootProxyForConnectionWithRegisteredName:self.watcher
                                                                       host:nil];
        [watcher setProtocolForProxy:@protocol(GSMediaPlayer2)];
        [(id<GSMediaPlayer2>)watcher stateDidChange];
        Say([@"told " stringByAppendingString:self.watcher]);
    } @catch (NSException *e) {
        self.watcher = nil;
    }
}

- (void)command:(NSString *)method status:(NSString *)status
{
    Say([@"command " stringByAppendingString:method]);
    [self become:status];
}

- (void)play
{
    [self command:@"play" status:GSMediaPlayer2Playing];
}

- (void)pause
{
    [self command:@"pause" status:GSMediaPlayer2Paused];
}

- (void)playPause
{
    [self command:@"playPause"
           status:[self.status isEqualToString:GSMediaPlayer2Playing] ? GSMediaPlayer2Paused
                                                                       : GSMediaPlayer2Playing];
}

- (void)stop
{
    [self command:@"stop" status:GSMediaPlayer2Stopped];
}

- (void)next
{
    [self command:@"next" status:self.status];
}

- (void)previous
{
    [self command:@"previous" status:self.status];
}

- (bycopy NSString *)playbackStatus
{
    return self.status;
}

- (bycopy NSString *)identity
{
    return self.name;
}

- (BOOL)pauseForClient:(bycopy NSString *)client
{
    return NO;
}

- (BOOL)resumeForClient:(bycopy NSString *)client
{
    return NO;
}

@end

@interface SubscribingPlayer : StandInPlayer
@end

@implementation SubscribingPlayer

- (BOOL)subscribeWatcher:(bycopy NSString *)serviceName
{
    self.watcher = serviceName;
    Say([@"subscribed " stringByAppendingString:serviceName]);
    return YES;
}

@end

@interface Input : NSObject
@property (nonatomic, strong) StandInPlayer *player;
@end

@implementation Input

- (void)read:(NSNotification *)note
{
    NSData *data = [note userInfo][NSFileHandleNotificationDataItem];
    if ([data length] == 0) {
        return;
    }
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        if ([line isEqualToString:@"quit"]) {
            exit(0);
        }
        if ([line hasPrefix:@"status "]) {
            [self.player become:[line substringFromIndex:7]];
        }
    }
    [[note object] readInBackgroundAndNotify];
}

@end

int main(void)
{
    @autoreleasepool {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        StandInPlayer *player = [defaults boolForKey:@"old"] ? [[StandInPlayer alloc] init]
                                                             : [[SubscribingPlayer alloc] init];
        player.name = [defaults stringForKey:@"identity"] ?: @"Native Player";
        player.status = [defaults stringForKey:@"status"] ?: GSMediaPlayer2Stopped;
        NSString *name = [defaults stringForKey:@"serviceName"] ?: GSMediaPlayer2PlayerServiceName;
        NSConnection *connection = [[NSConnection alloc] init];
        [connection setRootObject:player];
        if (![connection registerName:name]) {
            fprintf(stderr, "native-player: cannot register %s\n", [name UTF8String]);
            return 1;
        }
        Input *input = [[Input alloc] init];
        input.player = player;
        NSFileHandle *stdinHandle = [NSFileHandle fileHandleWithStandardInput];
        [[NSNotificationCenter defaultCenter] addObserver:input selector:@selector(read:)
                                                     name:NSFileHandleReadCompletionNotification
                                                   object:stdinHandle];
        [stdinHandle readInBackgroundAndNotify];
        if ([defaults boolForKey:@"announce"]) {
            @try {
                [GSMediaControlProxy() refresh];
            } @catch (NSException *e) {
                Say(@"no media control service");
            }
        }
        Say(@"ready");
        [[NSRunLoop currentRunLoop] run];
    }
    return 0;
}
