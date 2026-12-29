/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTMenuBridge.h"
#import "BTMenuStream.h"
#import "BTMenuWindow.h"
#import "BTWindowProcess.h"
#import "../../Menu/Sources/Common/GNUStepMenuIPC.h"

static NSString * const menuServerName = @"io.github.gershwin-desktop.MenuServer";
static NSString * const menuClientPrefix = @"io.github.gershwin-desktop.MenuClient.";

/* Menu waits 0.3 s for an answer, with everything else standing still. */
static const NSTimeInterval answerTime = 0.2;
/* An answer this young need not be asked for again. */
static const NSTimeInterval freshTime = 0.3;
/* For how long a window that did not answer is not waited for. */
static const NSTimeInterval silentTime = 3;
/* How long a menu may be open. */
static const NSTimeInterval openTime = 30;
/* Menu asks for the menus of the window in front ten times a second. */
static const NSTimeInterval introductionTime = 0.4;
static const NSTimeInterval menuCallTime = 0.5;
static const NSTimeInterval firstCheckInterval = 0.1;
static const NSTimeInterval checkInterval = 2;

static NSTimeInterval now(void)
{
    return [NSDate timeIntervalSinceReferenceDate];
}

static void complain(NSString *text)
{
    fprintf(stderr, "%s: %s\n", [[[NSProcessInfo processInfo] processName] UTF8String], [text UTF8String]);
}

@class BTMenuClient;

@interface BTMenuBridge (ClientRequests)
- (void)activatePath:(NSArray *)path inWindow:(unsigned int)xWindow;
- (void)showWindow:(unsigned int)xWindow;
- (NSArray *)statesOfWindow:(unsigned int)xWindow;
- (NSDictionary *)refreshedMenusOfWindow:(unsigned int)xWindow;
- (void)refreshWindowInFront;
- (void)sendAgain:(BTMenuWindow *)window;
@end

/* What Menu talks to. */
@interface BTMenuClient : NSObject <GSGNUstepMenuClient>
{
    BTMenuBridge *_bridge;
}
- (id)initWithBridge:(BTMenuBridge *)bridge;
@end

/* Menu looks for the menus of a window under the name of the process that
   owns the window. */
static NSString *clientName(NSNumber *process)
{
    return [menuClientPrefix stringByAppendingString:[process stringValue]];
}

@implementation BTMenuClient

- (id)initWithBridge:(BTMenuBridge *)bridge
{
    self = [super init];
    if (self != nil) {
        _bridge = bridge;
    }
    return self;
}

- (oneway void)activateMenuItemAtPath:(NSArray *)indexPath forWindow:(NSNumber *)windowId
{
    NSMutableArray *path = [NSMutableArray array];
    @try {
        for (NSUInteger i = 0; i < [indexPath count]; i++) {
            [path addObject:@([[indexPath objectAtIndex:i] unsignedIntegerValue])];
        }
    } @catch (NSException *exception) {
        complain([exception reason]);
        return;
    }
    [_bridge activatePath:path inWindow:[windowId unsignedIntValue]];
}

- (oneway void)requestMenuUpdateForWindow:(NSNumber *)windowId
{
    [_bridge showWindow:[windowId unsignedIntValue]];
}

/* The states Menu can still take before the menu opens. */
- (bycopy id)validateMenuStateForWindow:(NSNumber *)windowId
{
    return [_bridge statesOfWindow:[windowId unsignedIntValue]];
}

- (oneway void)requestApplicationMenuUpdate
{
}

- (bycopy id)refreshedMenuDataForWindow:(NSNumber *)windowId
{
    return [_bridge refreshedMenusOfWindow:[windowId unsignedIntValue]];
}

- (oneway void)menuBarDidBeginTracking
{
    [_bridge refreshWindowInFront];
}

@end

@implementation BTMenuBridge

