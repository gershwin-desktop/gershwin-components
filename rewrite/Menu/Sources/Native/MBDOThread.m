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

@implementation MBDOThreadRunner
+ (void)runBlock:(void (^)(void))block
{
    @autoreleasepool {
        /* A raise left to the run loop would end the thread and with it
           every program's menus. */
        @try {
            block();
        } @catch (NSException *e) {
            NSLog(@"MenuNext: DO thread block raised %@: %@", [e name], [e reason]);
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
    NSConnection *_server;
    id _root;
    NSString *_name;
    void (^_registered)(void);
    int _attempt;
    NSMutableDictionary *_connections;
    NSMutableDictionary *_observers;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        pthread_mutex_init(&_lock, NULL);
        pthread_cond_init(&_started, NULL);
        _connections = [NSMutableDictionary dictionary];
        _observers = [NSMutableDictionary dictionary];
        _thread = [[NSThread alloc] initWithTarget:self selector:@selector(threadMain:)
                                            object:nil];
        [_thread setName:@"MenuNext DO"];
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

- (BOOL)nameLeadsHere
{
    NSPort *port = nil;
    @try {
        port = [[NSPortNameServer systemDefaultPortNameServer] portForName:_name];
    } @catch (NSException *e) {
        port = nil;
    }
    return port != nil && _server != nil && [port isEqual:[_server receivePort]];
}

/* A fresh connection each time: once a name is registered on a
   connection, registering it again there does nothing even when a name
   server restart lost it. */
- (BOOL)registerServer
{
    [_server invalidate];
    _server = nil;
    NSConnection *connection = [[NSConnection alloc] initWithReceivePort:[NSPort port]
                                                                sendPort:nil];
    [connection setRootObject:_root];
    BOOL registered = NO;
    @try {
        registered = [connection registerName:_name];
    } @catch (NSException *e) {
        registered = NO;
    }
    if (!registered) {
        [connection invalidate];
        return NO;
    }
    _server = connection;
    if (_registered != nil) {
        /* Not the main dispatch queue, which the run loop does not drain
           on every system (Q087). */
        [MBDOThreadRunner performSelectorOnMainThread:@selector(runBlock:)
                                           withObject:[_registered copy] waitUntilDone:NO];
    }
    return YES;
}

- (BOOL)checkName
{
    BOOL ok = [self nameLeadsHere] || [self registerServer];
    _serving = ok;
    return ok;
}

- (void)checkNameNow
{
    [self perform:^{
        [self checkName];
    }];
}

/* One chain of timers: the backoff while the name cannot be had, then the
   periodic check. */
- (void)keepServing
{
    BOOL ok = [self checkName];
    NSTimeInterval next = MBNameCheckPeriod;
    if (!ok) {
        _attempt++;
        next = MIN(MBNameCheckPeriod, pow(2.0, _attempt));
        NSLog(@"MenuNext: cannot register %@; trying again in %.0f s", _name, next);
    } else {
        _attempt = 0;
    }
    __weak MBDOThread *weakSelf = self;
    [MBDOThreadRunner performSelector:@selector(runBlock:)
                           withObject:^{ [weakSelf keepServing]; }
                           afterDelay:next inModes:@[ NSDefaultRunLoopMode ]];
}

- (void)serve:(id)root name:(NSString *)name registered:(void (^)(void))registered
{
    [self perform:^{
        self->_root = root;
        self->_name = [name copy];
        self->_registered = [registered copy];
        [self keepServing];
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
