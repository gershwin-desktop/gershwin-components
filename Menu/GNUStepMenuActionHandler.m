/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GNUStepMenuActionHandler.h"
#import "GNUStepMenuIPC.h"
#import "GNUStepMenuImporter.h"
#import <Foundation/NSConnection.h>
#import <AppKit/NSMenuItem.h>

/* Send ports of GNUstep clients (keyed by clientName), not NSConnections: a
   connection receives its replies on the default receive port of the thread
   that created it, so a synchronous call such as rootProxy made on any other
   thread raises "Waiting for reply ... in wrong thread".  Connections made by
   the background probes therefore must never reach the main thread. */
static NSMutableDictionary *sendPortCache = nil;
static NSLock *sendPortCacheLock = nil;

/* Every connection made with a port, at most one per thread and client.  They
   are only kept, never used from here: a send port becomes invalid when the
   last connection that has sent something over it goes away, and the cache then
   had nothing to offer when the user opened a menu.  The connection a port came
   from alone is not enough, as it may never have sent anything.  Guarded by the
   same lock. */
static NSMutableDictionary *portKeepers = nil;

/* The main thread's root proxies.  Asking for one waits for the client's
   answer, while a oneway message through one that is kept waits for nothing. */
static NSMutableDictionary *rootProxies = nil;

/* When each client that is not answering was last waited for.  Without it a
   hung program would stop the menu bar at every click.  Guarded by the same
   lock as the ports. */
static NSMutableDictionary *silentSince = nil;

/* A client that runs again says so itself; this is for one that has nothing to
   say, because the window it was asked about is gone. */
static const NSTimeInterval SILENCE_LIMIT = 10.0;

/* The user chose an item, so it is worth waiting for a client that is busy. */
static const NSTimeInterval ACTION_LIMIT = 5.0;

@implementation GNUStepMenuActionHandler

+ (void)initialize
{
    if (self == [GNUStepMenuActionHandler class]) {
        sendPortCache = [[NSMutableDictionary alloc] init];
        portKeepers = [[NSMutableDictionary alloc] init];
        rootProxies = [[NSMutableDictionary alloc] init];
        silentSince = [[NSMutableDictionary alloc] init];
        sendPortCacheLock = [[NSLock alloc] init];
    }
}

/* Return a connection for the CALLING thread to a client whose port is
   cached, WITHOUT doing a name lookup, or nil if the client is not yet cached.
   The main-thread refresh path uses this so a blocking
   connectionWithRegisteredName: can never run on the main thread. */
+ (NSConnection *)existingConnectionForClient:(NSString *)clientName
{
    [sendPortCacheLock lock];
    NSPort *sendPort = [sendPortCache objectForKey:clientName];
    if (sendPort && ![sendPort isValid]) {
        [sendPortCache removeObjectForKey:clientName];
        [portKeepers removeObjectForKey:clientName];
        sendPort = nil;
    }
    [sendPortCacheLock unlock];
    if (!sendPort) return nil;

    /* Same receive port choice as connectionWithRegisteredName:, so this
       thread gets the very connection that lookup would have returned
       (NSConnection reuses the connection of a receive/send port pair). */
    NSPort *receivePort = [[NSConnection defaultConnection] receivePort];
    if (![receivePort isMemberOfClass:[sendPort class]]) {
        NSLog(@"GNUStepMenuActionHandler: cannot reach menu client %@: its %@ does not match this thread's %@",
              clientName, [sendPort class], [receivePort class]);
        return nil;
    }
    NSConnection *connection = [NSConnection connectionWithReceivePort:receivePort sendPort:sendPort];
    [sendPortCacheLock lock];
    if (connection && [sendPortCache objectForKey:clientName] == sendPort) {
        [[portKeepers objectForKey:clientName] addObject:connection];
    }
    [sendPortCacheLock unlock];
    return connection;
}

/* Record the port of a connection discovered by a background probe, so the
   main thread finds it cached and skips the blocking DO name lookup entirely. */