- (id)initWithPrefix:(BTPrefix *)prefix programs:(NSString *)programs
{
    self = [super init];
    if (self != nil) {
        _prefix = [prefix retain];
        _programs = [programs copy];
        _helpers = [[NSMutableDictionary alloc] init];
        _windows = [[NSMutableDictionary alloc] init];
        _processes = [[NSMutableSet alloc] init];
        _introduced = [[NSMutableSet alloc] init];
        _waiting = [[NSMutableArray alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [self stop];
    [_prefix release];
    [_programs release];
    [_helpers release];
    [_windows release];
    [_processes release];
    [_introduced release];
    [_waiting release];
    [super dealloc];
}

- (NSString *)programFor:(NSString *)architecture
{
    return [_programs stringByAppendingPathComponent:
        [NSString stringWithFormat:@"MenuHelper%@.exe", architecture]];
}

- (void)checkAfter:(NSTimeInterval)interval
{
    [_timer invalidate];
    /* The timer keeps the bridge until -stop. */
    _timer = [NSTimer scheduledTimerWithTimeInterval:interval target:self selector:@selector(check:)
                                            userInfo:nil repeats:NO];
}

- (BOOL)startWithError:(NSError **)error
{
    for (NSString *architecture in @[@"64", @"32"]) {
        if (![[NSFileManager defaultManager] isReadableFileAtPath:[self programFor:architecture]]) {
            if (error != NULL) {
                *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadNoSuchFileError userInfo:
                    @{ NSLocalizedDescriptionKey: [NSString stringWithFormat:
                        NSLocalizedString(@"\"%@\" is missing.", @"Error with a path"),
                        [self programFor:architecture]] }];
            }
            return NO;
        }
    }
    _clientConnection = [[NSConnection alloc] init];
    [_clientConnection setRootObject:[[[BTMenuClient alloc] initWithBridge:self] autorelease]];
    /* What Menu sends along may be asked back from it. */
    [_clientConnection setRequestTimeout:menuCallTime];
    [_clientConnection setReplyTimeout:menuCallTime];
    _port = [[_clientConnection receivePort] retain];
    [self checkAfter:firstCheckInterval];
    return YES;
}

- (void)stop
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [_timer invalidate];
    _timer = nil;
    for (id helper in [_helpers allValues]) {
        if (helper != [NSNull null]) {
            [helper end];
        }
    }
    [_helpers removeAllObjects];
    [_waiting removeAllObjects];
    for (BTMenuWindow *window in [_windows allValues]) {
        [self unregisterWindow:window];
    }
    [_windows removeAllObjects];
    for (NSNumber *process in _processes) {
        [[NSPortNameServer systemDefaultPortNameServer] removePortForName:clientName(process)];
    }
    [_processes removeAllObjects];
    [self leaveMenu];
    [_clientConnection invalidate];
    [_clientConnection release];
    _clientConnection = nil;
    [_port release];
    _port = nil;
}

#pragma mark - Menu

/* Again after the name server was started anew, which knows no names then. */
- (BOOL)takeNameOfProcess:(NSNumber *)process
{
    NSPortNameServer *names = [NSPortNameServer systemDefaultPortNameServer];
    NSString *name = clientName(process);
    return [_processes containsObject:process] && [names portForName:name] != nil
        ? YES : [names registerPort:_port forName:name];
}

- (void)leaveMenu
{
    [[NSNotificationCenter defaultCenter] removeObserver:self name:NSConnectionDidDieNotification object:nil];
    [_menu release];
    _menu = nil;
    [_menuConnection invalidate];
    [_menuConnection release];
    _menuConnection = nil;
}

- (void)menuDied:(NSNotification *)notification
{
    (void)notification;
    [self loseMenu];
}

/* Without Menu nobody shows the menus, so the windows do it again. */
- (void)loseMenu
{
    [self leaveMenu];
    [_introduced removeAllObjects];
    for (BTMenuWindow *window in [_windows allValues]) {
        [window noteShown:nil];
        if ([window barHidden]) {
            [window setBarHidden:NO];
            [[window helper] send:[NSString stringWithFormat:@"show %u", [window number]]];
        }
    }
}

- (BOOL)findMenu
{
    if (_menu != nil) {
        return YES;
    }
    @try {
        /* A connection of its own: closing the shared one of this thread
           would end what else the launcher talks about. */
        NSPort *port = [[NSPortNameServer systemDefaultPortNameServer] portForName:menuServerName];
        if (port == nil) {
            return NO;
        }
        _menuConnection = [[NSConnection alloc] initWithReceivePort:_port sendPort:port];
        [_menuConnection setRequestTimeout:menuCallTime];
        [_menuConnection setReplyTimeout:menuCallTime];
        _menu = [[_menuConnection rootProxy] retain];
        [_menu setProtocolForProxy:@protocol(GSGNUstepMenuServer)];
    } @catch (NSException *exception) {
        complain([exception reason]);
    }
    if (_menu == nil) {
        [self leaveMenu];
        return NO;
    }
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(menuDied:)
                                                 name:NSConnectionDidDieNotification object:_menuConnection];
    return YES;
}

- (void)send:(NSDictionary *)data ofWindow:(BTMenuWindow *)window
{
    @try {
        [(id <GSGNUstepMenuServer>)_menu updateMenuForWindow:@([window xWindow]) menuData:data
                                                  clientName:clientName(@([window process]))];
    } @catch (NSException *exception) {
        complain([exception reason]);
        [self loseMenu];
    }
}

