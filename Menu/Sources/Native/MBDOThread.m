/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBDOThread.h"
#include <math.h>
#include <pthread.h>

const NSTimeInterval MBDOThreadTimeout = 2.0;

/* Timers of the server name (ARCHITECTURE.md section 7). */
static const NSTimeInterval MBNameCheckPeriod = 30.0;

@interface MBDOThreadRunner : NSObject
+ (void)runBlock:(void (^)(void))block;
@end

/* One name the thread serves, with its registration state. */
@interface MBDOServed : NSObject
@property (nonatomic, strong) id root;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) void (^registered)(void);
@property (nonatomic, strong) NSConnection *server;
@property (nonatomic, assign) int attempt;
@property (nonatomic, assign) BOOL ok;
@end

/* Menu's crash handler gives a thread an alternate signal stack, so a stack
   overflow on it is reported (QUIRKS S38); weak, since the test tools
   that load this code have none. */
extern void MBCrashHandlerPrepareThread(void) __attribute__((weak));

@implementation MBDOServed
@end

@implementation MBDOThreadRunner
+ (void)runBlock:(void (^)(void))block
{
    @autoreleasepool {
        /* A raise left to the run loop would end the thread and with it
           every program's menus. */
        @try {
            block();
        } @catch (NSException *e) {
            NSLog(@"Menu: DO thread block raised %@: %@", [e name], [e reason]);
        }
    }
}
@end

@implementation MBDOThread
{
    NSThread *_thread;
    pthread_mutex_t _lock;
    pthread_cond_t _started;
    BOOL _ready;
    /* Only touched on the thread. */
    NSPort *_keepAlive;
    NSMutableArray *_served;
    NSMutableDictionary *_connections;
    NSMutableDictionary *_observers;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        pthread_mutex_init(&_lock, NULL);
        pthread_cond_init(&_started, NULL);
        _served = [NSMutableArray array];
        _connections = [NSMutableDictionary dictionary];
        _observers = [NSMutableDictionary dictionary];
        _thread = [[NSThread alloc] initWithTarget:self selector:@selector(threadMain:)
                                            object:nil];
        [_thread setName:@"Menu DO"];
        [_thread start];
        /* performSelector:onThread: needs the thread's run loop: a block
           given before it runs would be lost. */
        pthread_mutex_lock(&_lock);
        while (!_ready) {
            pthread_cond_wait(&_started, &_lock);
        }
        pthread_mutex_unlock(&_lock);
    }
    return self;
}

- (void)threadMain:(id)unused
{
    if (MBCrashHandlerPrepareThread != NULL) {
        MBCrashHandlerPrepareThread();
    }
    (void)unused;
    @autoreleasepool {
        /* A run loop without an input source returns at once and the
           thread would end; the port keeps it waiting. */
        _keepAlive = [NSPort port];
        [[NSRunLoop currentRunLoop] addPort:_keepAlive forMode:NSDefaultRunLoopMode];
        pthread_mutex_lock(&_lock);
        _ready = YES;
        pthread_cond_broadcast(&_started);
        pthread_mutex_unlock(&_lock);
    }
    for (;;) {
        @autoreleasepool {
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                     beforeDate:[NSDate distantFuture]];
        }
    }
}

- (void)perform:(void (^)(void))block
{
    if (block == nil) {
        return;
    }
    /* The default mode only: a block given while a request waits for its
       reply (NSConnectionReplyMode) runs after it, never inside it. */
    [MBDOThreadRunner performSelector:@selector(runBlock:) onThread:_thread
                           withObject:[block copy] waitUntilDone:NO
                                modes:@[ NSDefaultRunLoopMode ]];
}

- (void)perform:(void (^)(void))block afterDelay:(NSTimeInterval)delay
{
    void (^copied)(void) = [block copy];
    [self perform:^{
        [MBDOThreadRunner performSelector:@selector(runBlock:) withObject:copied
                               afterDelay:delay inModes:@[ NSDefaultRunLoopMode ]];
    }];
}

#pragma mark - The server

- (BOOL)nameLeadsHere:(MBDOServed *)served
{
    NSPort *port = nil;
    @try {
        port = [[NSPortNameServer systemDefaultPortNameServer] portForName:served.name];
    } @catch (NSException *e) {
        port = nil;
    }
    return port != nil && served.server != nil && [port isEqual:[served.server receivePort]];
}

