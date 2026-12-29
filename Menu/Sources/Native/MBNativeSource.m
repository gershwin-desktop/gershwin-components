/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBNativeSource.h"
#import "MBDOThread.h"
#import "MBMenuNode.h"
#import "MenuPushGate.h"
#import "MenuProcessLiveness.h"

NSString *const MBNativeServerName = @"io.github.gershwin-desktop.MenuServer";
NSString *const MBNativeClientPrefix = @"io.github.gershwin-desktop.MenuClient";

/* How long a press on the bar waits for the program's fresh menus, and how
   long a program that did not answer is not asked again (it may just be
   busy; what it sends ends this at once). */
static const NSTimeInterval MBPressWait = 0.3;
static const NSTimeInterval MBSilenceLimit = 10.0;

/* Deeper menus are malformed: no program nests menus this deep. */
static const NSUInteger MBNativeMaxDepth = 64;

@implementation MBNativeEvent

+ (instancetype)eventWithKind:(MBNativeEventKind)kind window:(unsigned long)window
                       client:(NSString *)client
{
    MBNativeEvent *event = [[self alloc] init];
    event->_kind = kind;
    event->_window = window;
    event->_client = [client copy];
    event->_pid = MBNativePIDOfClient(client);
    return event;
}

- (MBNativeEvent *)withMenu:(MBMenuNode *)menu triples:(NSArray *)triples toolkit:(BOOL)toolkit
{
    _menu = menu;
    _triples = [triples copy];
    _toolkit = toolkit;
    return self;
}

- (MBNativeEvent *)withTitle:(NSString *)title
{
    _title = [title copy];
    return self;
}

@end

pid_t MBNativePIDOfClient(NSString *client)
{
    NSString *last = [[client componentsSeparatedByString:@"."] lastObject];
    return (pid_t)MAX(0, [last intValue]);
}

static id Typed(NSDictionary *data, NSString *key, Class type)
{
    id value = data[key];
    return [value isKindOfClass:type] ? value : nil;
}

static MBMenuNode *ItemFromData(NSDictionary *item, unsigned long window, NSArray *path);

static NSArray *ItemsFromData(NSDictionary *data, unsigned long window, NSArray *path)
{
    NSMutableArray *nodes = [NSMutableArray array];
    NSArray *items = Typed(data, @"items", [NSArray class]);
    if ([path count] > MBNativeMaxDepth) {
        return nodes;
    }
    for (NSUInteger i = 0; i < [items count]; i++) {
        if ([items[i] isKindOfClass:[NSDictionary class]]) {
            [nodes addObject:ItemFromData(items[i], window, [path arrayByAddingObject:@(i)])];
        }
    }
    return nodes;
}

static MBMenuNode *ItemFromData(NSDictionary *item, unsigned long window, NSArray *path)
{
    if ([Typed(item, @"isSeparator", [NSNumber class]) boolValue]) {
        return [MBMenuNode separator];
    }
    NSNumber *enabled = Typed(item, @"enabled", [NSNumber class]);
    NSDictionary *submenu = Typed(item, @"submenu", [NSDictionary class]);
    NSMutableDictionary *images = [NSMutableDictionary dictionary];
    for (NSString *key in @[ @"image", @"onStateImage", @"mixedStateImage", @"offStateImage" ]) {
        images[key] = Typed(item, key, [NSData class]);
    }
    MBMenuNode *node = [[MBMenuNode alloc]
        initWithTitle:Typed(item, @"title", [NSString class])
                 role:submenu != nil ? MBMenuRoleSubmenu : MBMenuRoleItem
        keyEquivalent:Typed(item, @"keyEquivalent", [NSString class])
            modifiers:[Typed(item, @"keyEquivalentModifierMask", [NSNumber class])
                          unsignedIntegerValue]
              enabled:enabled != nil ? [enabled boolValue] : YES
                state:MBMenuStateFromAppKit([Typed(item, @"state", [NSNumber class]) integerValue])
             children:submenu != nil ? ItemsFromData(submenu, window, path) : nil
                token:submenu != nil ? nil
                                     : @{@"native": @YES, @"window": @(window), @"path": path}];
    NSString *submenuTitle = Typed(submenu, @"title", [NSString class]);
    BOOL viaMenu = [Typed(item, @"shortcutViaMenu", [NSNumber class]) boolValue];
    if ([images count] == 0 && !viaMenu
        && (submenuTitle == nil || [submenuTitle isEqualToString:node.title])) {
        return node;
    }
    return [node nodeWithSubmenuTitle:submenuTitle images:images shortcutViaMenu:viaMenu];
}