+ (void)cacheConnection:(NSConnection *)connection forClient:(NSString *)clientName
{
    NSPort *sendPort = [connection sendPort];
    if (!sendPort || !clientName) return;
    [sendPortCacheLock lock];
    NSPort *existing = [sendPortCache objectForKey:clientName];
    if (existing == nil || ![existing isValid]) {
        [sendPortCache setObject:sendPort forKey:clientName];
        [portKeepers setObject:[NSMutableSet setWithObject:connection] forKey:clientName];
    }
    [sendPortCacheLock unlock];
}

+ (BOOL)clientIsSilent:(NSString *)clientName
{
    [sendPortCacheLock lock];
    NSDate *since = [silentSince objectForKey:clientName];
    BOOL silent = since != nil && -[since timeIntervalSinceNow] < SILENCE_LIMIT;
    [sendPortCacheLock unlock];
    return silent;
}

+ (id)proxyForClient:(NSString *)clientName waitingAtMost:(NSTimeInterval)limit
{
    if ([self clientIsSilent:clientName]) return nil;
    return [self keptProxyForClient:clientName waitingAtMost:limit];
}

+ (id)keptProxyForClient:(NSString *)clientName waitingAtMost:(NSTimeInterval)limit
{
    id proxy = [rootProxies objectForKey:clientName];
    NSConnection *connection = [proxy connectionForProxy];
    if (proxy != nil && ![connection isValid]) {
        [rootProxies removeObjectForKey:clientName];
        proxy = nil;
    }
    if (proxy == nil) {
        connection = [self existingConnectionForClient:clientName];
    }
    /* -rootProxy waits for the reply timeout, which is for ever by default. */
    [connection setRequestTimeout:limit];
    [connection setReplyTimeout:limit];
    if (proxy == nil && connection != nil) {
        @try {
            proxy = [connection rootProxy];
        } @catch (NSException *e) {
            NSLog(@"GNUStepMenuActionHandler: menu client %@ does not answer: %@", clientName, [e reason]);
            [self clientDidNotAnswer:clientName forWindow:0];
            return nil;
        }
        if (proxy != nil) {
            /* Gives the proxy the signatures, which it would otherwise ask
               the client for. */
            [proxy setProtocolForProxy:@protocol(GSGNUstepMenuClient)];
            [rootProxies setObject:proxy forKey:clientName];
        }
    }
    return proxy;
}

+ (void)clientDidNotAnswer:(NSString *)clientName forWindow:(unsigned long)windowId
{
    [sendPortCacheLock lock];
    [silentSince setObject:[NSDate date] forKey:clientName];
    [sendPortCacheLock unlock];

    /* Oneway, so it waits in the client's queue; the menu the client then sends
       says that it runs again, and is up to date as well. */
    id proxy = [rootProxies objectForKey:clientName];
    @try {
        if (windowId != 0) {
            [(id<GSGNUstepMenuClient>)proxy requestMenuUpdateForWindow:@(windowId)];
        } else {
            [(id<GSGNUstepMenuClient>)proxy requestApplicationMenuUpdate];
        }
    } @catch (NSException *e) {
        NSLog(@"GNUStepMenuActionHandler: cannot ask menu client %@ for its menu: %@", clientName, [e reason]);
    }
}

+ (void)clientIsAlive:(NSString *)clientName
{
    [sendPortCacheLock lock];
    /* Clients push thousands of states per second; nearly always none is silent. */
    if ([silentSince count] > 0 && clientName != nil) {
        [silentSince removeObjectForKey:clientName];
    }
    [sendPortCacheLock unlock];
}