- (void)introduceWindow:(BTMenuWindow *)window
{
    [_introduced addObject:@([window process])];
    if ([_windows objectForKey:@([window number])] == window) {
        [self giveMenus:window];
    }
}

/* Gives Menu the window's menus as they are known, and has the bar inside
   the window put away when Menu has got them. */
- (void)giveMenus:(BTMenuWindow *)window
{
    NSDictionary *data = [window menuData];
    if (_menu == nil || ([data isEqual:[window shown]] && [window barHidden])) {
        return;
    }
    /* Menu keeps a way back to a program when it asks, not when it is told,
       and without one the first menu would open with old states. */
    if (![_introduced containsObject:@([window process])]) {
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(introduceWindow:) object:window];
        [self performSelector:@selector(introduceWindow:) withObject:window afterDelay:introductionTime];
        return;
    }
    /* Menu closes an open menu to put up one with other items.  It asks for
       them itself with the next press, and can exchange them then. */
    if (now() - [window pressedAt] < openTime && [window shown] != nil
        && ![[window answer] hasSameItemsAs:[window shownAnswer]]) {
        return;
    }
    if (![data isEqual:[window shown]]) {
        [window noteShown:data];
        [self send:data ofWindow:window];
    }
    @try {
        /* The menus were sent without waiting.  Menu answers this question
           only after it has taken them in. */
        if (![window barHidden]
            && [_menu respondsToSelector:@selector(updateMenuForWindow:menuData:clientName:)]) {
            [window setBarHidden:YES];
            [[window helper] send:[NSString stringWithFormat:@"hide %u", [window number]]];
        }
    } @catch (NSException *exception) {
        complain([exception reason]);
        [self loseMenu];
    }
}

/* Every two seconds: Menu or the name server may have been started anew. */
- (void)check:(NSTimer *)timer
{
    (void)timer;
    _timer = nil;
    BOOL running = [_prefix isRunning];
    if (running && [self findMenu]) {
        /* Not before the program: Wine would end without one to wait for. */
        [self startHelper:@"64"];
        for (NSNumber *process in _processes) {
            [self takeNameOfProcess:process];
        }
        for (BTMenuWindow *window in [_windows allValues]) {
            if (![window barHidden]) {
                [self giveMenus:window];
            }
        }
    }
    [self checkAfter:running ? checkInterval : firstCheckInterval];
}

#pragma mark - Windows

- (BTMenuWindow *)windowForXWindow:(unsigned int)xWindow
{
    for (BTMenuWindow *window in [_windows allValues]) {
        if ([window xWindow] == xWindow) {
            return window;
        }
    }
    return nil;
}

- (void)readWindow:(BTMenuWindow *)window
{
    /* A window with a dialog in front of it does not answer, and what is
       under way is as new as can be. */
    if (window == nil || ![window enabled] || [window serial] != 0) {
        return;
    }
    _lastSerial = _lastSerial == UINT32_MAX ? 1 : _lastSerial + 1;
    [window setSerial:_lastSerial];
    [[window helper] send:[NSString stringWithFormat:@"read %u %u", _lastSerial, [window number]]];
}

- (void)readWindowWithNumber:(NSNumber *)number
{
    [self readWindow:[_windows objectForKey:number]];
}

- (void)unregisterWindow:(BTMenuWindow *)window
{
    if (_menu == nil || [window shown] == nil) {
        return;
    }
    @try {
        [(id <GSGNUstepMenuServer>)_menu unregisterWindow:@([window xWindow])
                                               clientName:clientName(@([window process]))];
    } @catch (NSException *exception) {
        complain([exception reason]);
        [self loseMenu];
    }
}

- (void)forgetWindow:(BTMenuWindow *)window
{
    NSNumber *process = @([window process]);
    [[window retain] autorelease];
    [_windows removeObjectForKey:@([window number])];
    if (_menu != nil && [window shown] != nil && BTProcessOfWindow([window xWindow]) != 0) {
        /* The window is still there without its menus, and may get them
           back.  Menu would go on showing them if it was only told to
           forget them. */
        [self send:@{ @"title": @"", @"items": @[], @"authoritative": @YES } ofWindow:window];
    } else {
        [self unregisterWindow:window];
    }
    for (BTMenuWindow *other in [_windows allValues]) {
        if ([other process] == [window process]) {
            return;
        }
    }
    [[NSPortNameServer systemDefaultPortNameServer] removePortForName:clientName(process)];
    [_processes removeObject:process];
    [_introduced removeObject:process];
}