MBMenuNode *MBNativeMenuFromData(NSDictionary *data, unsigned long window)
{
    if (![data isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    return [MBMenuNode submenuWithTitle:Typed(data, @"title", [NSString class])
                                   role:MBMenuRoleSubmenu
                               children:ItemsFromData(data, window, @[])
                                  token:nil];
}

/* A value that arrived as a proxy (a sender built without the bycopy
   protocol) is copied in one walk; everything else is used as it is. */
static id Local(id value)
{
    if (value == nil || ![value isProxy]) {
        return value;
    }
    @try {
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:value
                                                                  format:NSPropertyListBinaryFormat_v1_0
                                                                 options:0 error:NULL];
        return data != nil ? [NSPropertyListSerialization propertyListWithData:data
                                                                       options:NSPropertyListImmutable
                                                                        format:NULL error:NULL]
                           : nil;
    } @catch (NSException *e) {
        return nil;
    }
}

@interface MBNativeSource ()
- (void)pushHeldMenu:(NSDictionary *)data window:(unsigned long)window client:(NSString *)client
                kind:(MBNativeEventKind)kind;
@end

@implementation MBNativeSource
{
    MBDOThread *_thread;
    NSString *_serverName;
    NSString *_prefix;
    NSDictionary *_gates;
    /* The events on their way to the main thread, oldest first; guarded by
       itself. */
    NSMutableArray *_events;
    /* The programs that let a request wait in vain, each with the time;
       guarded by itself. */
    NSMutableDictionary *_silent;
    /* The programs a press asked that have yet to answer: the next press
       does not wait for them again; guarded by itself. */
    NSMutableSet *_unanswered;
    /* Main thread: a press has just asked, tracking need not ask again. */
    BOOL _askedAtPress;
    /* Only touched on the DO thread. */
    NSMutableSet *_watched;
    NSMutableSet *_withoutRefresh;
    /* Fetching a root proxy waits for the program, so each is kept: what is
       sent to a busy program then only waits in its queue. */
    NSMutableDictionary *_proxies;
}

- (instancetype)initWithThread:(MBDOThread *)thread serverName:(NSString *)name
                  clientPrefix:(NSString *)prefix
{
    self = [super init];
    if (self) {
        _thread = thread;
        _serverName = [name copy];
        _prefix = [prefix copy];
        _runLoopModes = @[ NSDefaultRunLoopMode ];
        _ignoredPID = getpid();
        _watched = [NSMutableSet set];
        _withoutRefresh = [NSMutableSet set];
        _proxies = [NSMutableDictionary dictionary];
        _events = [NSMutableArray array];
        _silent = [NSMutableDictionary dictionary];
        _unanswered = [NSMutableSet set];
        /* Menus every 100 ms per window or program, states every 50 ms
           (Q108): often enough to follow a program, seldom enough that a
           program pushing in a loop does not keep the bar busy. */
        _gates = @{
            @"windowMenu": [[MenuPushGate alloc] initWithInterval:0.1],
            @"windowState": [[MenuPushGate alloc] initWithInterval:0.05],
            @"applicationMenu": [[MenuPushGate alloc] initWithInterval:0.1],
            @"applicationState": [[MenuPushGate alloc] initWithInterval:0.05],
        };
    }
    return self;
}

- (void)startWithRegistered:(void (^)(void))registered
{
    [_thread serve:self name:_serverName registered:registered];
}

- (NSString *)clientForPID:(pid_t)pid
{
    return [NSString stringWithFormat:@"%@.%d", _prefix, (int)pid];
}

/* On the main thread: everything that has arrived, in its order.  One at a
   time, since handling one may end up here again. */
- (void)deliverEvents
{
    for (;;) {
        MBNativeEvent *event = nil;
        @synchronized (_events) {
            event = [_events firstObject];
            if (event == nil) {
                return;
            }
            [_events removeObjectAtIndex:0];
        }
        [self.delegate nativeSource:self didReceive:event];
    }
}

- (void)post:(MBNativeEvent *)event
{
    @synchronized (_events) {
        [_events addObject:event];
    }
    [self performSelectorOnMainThread:@selector(deliverEvents) withObject:nil waitUntilDone:NO
                                modes:self.runLoopModes];
}

- (BOOL)isSilent:(NSString *)client
{
    @synchronized (_silent) {
        NSDate *since = _silent[client];
        return since != nil && -[since timeIntervalSinceNow] < MBSilenceLimit;
    }
}

- (void)setSilent:(BOOL)silent client:(NSString *)client
{
    @synchronized (_silent) {
        if (silent) {
            _silent[client] = [NSDate date];
        } else {
            [_silent removeObjectForKey:client];
        }
    }
}

/* On the DO thread: the client's connection is kept from its first push,
   so its death is noticed (Q110) and an activation needs no lookup
   (Q123). */
- (void)watch:(NSString *)client
{
    if ([_watched containsObject:client]) {
        return;
    }
    [_watched addObject:client];
    __weak MBNativeSource *weakSelf = self;
    [_thread perform:^{
        [weakSelf connectionTo:client];
    }];
}

- (NSConnection *)connectionTo:(NSString *)client
{
    __weak MBNativeSource *weakSelf = self;
    MBDOThread *thread = _thread;
    NSConnection *connection = [thread connectionTo:client died:^{
        [weakSelf clientGone:client];
    }];
    if (connection == nil && !MenuProcessIsAlive(MBNativePIDOfClient(client))) {
        [self clientGone:client];
    }
    return connection;
}

/* On the DO thread. */
- (void)clientGone:(NSString *)client
{
    [_watched removeObject:client];
    [_withoutRefresh removeObject:client];
    [_proxies removeObjectForKey:client];
    [self setSilent:NO client:client];
    [self post:[MBNativeEvent eventWithKind:MBNativeEventClientGone window:0 client:client]];
}

/* Whether a push from source of kind may go on now; one that must wait is
   offered again when its interval ends, unless a newer one came. */
- (BOOL)gate:(NSString *)kind source:(id<NSCopying>)source again:(void (^)(void))again
{
    MenuPushGate *gate = _gates[kind];
    NSUInteger ticket = 0;
    NSTimeInterval delay = 0;
    if ([gate offerPushFrom:source at:MenuPushGateNow() ticket:&ticket delay:&delay]
        == MenuPushApplyNow) {
        return YES;
    }
    [_thread perform:^{
        if ([gate ticket:ticket isLatestFrom:source]) {
            again();
        }
    } afterDelay:delay];
    return NO;
}

/* The checked arguments of a push, or nil to drop it. */
- (NSString *)clientOf:(id)clientName
{
    NSString *client = [clientName isKindOfClass:[NSString class]] ? Local(clientName) : nil;
    if ([client length] == 0 || MBNativePIDOfClient(client) == self.ignoredPID) {
        return nil;
    }
    return [NSString stringWithString:client];
}

- (void)pushMenu:(id)menuData window:(unsigned long)window client:(id)clientName
           kind:(MBNativeEventKind)kind
{
    NSString *client = [self clientOf:clientName];
    NSDictionary *data = Local(menuData);
    if (client == nil || ![data isKindOfClass:[NSDictionary class]]) {
        return;
    }
    [self setSilent:NO client:client];
    BOOL states = kind == MBNativeEventStates;
    NSString *gate = window != 0 ? (states ? @"windowState" : @"windowMenu")
                                 : (states ? @"applicationState" : @"applicationMenu");
    id<NSCopying> source = window != 0 ? (id<NSCopying>)@(window) : (id<NSCopying>)client;
    __weak MBNativeSource *weakSelf = self;
    if (![self gate:gate source:source again:^{
            [weakSelf pushHeldMenu:data window:window client:client kind:kind];
        }]) {
        return;
    }
    MBNativeEvent *event = [MBNativeEvent eventWithKind:kind window:window client:client];
    [self post:[event withMenu:MBNativeMenuFromData(data, window) triples:nil
                       toolkit:[Typed(data, @"authoritative", [NSNumber class]) boolValue]]];
    [self watch:client];
}

/* On the DO thread: a push the gate held comes up to 0.1 s later, when its
   program may have crashed and been forgotten; offered then, it would
   register the dead program's window again and its menus could stay on
   the bar (QUIRKS S39).  So the program is checked first, as before a request. */
- (void)pushHeldMenu:(NSDictionary *)data window:(unsigned long)window client:(NSString *)client
                kind:(MBNativeEventKind)kind
{
    if (!MenuProcessIsAlive(MBNativePIDOfClient(client))) {
        [_thread dropConnectionTo:client];
        [self clientGone:client];
        return;
    }
    [self pushMenu:data window:window client:client kind:kind];
}

static unsigned long WindowOf(id windowId)
{
    return [windowId isKindOfClass:[NSNumber class]] ? [windowId unsignedLongValue] : 0;
}

#pragma mark - GSGNUstepMenuServer (on the DO thread)

- (oneway void)updateMenuForWindow:(bycopy NSNumber *)windowId
                          menuData:(bycopy NSDictionary *)menuData
                        clientName:(bycopy NSString *)clientName
{
    if (WindowOf(windowId) != 0) {
        [self pushMenu:menuData window:WindowOf(windowId) client:clientName
                  kind:MBNativeEventMenu];
    }
}

- (oneway void)updateMenuEnabledStatesForWindow:(bycopy NSNumber *)windowId
                                       menuData:(bycopy NSDictionary *)menuData
                                     clientName:(bycopy NSString *)clientName
{
    if (WindowOf(windowId) != 0) {
        [self pushMenu:menuData window:WindowOf(windowId) client:clientName
                  kind:MBNativeEventStates];
    }
}

- (oneway void)unregisterWindow:(bycopy NSNumber *)windowId
                     clientName:(bycopy NSString *)clientName
{
    NSString *client = [self clientOf:clientName];
    if (client != nil && WindowOf(windowId) != 0) {
        [self post:[MBNativeEvent eventWithKind:MBNativeEventUnregister
                                         window:WindowOf(windowId) client:client]];
    }
}

- (oneway void)updateMenuForApplication:(bycopy NSDictionary *)menuData
                             clientName:(bycopy NSString *)clientName
{
    [self pushMenu:menuData window:0 client:clientName kind:MBNativeEventMenu];
}

- (oneway void)updateApplicationMenuEnabledStates:(bycopy NSDictionary *)menuData
                                        clientName:(bycopy NSString *)clientName
{
    [self pushMenu:menuData window:0 client:clientName kind:MBNativeEventStates];
}

- (oneway void)unregisterApplication:(bycopy NSString *)clientName
{
    NSString *client = [self clientOf:clientName];
    if (client != nil) {
        [self post:[MBNativeEvent eventWithKind:MBNativeEventUnregister window:0 client:client]];
    }
}

- (oneway void)blinkMenuTitle:(bycopy NSString *)title clientName:(bycopy NSString *)clientName
{
    NSString *client = [self clientOf:clientName];
    NSString *text = [title isKindOfClass:[NSString class]] ? Local(title) : nil;
    if (client != nil && [text length] > 0) {
        [self post:[[MBNativeEvent eventWithKind:MBNativeEventBlink window:0 client:client]
                       withTitle:text]];
    }
}

#pragma mark - Requests (queued on the DO thread)

/* On the DO thread. */
- (id)proxyOf:(NSString *)client connection:(NSConnection *)connection
{
    NSDistantObject *proxy = _proxies[client];
    if (proxy == nil || [proxy connectionForProxy] != connection) {
        proxy = [connection rootProxy];
        [proxy setProtocolForProxy:@protocol(GSGNUstepMenuClient)];
        _proxies[client] = proxy;
    }
    return proxy;
}

/* On the DO thread: client let a request wait in vain.  It is asked for its
   menus oneway, which waits in its queue: the answer says that it runs
   again and is up to date as well. */
- (void)clientDidNotAnswer:(NSString *)client window:(unsigned long)window
{
    [self setSilent:YES client:client];
    id<GSGNUstepMenuClient> proxy = _proxies[client];
    if (window != 0) {
        [proxy requestMenuUpdateForWindow:@(window)];
    } else {
        [proxy requestApplicationMenuUpdate];
    }
}

/* Runs body with the client's proxy on the DO thread; a failure is
   logged with what, never raised. */
- (void)withClient:(NSString *)client window:(unsigned long)window what:(NSString *)what
              body:(void (^)(id proxy))body
{
    if (client == nil || MBNativePIDOfClient(client) == self.ignoredPID) {
        return;
    }
    __weak MBNativeSource *weakSelf = self;
    [_thread perform:^{
        MBNativeSource *source = weakSelf;
        /* A message port notices a closed peer only by a reply that
           fails; a oneway send to it is lost without a word.  So the
           program is checked before anything is asked of it (Q110). */
        if (!MenuProcessIsAlive(MBNativePIDOfClient(client))) {
            [source->_thread dropConnectionTo:client];
            [source clientGone:client];
            return;
        }
        NSConnection *connection = [source connectionTo:client];
        if (connection == nil) {
            NSLog(@"Menu: dropping %@: %@ cannot be reached", what, client);
            return;
        }
        @try {
            body([source proxyOf:client connection:connection]);
        } @catch (NSException *e) {
            NSLog(@"Menu: dropping %@ for %@: %@ %@", what, client, [e name], [e reason]);
            if ([[e name] isEqualToString:NSInvalidArgumentException]
                && [what isEqualToString:@"the submenu refresh"]) {
                /* Only a client that does not know the method is left
                   alone; a timeout says nothing about it. */
                [source->_withoutRefresh addObject:client];
            } else if ([[e name] isEqualToString:NSPortTimeoutException]) {
                [source clientDidNotAnswer:client window:window];
            }
        }
    }];
}

- (void)requestMenuForWindow:(unsigned long)window pid:(pid_t)pid
{
    if (window == 0 || pid <= 0) {
        return;
    }
    [self withClient:[self clientForPID:pid] window:window what:@"the menu request" body:^(id proxy) {
        [(id<GSGNUstepMenuClient>)proxy requestMenuUpdateForWindow:@(window)];
    }];
}

- (void)activate:(MBMenuNode *)item client:(NSString *)client
{
    NSDictionary *token = [item.token isKindOfClass:[NSDictionary class]] ? item.token : nil;
    NSArray *path = token[@"path"];
    NSNumber *window = token[@"window"];
    if (path == nil || window == nil || client == nil) {
        NSLog(@"Menu: dropping \"%@\": it names no program", item.title);
        return;
    }
    NSString *what = [NSString stringWithFormat:@"\"%@\" (window %@, path %@)", item.title,
                                                window, [path componentsJoinedByString:@"."]];
    [self withClient:client window:[window unsignedLongValue] what:what body:^(id proxy) {
        [(id<GSGNUstepMenuClient>)proxy activateMenuItemAtPath:path forWindow:window];
    }];
}

/* One of the requests of an opening menu; one more to a program that left
   the last without an answer would hold up the others' again. */
- (void)ask:(NSString *)client window:(unsigned long)window what:(NSString *)what
       body:(void (^)(MBNativeSource *source, id proxy))body
{
    __weak MBNativeSource *weakSelf = self;
    [self withClient:client window:window what:what body:^(id proxy) {
        MBNativeSource *source = weakSelf;
        if (source != nil && ![source isSilent:client]) {
            body(source, proxy);
        }
    }];
}

- (void)askForOpeningMenusOf:(unsigned long)window client:(NSString *)client
{
    [self withClient:client window:window what:@"the tracking notice" body:^(id proxy) {
        [(id<GSGNUstepMenuClient>)proxy menuBarDidBeginTracking];
    }];
    if (window != 0) {
        [self ask:client window:window what:@"the submenu refresh"
             body:^(MBNativeSource *source, id proxy) {
            if ([source->_withoutRefresh containsObject:client]) {
                return;
            }
            NSDictionary *data = Local([(id<GSGNUstepMenuClient>)proxy
                                           refreshedMenuDataForWindow:@(window)]);
            if ([data isKindOfClass:[NSDictionary class]] && [data count] > 0) {
                MBNativeEvent *event = [MBNativeEvent eventWithKind:MBNativeEventMenu
                                                             window:window client:client];
                [source post:[event withMenu:MBNativeMenuFromData(data, window) triples:nil
                                     toolkit:[Typed(data, @"authoritative", [NSNumber class])
                                                 boolValue]]];
            }
        }];
    }
    /* After the refresh: the code that fills a menu often only enables or
       disables its items. */
    [self ask:client window:window what:@"the state request"
         body:^(MBNativeSource *source, id proxy) {
        id triples = Local([(id<GSGNUstepMenuClient>)proxy validateMenuStateForWindow:@(window)]);
        if ([triples isKindOfClass:[NSArray class]]) {
            MBNativeEvent *event = [MBNativeEvent eventWithKind:MBNativeEventFlatStates
                                                         window:window client:client];
            [source post:[event withMenu:nil triples:triples toolkit:NO]];
        }
    }];
}

/* The bar names whatever program is shown; a DBusMenu program (a bus name)
   is no client of this source: asking it finds no object-service
   connection, and it would be declared dead and its menus dropped. */
- (BOOL)isClient:(NSString *)client
{
    return [client hasPrefix:[_prefix stringByAppendingString:@"."]];
}

- (void)menuBarPressedForWindow:(unsigned long)window client:(NSString *)client
{
    if (![self isClient:client] || [self isSilent:client]) {
        return;
    }
    _askedAtPress = YES;
    @synchronized (_unanswered) {
        if ([_unanswered containsObject:client]) {
            return;
        }
        [_unanswered addObject:client];
    }
    [self askForOpeningMenusOf:window client:client];
    __weak MBNativeSource *weakSelf = self;
    dispatch_semaphore_t answered = dispatch_semaphore_create(0);
    [_thread perform:^{
        [weakSelf openingAnswered:client];
        dispatch_semaphore_signal(answered);
    }];
    dispatch_semaphore_wait(answered, dispatch_time(DISPATCH_TIME_NOW,
                                                    (int64_t)(MBPressWait * NSEC_PER_SEC)));
    [self deliverEvents];
}

- (void)openingAnswered:(NSString *)client
{
    @synchronized (_unanswered) {
        [_unanswered removeObject:client];
    }
}

- (void)menuBarBeganTrackingForWindow:(unsigned long)window client:(NSString *)client
{
    BOOL asked = _askedAtPress;
    _askedAtPress = NO;
    if (!asked && [self isClient:client]) {
        [self askForOpeningMenusOf:window client:client];
    }
}

@end