+ (void)performMenuAction:(id)sender
{
    
    /* Every early return below drops the user's menu action.  Log them all:
       a dropped action otherwise leaves no trace (in the UI tests the About
       box just never appears). */
    if (![sender isKindOfClass:[NSMenuItem class]]) {
        NSLog(@"GNUStepMenuActionHandler: dropping action: sender %@ is not an NSMenuItem", sender);
        return;
    }

    NSMenuItem *menuItem = (NSMenuItem *)sender;
    NSDictionary *info = [menuItem representedObject];
    
    NSDebugLLog(@"gwcomp", @"GNUStepMenuActionHandler: Menu item '%@' representedObject: %@", [menuItem title], info);
    
    if (![info isKindOfClass:[NSDictionary class]]) {
        NSLog(@"GNUStepMenuActionHandler: dropping '%@': missing action metadata", [menuItem title]);
        return;
    }

    NSString *clientName = [info objectForKey:@"clientName"];
    NSNumber *windowId = [info objectForKey:@"windowId"];
    NSArray *indexPath = [info objectForKey:@"indexPath"];

    NSDebugLLog(@"gwcomp", @"GNUStepMenuActionHandler: Extracted - clientName: %@, windowId: %@, indexPath: %@", clientName, windowId, indexPath);

    if (!clientName || !windowId || !indexPath) {
        NSLog(@"GNUStepMenuActionHandler: dropping '%@': incomplete action metadata %@", [menuItem title], info);
        return;
    }

    // Execute the IPC callback on the main thread to keep the NSConnection stable.
    // GNUstep DO requires connection/proxy traffic to run on the thread that
    // services the connection (the main run loop); sending from a GCD worker
    // thread silently fails and poisons the cached connection, which broke all
    // GNUstep menu actions when this was briefly moved to a background queue.
    // The oneway call is non-blocking, so this should not freeze Menu.app.
    NSDictionary *backgroundInfo = @{ @"clientName": clientName, @"windowId": windowId, @"indexPath": indexPath, @"menuItemTitle": [menuItem title] };
    [self _performMenuActionInBackground:backgroundInfo];
}

+ (void)_performMenuActionInBackground:(NSDictionary *)info
{
    NSString *clientName = info[@"clientName"];
    NSNumber *windowId = info[@"windowId"];
    NSArray *indexPath = info[@"indexPath"];
    NSString *menuItemTitle = info[@"menuItemTitle"];

    /* The displayed menu item may carry the client name of a PREVIOUS app
       instance (X reuses window IDs across relaunches).  Resolve the CURRENT
       client for the window from the importer - the authoritative mapping from
       the last accepted menu push - so actions reach the live process instead
       of silently targeting a dead one.  Fall back to the item's own name. */
    NSString *currentClient = [GNUStepMenuImporter currentClientNameForWindow:
      [windowId unsignedLongValue]];
    if ([currentClient length] > 0)
        clientName = currentClient;

    NSDebugLLog(@"gwcomp", @"GNUStepMenuActionHandler: Main thread - getting connection to client %@", clientName);

    /* Opening the menu has normally made the proxy, and the action is then
       only queued, also for a client that is busy. */
    id proxy = [self keptProxyForClient:clientName waitingAtMost:ACTION_LIMIT];
    /* The background probe may not have cached this client's port yet (a
       freshly relaunched app registers its MenuClient after Menu scanned).  The
       client pushed its menu, so it is alive and registered, but on a slow VM
       the name lookup can transiently fail; retry briefly so a menu action is
       not silently dropped (which made the About box never appear in the
       uitests). */
    for (int i = 0; i < 5 && proxy == nil && ![self clientIsSilent:clientName]; i++) {
        if (i > 0) {
            [NSThread sleepForTimeInterval:0.2];
        }
        @try {
            [self cacheConnection:[NSConnection connectionWithRegisteredName:clientName host:nil]
                        forClient:clientName];
        } @catch (NSException *e) {
            NSLog(@"GNUStepMenuActionHandler: cannot look up menu client %@: %@", clientName, [e reason]);
        }
        proxy = [self keptProxyForClient:clientName waitingAtMost:ACTION_LIMIT];
    }
    if (!proxy) {
        NSLog(@"GNUStepMenuActionHandler: dropping '%@' for window %@: menu client %@ cannot be reached",
              menuItemTitle, windowId, clientName);
        return;
    }

    @try {
        // The oneway modifier ensures this doesn't block waiting for a response
        NSDebugLLog(@"gwcomp", @"GNUStepMenuActionHandler: Calling activateMenuItemAtPath:forWindow: on proxy");
        [(id<GSGNUstepMenuClient>)proxy activateMenuItemAtPath:indexPath forWindow:windowId];
        NSDebugLLog(@"gwcomp", @"GNUStepMenuActionHandler: Call completed, dispatched action for menu item '%@'", menuItemTitle);
    }
    @catch (NSException *exception) {
        NSLog(@"GNUStepMenuActionHandler: dropping '%@': %@ sending it to menu client %@: %@",
              menuItemTitle, [exception name], clientName, [exception reason]);
    }
}

@end