/* Nil when Menu could not find the menus of this window here. */
- (BTMenuWindow *)addWindow:(BTMenuEvent *)event helper:(BTMenuHelper *)helper
{
    pid_t process = BTProcessOfWindow([event xWindow]);
    if (process == 0) {
        return nil;
    }
    if (![_processes containsObject:@(process)]) {
        /* The name is taken when a second launcher runs in the same
           folder, which has the window then. */
        if (![self takeNameOfProcess:@(process)]) {
            return nil;
        }
        [_processes addObject:@(process)];
    }
    BTMenuWindow *window = [[[BTMenuWindow alloc] init] autorelease];
    [window setNumber:[event window]];
    [window setXWindow:[event xWindow]];
    [window setProcess:process];
    [window setHelper:helper];
    [_windows setObject:window forKey:@([event window])];
    return window;
}

/* YES when the event has menus that can be shown. */
- (BTMenuWindow *)takeAnswer:(BTMenuEvent *)event helper:(BTMenuHelper *)helper
{
    BTMenuWindow *window = [_windows objectForKey:@([event window])];
    if (window != nil && [window xWindow] != [event xWindow]) {
        [self forgetWindow:window];
        window = nil;
    }
    if ([window serial] == [event serial]) {
        [window setSerial:0];
    }
    if (![[event answer] isUsable]) {
        return nil;
    }
    if (window == nil) {
        window = [self addWindow:event helper:helper];
    }
    [window setAnswer:[event answer]];
    [window setEnabled:[event enabled]];
    [window setReadAt:now()];
    [window setSilentUntil:0];
    return window;
}

- (void)takeResult:(BTMenuEvent *)event
{
    BTMenuWindow *window = [_windows objectForKey:@([event window])];
    BOOL reading = window != nil && [window serial] == [event serial];
    if (reading) {
        [window setSerial:0];
        if ([[event result] isEqual:@"silent"]) {
            [window setSilentUntil:now() + silentTime];
        }
    } else if (window != nil) {
        [window setPressedAt:0];
        /* What was chosen may change the menus, also when it was refused
           because they had changed.  The program gets a moment for it. */
        [self performSelector:@selector(readWindowWithNumber:) withObject:@([event window]) afterDelay:0.3];
        if (![[event result] isEqual:@"ok"]) {
            complain([NSString stringWithFormat:@"menu item not chosen: %@", [event result]]);
        }
    }
}

- (void)handleEvent:(BTMenuEvent *)event helper:(BTMenuHelper *)helper
{
    BTMenuWindow *window = [_windows objectForKey:@([event window])];
    switch ([event kind]) {
    case BTMenuEventMenu:
        window = [self takeAnswer:event helper:helper];
        if (window != nil) {
            [self giveMenus:window];
        }
        break;
    case BTMenuEventGone:
        if (window != nil) {
            [self forgetWindow:window];
        }
        break;
    case BTMenuEventEnabled:
        if (window != nil) {
            [window setEnabled:[event enabled]];
            [window setPressedAt:0];
            [self giveMenus:window];
            [self readWindow:window];
        }
        break;
    case BTMenuEventActive:
        _active = [event window];
        [window setPressedAt:0];
        [self readWindow:window];
        break;
    case BTMenuEventOther:
        [self startHelper:@"32"];
        break;
    case BTMenuEventDone:
        [self takeResult:event];
        break;
    }
}

#pragma mark - Helpers

- (void)startHelper:(NSString *)architecture
{
    if ([_helpers objectForKey:architecture] != nil) {
        return;
    }
    NSError *error = nil;
    BTMenuHelper *helper = [[[BTMenuHelper alloc] initWithPrefix:_prefix
                                                         program:[self programFor:architecture]
                                                           owner:self
                                                           error:&error] autorelease];
    if (helper == nil) {
        complain([error localizedDescription]);
    }
    [_helpers setObject:helper ?: (id)[NSNull null] forKey:architecture];
}

/* The first event with this serial number; it is taken out of the row. */
- (BTMenuEvent *)waitingEventWithSerial:(unsigned int)serial
{
    for (NSArray *pair in _waiting) {
        BTMenuEvent *event = [pair objectAtIndex:1];
        if ([event serial] == serial) {
            [[event retain] autorelease];
            [_waiting removeObject:pair];
            return event;
        }
    }
    return nil;
}

/* One at a time: talking to Menu runs the run loop, in which Menu may ask
   back and more events may come. */
- (void)work
{
    if (_working) {
        return;
    }
    _working = YES;
    while ([_waiting count] > 0) {
        NSArray *pair = [[[_waiting objectAtIndex:0] retain] autorelease];
        [_waiting removeObjectAtIndex:0];
        [self handleEvent:[pair objectAtIndex:1] helper:[pair objectAtIndex:0]];
    }
    _working = NO;
}