/* A fresh connection each time: once a name is registered on a
   connection, registering it again there does nothing even when a name
   server restart lost it. */
- (BOOL)registerServer:(MBDOServed *)served
{
    [served.server invalidate];
    served.server = nil;
    NSConnection *connection = [[NSConnection alloc] initWithReceivePort:[NSPort port]
                                                                sendPort:nil];
    [connection setRootObject:served.root];
    BOOL registered = NO;
    @try {
        registered = [connection registerName:served.name];
    } @catch (NSException *e) {
        registered = NO;
    }
    if (!registered) {
        [connection invalidate];
        return NO;
    }
    served.server = connection;
    return YES;
}

- (BOOL)checkName:(MBDOServed *)served
{
    BOOL lost = ![self nameLeadsHere:served];
    served.ok = !lost || [self registerServer:served];
    BOOL all = YES;
    for (MBDOServed *each in _served) {
        all = all && each.ok;
    }
    _serving = all;
    /* Told only now, so whoever is told finds the thread serving. */
    if (lost && served.ok && served.registered != nil) {
        /* Not the main dispatch queue, which the run loop does not drain
           on every system (Q087). */
        [MBDOThreadRunner performSelectorOnMainThread:@selector(runBlock:)
                                           withObject:[served.registered copy]
                                        waitUntilDone:NO];
    }
    return served.ok;
}

- (void)checkNameNow
{
    [self perform:^{
        for (MBDOServed *served in self->_served) {
            [self checkName:served];
        }
    }];
}

/* One chain of timers per name: the backoff while the name cannot be had,
   then the periodic check. */
- (void)keepServing:(MBDOServed *)served
{
    BOOL ok = [self checkName:served];
    NSTimeInterval next = MBNameCheckPeriod;
    if (!ok) {
        served.attempt++;
        next = MIN(MBNameCheckPeriod, pow(2.0, served.attempt));
        NSLog(@"Menu: cannot register %@; trying again in %.0f s", served.name, next);
    } else {
        served.attempt = 0;
    }
    __weak MBDOThread *weakSelf = self;
    [MBDOThreadRunner performSelector:@selector(runBlock:)
                           withObject:^{ [weakSelf keepServing:served]; }
                           afterDelay:next inModes:@[ NSDefaultRunLoopMode ]];
}

- (void)serve:(id)root name:(NSString *)name registered:(void (^)(void))registered
{
    MBDOServed *served = [[MBDOServed alloc] init];
    served.root = root;
    served.name = name;
    served.registered = registered;
    [self perform:^{
        [self->_served addObject:served];
        [self keepServing:served];
    }];
}

#pragma mark - Connections to clients

- (NSConnection *)connectionTo:(NSString *)name died:(void (^)(void))died
{
    NSConnection *connection = _connections[name];
    if (connection != nil && [connection isValid]) {
        return connection;
    }
    [self dropConnectionTo:name];
    @try {
        connection = [NSConnection connectionWithRegisteredName:name host:nil];
    } @catch (NSException *e) {
        connection = nil;
    }
    if (connection == nil) {
        return nil;
    }
    [connection setRequestTimeout:MBDOThreadTimeout];
    /* rootProxy waits on the reply timeout, which is all but endless by
       default. */
    [connection setReplyTimeout:MBDOThreadTimeout];
    _connections[name] = connection;
    void (^gone)(void) = [died copy];
    __weak MBDOThread *weakSelf = self;
    _observers[name] = [[NSNotificationCenter defaultCenter]
        addObserverForName:NSConnectionDidDieNotification object:connection queue:nil
                usingBlock:^(NSNotification *note) {
                    (void)note;
                    [weakSelf perform:^{
                        [weakSelf dropConnectionTo:name];
                        if (gone != nil) {
                            gone();
                        }
                    }];
                }];
    return connection;
}

- (void)dropConnectionTo:(NSString *)name
{
    id observer = _observers[name];
    if (observer != nil) {
        [[NSNotificationCenter defaultCenter] removeObserver:observer];
        [_observers removeObjectForKey:name];
    }
    [_connections removeObjectForKey:name];
}

@end