- (void)helper:(BTMenuHelper *)helper didSend:(NSArray *)events
{
    for (BTMenuEvent *event in events) {
        [_waiting addObject:@[helper, event]];
    }
    [self work];
}

/* Not started again: whatever made it end would do so once more. */
- (void)helperDidEnd:(BTMenuHelper *)helper
{
    for (NSString *architecture in [_helpers allKeysForObject:helper]) {
        [_helpers setObject:[NSNull null] forKey:architecture];
    }
    for (BTMenuWindow *window in [_windows allValues]) {
        if ([window helper] == helper) {
            [self forgetWindow:window];
        }
    }
}

@end

@implementation BTMenuBridge (ClientRequests)

- (void)activatePath:(NSArray *)path inWindow:(unsigned int)xWindow
{
    BTMenuWindow *window = [self windowForXWindow:xWindow];
    NSString *command = [[window shownAnswer] commandForPath:path];
    if (command == nil) {
        complain([NSString stringWithFormat:@"no menu item at %@", [path componentsJoinedByString:@"."]]);
        return;
    }
    /* What was read before the command is old, however young it is. */
    [window setReadAt:0];
    _lastSerial = _lastSerial == UINT32_MAX ? 1 : _lastSerial + 1;
    [[window helper] send:[NSString stringWithFormat:@"choose %u %u %@", _lastSerial, [window number], command]];
}

- (void)showWindow:(unsigned int)xWindow
{
    BTMenuWindow *window = [self windowForXWindow:xWindow];
    /* Asked for because Menu does not have it, whatever was sent before. */
    [window noteShown:nil];
    if (window != nil) {
        [self introduceWindow:window];
    }
}

- (void)refreshWindowInFront
{
    BTMenuWindow *window = [_windows objectForKey:@(_active)];
    [window setPressedAt:now()];
    [self readWindow:window];
}

/* The window with its present menus, or those it had when it does not answer. */
- (BTMenuWindow *)readNowWindow:(unsigned int)xWindow
{
    BTMenuWindow *window = [[[self windowForXWindow:xWindow] retain] autorelease];
    if (window == nil) {
        return nil;
    }
    if (now() - [window readAt] > freshTime && now() > [window silentUntil]) {
        [self readWindow:window];
    }
    if ([window serial] != 0 && now() > [window silentUntil]) {
        /* What arrives meanwhile waits: Menu does not listen before it has
           this answer. */
        unsigned int serial = [window serial];
        BOOL worked = _working;
        BTMenuEvent *event = nil;
        NSDate *end = [NSDate dateWithTimeIntervalSinceNow:answerTime];
        _working = YES;
        while ((event = [self waitingEventWithSerial:serial]) == nil && [end timeIntervalSinceNow] > 0) {
            if (![[NSRunLoop currentRunLoop] runMode:BTMenuHelperAnswerMode beforeDate:end]) {
                break;
            }
        }
        _working = worked;
        if (event == nil) {
            [window setSilentUntil:now() + silentTime];
        } else if ([event kind] == BTMenuEventMenu) {
            [self takeAnswer:event helper:[window helper]];
        } else {
            [self takeResult:event];
        }
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(work) object:nil];
        [self performSelector:@selector(work) withObject:nil afterDelay:0];
    }
    return window;
}

- (NSArray *)statesOfWindow:(unsigned int)xWindow
{
    BTMenuWindow *window = [self readNowWindow:xWindow];
    return [[window answer] statesEnabled:[window enabled]];
}

- (NSDictionary *)refreshedMenusOfWindow:(unsigned int)xWindow
{
    BTMenuWindow *window = [self readNowWindow:xWindow];
    if (window == nil) {
        return nil;
    }
    NSDictionary *data = [window menuData];
    if ([data isEqual:[window shown]]) {
        return [NSDictionary dictionary];
    }
    [window noteShown:data];
    /* Menu exchanges the menus that have new items, and takes the states of
       the others only when it is sent them. */
    [self performSelector:@selector(sendAgain:) withObject:window afterDelay:0];
    return data;
}

- (void)sendAgain:(BTMenuWindow *)window
{
    if (_menu != nil && [window shown] != nil && [_windows objectForKey:@([window number])] == window) {
        /* Menu ignores what it has got before. */
        NSMutableDictionary *data = [NSMutableDictionary dictionaryWithDictionary:[window shown]];
        [data setObject:@([window readAt]) forKey:@"readAt"];
        [self send:data ofWindow:window];
    }
}

@end
