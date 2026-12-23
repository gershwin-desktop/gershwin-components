/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBDBusMenuSource.h"
#import "MBDBus.h"
#import "MBDBusMenuLayout.h"
#import "MBDBusRegistry.h"
#import "MBMenuNode.h"
#include <X11/Xatom.h>
#include <time.h>

NSString *const MBDBusMenuRegistrarName = @"com.canonical.AppMenu.Registrar";
static NSString *const MBRegistrarPath = @"/com/canonical/AppMenu/Registrar";
static NSString *const MBMenuInterface = @"com.canonical.dbusmenu";
static NSString *const MBBusName = @"org.freedesktop.DBus";
static NSString *const MBNoReply = @"org.freedesktop.DBus.Error.NoReply";

/* Readings refused while a program has not exported yet (Q155): the
   backoff's attempts, and the interval while the window is in front (the
   old Menu's await tick asked as often). */
enum { MBLateExportAttempts = 5 };
static const NSTimeInterval MBLateExportInterval = 0.05;

static NSTimeInterval MBNow(void)
{
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (NSTimeInterval)now.tv_sec + (NSTimeInterval)now.tv_nsec / 1e9;
}
/* How long an opening menu waits for each answer of its program, for the
   change an answer may announce (Firefox answers at once and fills the
   menu when it draws its next frame), and how long a program that let it
   wait in vain is not waited for again. */
static const NSTimeInterval MBOpeningReplyWait = 0.5;
static const NSTimeInterval MBOpeningChangeWait = 0.1;
static const NSTimeInterval MBSilenceLimit = 10.0;
/* Activations kept while a reading is in flight. */
enum { MBWaitingLimit = 4 };

static NSString *const MBRegistrarXML =
    @"<!DOCTYPE node PUBLIC \"-//freedesktop//DTD D-BUS Object Introspection 1.0//EN\"\n"
    @"\"http://www.freedesktop.org/standards/dbus/1.0/introspect.dtd\">\n"
    @"<node><interface name=\"org.freedesktop.DBus.Introspectable\">"
    @"<method name=\"Introspect\"><arg name=\"xml_data\" type=\"s\" direction=\"out\"/></method>"
    @"</interface><interface name=\"com.canonical.AppMenu.Registrar\">"
    @"<method name=\"RegisterWindow\"><arg name=\"windowId\" type=\"u\" direction=\"in\"/>"
    @"<arg name=\"menuObjectPath\" type=\"o\" direction=\"in\"/></method>"
    @"<method name=\"UnregisterWindow\"><arg name=\"windowId\" type=\"u\" direction=\"in\"/></method>"
    @"<method name=\"GetMenuForWindow\"><arg name=\"windowId\" type=\"u\" direction=\"in\"/>"
    @"<arg name=\"service\" type=\"s\" direction=\"out\"/>"
    @"<arg name=\"menuObjectPath\" type=\"o\" direction=\"out\"/></method>"
    @"</interface></node>";

@interface MBDBusMenuEvent ()
@property (nonatomic, readwrite) MBDBusMenuEventKind kind;
@property (nonatomic, readwrite) unsigned long window;
@property (nonatomic, readwrite, copy) NSString *client;
@property (nonatomic, readwrite) pid_t pid;
@property (nonatomic, readwrite, strong) MBMenuNode *menu;
@end

@implementation MBDBusMenuEvent
@end

@implementation MBDBusMenuSource {
    MBDBus *_bus;
    MBDBusRegistry *_registry;
    MBDBusShortcutMemory *_shortcuts;
    BOOL _rebuildingSiblings;
    /* unique name -> pid, asked once per program */
    NSMutableDictionary *_pids;
    /* The window in front, as the last focus report named it. */
    unsigned long _front;
}

- (instancetype)initWithBus:(MBDBus *)bus
{
    if ((self = [super init])) {
        _bus = bus;
        _registry = [[MBDBusRegistry alloc] init];
        _shortcuts = [[MBDBusShortcutMemory alloc] init];
        _pids = [NSMutableDictionary dictionary];
        _runLoopModes = @[ NSDefaultRunLoopMode ];
        _lateExportWait = 10.0;
    }
    return self;
}

- (void)dealloc
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
}

#pragma mark - Starting

- (void)start
{
    __weak MBDBusMenuSource *weakSelf = self;
    [_bus exportPath:MBRegistrarPath handler:^BOOL(MBDBusMessage *call) {
        return [weakSelf handleRegistrarCall:call];
    }];
    [_bus addMatch:@{ @"interface": MBMenuInterface, @"member": @"LayoutUpdated" }
           handler:^(MBDBusMessage *signal) {
               [weakSelf layoutUpdated:signal];
           }];
    [_bus addMatch:@{ @"interface": MBMenuInterface, @"member": @"ItemsPropertiesUpdated" }
           handler:^(MBDBusMessage *signal) {
               [weakSelf propertiesUpdated:signal];
           }];
    /* Without arg0prefix, which the bus refuses for a plain arg0 (Q348). */
    [_bus addMatch:@{ @"sender": MBBusName, @"interface": MBBusName, @"member": @"NameOwnerChanged" }
           handler:^(MBDBusMessage *signal) {
               [weakSelf nameOwnerChanged:signal.arguments];
           }];
    for (NSString *member in @[ @"NameAcquired", @"NameLost" ]) {
        [_bus addMatch:@{ @"sender": MBBusName, @"member": member, @"arg0": MBDBusMenuRegistrarName }
               handler:^(MBDBusMessage *signal) {
                   [weakSelf registrarOwned:[member isEqualToString:@"NameAcquired"]];
               }];
    }
    _bus.disconnected = ^{
        [weakSelf busLost];
    };
    /* Taken over from another owner, and handed over to a newer Menu (the
       old Menu's flags); while another holds it, the bus queues us. */
    [_bus requestName:MBDBusMenuRegistrarName flags:0x1 | 0x2 reply:^(unsigned result) {
        [weakSelf registrarOwned:result == 1 || result == 4];
    }];
    if (self.xCommand != nil) {
        self.xCommand(^(Display *display) {
            MBDBusMenuAnnounce(display);
        });
    }
}

- (void)registrarOwned:(BOOL)owned
{
    if (owned != _ownsRegistrar) {
        NSLog(owned ? @"MenuNext: serving the global menu registrar"
                    : @"MenuNext: another program serves the global menu registrar");
    }
    _ownsRegistrar = owned;
}

- (void)busLost
{
    NSMutableSet *clients = [NSMutableSet set];
    for (MBDBusRegistration *registration in [_registry forgetAll]) {
        [clients addObject:[self clientOf:registration]];
    }
    for (NSString *client in clients) {
        [self post:MBDBusMenuEventClientGone window:0 client:client pid:0 menu:nil];
    }
    _ownsRegistrar = NO;
}

#pragma mark - Events

- (void)post:(MBDBusMenuEventKind)kind window:(unsigned long)window client:(NSString *)client
         pid:(pid_t)pid menu:(MBMenuNode *)menu
{
    MBDBusMenuEvent *event = [[MBDBusMenuEvent alloc] init];
    event.kind = kind;
    event.window = window;
    event.client = client;
    event.pid = pid;
    event.menu = menu;
    [self.delegate dbusMenuSource:self didReceive:event];
}

- (NSString *)clientOf:(MBDBusRegistration *)registration
{
    return registration.owner ?: registration.service;
}

/* The registration's menus, once the program's pid is known (asked once
   per program; a bus that does not say gives 0). */
- (void)postMenuOf:(MBDBusRegistration *)registration
{
    NSString *client = [self clientOf:registration];
    NSNumber *pid = _pids[client];
    if (pid == nil && [client hasPrefix:@":"]) {
        __weak MBDBusMenuSource *weakSelf = self;
        [_bus call:MBBusName path:@"/org/freedesktop/DBus" interface:MBBusName
            method:@"GetConnectionUnixProcessID" signature:@"s" arguments:@[ client ]
             reply:^(MBDBusMessage *reply, NSString *error) {
                 MBDBusMenuSource *me = weakSelf;
                 id answer = [reply.arguments firstObject];
                 if (me == nil) {
                     return;
                 }
                 /* A program that left meanwhile was forgotten with its
                    pid; kept now, its entry would stay for good. */
                 if (![me->_registry isCurrent:registration]) {
                     return;
                 }
                 me->_pids[client] = [answer isKindOfClass:[NSNumber class]] ? answer : @0;
                 [me postMenuOf:registration];
             }];
        return;
    }
    registration.pid = (pid_t)[pid intValue];
    NSUInteger known = _shortcuts.changes;
    MBMenuNode *menu = MBDBusMenuFromLayout(registration.layout, client, registration.path,
                                            _shortcuts);
    if (menu != nil) {
        [self post:MBDBusMenuEventMenu window:registration.window client:client
               pid:registration.pid menu:menu];
    }
    /* This window taught Menu shortcuts another window of the program
       left out (Chromium leaves some out of some windows); that window's
       menus were built before and would keep showing none until it is
       read again, which may be never. */
    if (_shortcuts.changes != known && !_rebuildingSiblings) {
        _rebuildingSiblings = YES;
        for (MBDBusRegistration *other in [_registry registrationsOfClient:client]) {
            if (other != registration && other.layout != nil) {
                [self postMenuOf:other];
            }
        }
        _rebuildingSiblings = NO;
    }
}

#pragma mark - The registrar

- (BOOL)handleRegistrarCall:(MBDBusMessage *)call
{
    NSArray *arguments = call.arguments;
    id first = [arguments firstObject];
    unsigned long window = [first isKindOfClass:[NSNumber class]] ? [first unsignedLongValue] : 0;
    if ([call.interface isEqualToString:@"org.freedesktop.DBus.Introspectable"]
        && [call.member isEqualToString:@"Introspect"]) {
        [call reply:@"s" arguments:@[ MBRegistrarXML ]];
        return YES;
    }
    if (call.interface != nil && ![call.interface isEqualToString:MBDBusMenuRegistrarName]) {
        return NO;
    }
    if ([call.member isEqualToString:@"RegisterWindow"] && [arguments count] >= 2
        && [arguments[1] isKindOfClass:[NSString class]]) {
        [call reply:nil arguments:nil];
        [self registerWindow:window service:call.sender path:arguments[1] owner:call.sender];
        return YES;
    }
    if ([call.member isEqualToString:@"UnregisterWindow"] && [arguments count] >= 1) {
        [call reply:nil arguments:nil];
        MBDBusRegistration *gone = [_registry unregisterWindow:window sender:call.sender];
        if (gone != nil) {
            [self post:MBDBusMenuEventUnregister window:window client:[self clientOf:gone]
                   pid:gone.pid menu:nil];
        }
        return YES;
    }
    if ([call.member isEqualToString:@"GetMenuForWindow"] && [arguments count] >= 1) {
        MBDBusRegistration *registration = [_registry registrationForWindow:window];
        [call reply:@"so" arguments:@[ registration.service ?: @"", registration.path ?: @"/" ]];
        return YES;
    }
    return NO;
}

- (void)registerWindow:(unsigned long)window service:(NSString *)service path:(NSString *)path
                 owner:(NSString *)owner
{
    MBDBusRegistration *replaced = nil;
    MBDBusRegistration *registration = [_registry registerWindow:window service:service path:path
                                                           owner:owner replaced:&replaced];
    if (registration == nil) {
        return;
    }
    /* Another program on a reused window id: the old menus must not stay
       on the bar while the new ones are read (Q151). */
    if (replaced != nil && ![[self clientOf:replaced] isEqualToString:[self clientOf:registration]]) {
        [self post:MBDBusMenuEventUnregister window:window client:[self clientOf:replaced]
               pid:replaced.pid menu:nil];
    }
    /* Tools that look for a window's menu in its X properties find what
       the program told only the registrar (the old Menu writes them for
       Chromium and Firefox). */
    if (owner != nil && [path hasPrefix:@"/com/canonical/menu"] && self.xCommand != nil) {
        self.xCommand(^(Display *display) {
            Atom serviceAtom = XInternAtom(display, "_KDE_NET_WM_APPMENU_SERVICE_NAME", False);
            Atom pathAtom = XInternAtom(display, "_KDE_NET_WM_APPMENU_OBJECT_PATH", False);
            XChangeProperty(display, (Window)window, serviceAtom, XA_STRING, 8, PropModeReplace,
                            (const unsigned char *)[service UTF8String],
                            (int)strlen([service UTF8String]));
            XChangeProperty(display, (Window)window, pathAtom, XA_STRING, 8, PropModeReplace,
                            (const unsigned char *)[path UTF8String], (int)strlen([path UTF8String]));
            XFlush(display);
        });
    }
    if (window == _front) {
        registration.eagerUntil = MBNow() + self.lateExportWait;
    }
    [self read:registration];
}

#pragma mark - Reading menus

- (void)read:(MBDBusRegistration *)registration
{
    if (registration.loading) {
        registration.stale = YES;
        return;
    }
    registration.loading = YES;
    registration.stale = NO;
    __weak MBDBusMenuSource *weakSelf = self;
    [_bus call:registration.service path:registration.path interface:MBMenuInterface
        method:@"GetLayout" signature:@"iias" arguments:@[ @0, @(-1), @[] ]
         reply:^(MBDBusMessage *reply, NSString *error) {
             [weakSelf registration:registration readLayout:reply error:error];
         }];
}

- (void)registration:(MBDBusRegistration *)registration readLayout:(MBDBusMessage *)reply
               error:(NSString *)error
{
    if (![_registry isCurrent:registration]) {
        return;
    }
    NSArray *arguments = reply.arguments;
    if (error != nil || [arguments count] < 2 || ![arguments[0] isKindOfClass:[NSNumber class]]) {
        registration.loading = NO;
        [self refused:registration];
        return;
    }
    registration.attempts = 0;
    if (registration.owner == nil) {
        registration.owner = reply.sender;
    }
    registration.revision = [arguments[0] unsignedIntValue];
    [self fill:arguments[1] of:registration asked:[NSMutableSet set] round:0];
}

/* A reading failed.  A program that registered before it exported is
   asked again (Q155): every 0.05 s while its window is in front and the
   user waits for the menus, else a few times by the backoff; one that had
   shown its menus keeps them. */
- (void)refused:(MBDBusRegistration *)registration
{
    if (registration.layout == nil && !registration.retryPending) {
        NSTimeInterval delay = 0;
        if (registration.window == _front && MBNow() < registration.eagerUntil) {
            delay = MBLateExportInterval;
        } else if (registration.attempts < MBLateExportAttempts) {
            delay = 0.2 * (double)(1u << registration.attempts);
            registration.attempts++;
        }
        if (delay > 0) {
            registration.retryPending = YES;
            [self performSelector:@selector(retry:) withObject:registration afterDelay:delay
                          inModes:self.runLoopModes];
        }
    }
    [self runWaitingOf:registration];
}

- (void)retry:(MBDBusRegistration *)registration
{
    registration.retryPending = NO;
    if ([_registry isCurrent:registration] && registration.layout == nil) {
        [self read:registration];
    }
}

/* Electron makes a submenu's items only on AboutToShow, so GetLayout of
   the whole menu has empty submenus: each is asked for and read before
   the menus are shown (Q156), round after round for submenus inside
   them, each id once. */
- (void)fill:(id)layout of:(MBDBusRegistration *)registration asked:(NSMutableSet *)asked
       round:(NSUInteger)round
{
    NSMutableArray *holes = [NSMutableArray array];
    for (NSNumber *hole in MBDBusLayoutHoles(layout, MBDBusMenuMaxDepth)) {
        if (![asked containsObject:hole]) {
            [holes addObject:hole];
        }
    }
    if ([holes count] == 0 || round >= MBDBusMenuMaxDepth) {
        [self finish:layout of:registration];
        return;
    }
    [asked addObjectsFromArray:holes];
    __block id filled = layout;
    __block NSUInteger outstanding = [holes count];
    __weak MBDBusMenuSource *weakSelf = self;
    void (^done)(void) = ^{
        if (--outstanding == 0) {
            [weakSelf fill:filled of:registration asked:asked round:round + 1];
        }
    };
    for (NSNumber *hole in holes) {
        [self fetchChildrenOf:hole of:registration force:YES reply:^(id subtree) {
            if (subtree != nil) {
                filled = MBDBusLayoutReplacingChildren(filled, hole, subtree);
            }
            done();
        }];
    }
}

/* AboutToShow for item, then (when force, or when the program says the
   items changed) GetLayout of it; reply gets the subtree or nil.  The
   answer to AboutToShow is not relied on alone: Electron says NO although
   it has just made the items. */
- (void)fetchChildrenOf:(NSNumber *)item of:(MBDBusRegistration *)registration force:(BOOL)force
                  reply:(void (^)(id subtree))reply
{
    MBDBus *bus = _bus;
    NSString *service = registration.service;
    NSString *path = registration.path;
    [bus call:service path:path interface:MBMenuInterface method:@"AboutToShow" signature:@"i"
        arguments:@[ item ] reply:^(MBDBusMessage *answer, NSString *error) {
            id needs = [answer.arguments firstObject];
            if (!force && !([needs isKindOfClass:[NSNumber class]] && [needs boolValue])) {
                reply(nil);
                return;
            }
            [bus call:service path:path interface:MBMenuInterface method:@"GetLayout"
                signature:@"iias" arguments:@[ item, @(-1), @[] ]
                reply:^(MBDBusMessage *layout, NSString *layoutError) {
                    NSArray *values = layout.arguments;
                    reply([values count] >= 2 ? values[1] : nil);
                }];
        }];
}

- (void)finish:(id)layout of:(MBDBusRegistration *)registration
{
    if (![_registry isCurrent:registration]) {
        return;
    }
    registration.layout = layout;
    registration.loading = NO;
    [self postMenuOf:registration];
    if (registration.stale) {
        [self read:registration];
        return;
    }
    [self runWaitingOf:registration];
}

#pragma mark - Signals

- (void)layoutUpdated:(MBDBusMessage *)signal
{
    id revision = [signal.arguments firstObject];
    unsigned number = [revision isKindOfClass:[NSNumber class]] ? [revision unsignedIntValue] : 0;
    for (MBDBusRegistration *registration in [_registry registrationsOfSender:signal.sender
                                                                         path:signal.path]) {
        registration.changes++;
        /* The revision already read: an echo of a burst (Q158). */
        if (number != 0 && number == registration.revision && registration.layout != nil
            && !registration.loading) {
            continue;
        }
        [self read:registration];
    }
}

- (void)propertiesUpdated:(MBDBusMessage *)signal
{
    NSArray *arguments = signal.arguments;
    NSArray *updated = [arguments count] > 0 && [arguments[0] isKindOfClass:[NSArray class]]
        ? arguments[0] : @[];
    NSArray *removed = [arguments count] > 1 && [arguments[1] isKindOfClass:[NSArray class]]
        ? arguments[1] : @[];
    for (MBDBusRegistration *registration in [_registry registrationsOfSender:signal.sender
                                                                         path:signal.path]) {
        registration.changes++;
        if (registration.layout == nil) {
            continue;
        }
        id changed = MBDBusLayoutWithProperties(registration.layout, updated, removed);
        if (changed != registration.layout) {
            registration.layout = changed;
            [self postMenuOf:registration];
        }
    }
}

- (void)nameOwnerChanged:(NSArray *)arguments
{
    if ([arguments count] < 3 || ![arguments[0] isKindOfClass:[NSString class]]
        || ![arguments[2] isKindOfClass:[NSString class]]) {
        return;
    }
    NSString *name = arguments[0];
    NSString *newOwner = arguments[2];
    if ([newOwner length] == 0 && [name hasPrefix:@":"]) {
        NSArray *gone = [_registry forgetOwner:name];
        NSNumber *pid = _pids[name];
        [_pids removeObjectForKey:name];
        if ([gone count] > 0) {
            [self post:MBDBusMenuEventClientGone window:0 client:name pid:(pid_t)[pid intValue]
                  menu:nil];
        }
        return;
    }
    if ([newOwner length] > 0 && ![name hasPrefix:@":"]) {
        for (MBDBusRegistration *registration in [_registry registrationsWaitingForName:name]) {
            [self read:registration];
        }
    }
}

#pragma mark - What the bar asks

- (void)windowCameForward:(unsigned long)window
{
    _front = window;
    MBDBusRegistration *registration = window != 0 ? [_registry registrationForWindow:window] : nil;
    if (registration == nil || registration.layout != nil) {
        return;
    }
    registration.eagerUntil = MBNow() + self.lateExportWait;
    if (registration.loading) {
        /* Its refusal asks again at the shorter interval. */
        return;
    }
    if (registration.retryPending) {
        /* A backoff retry seconds away gives way to a reading now. */
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(retry:)
                                                   object:registration];
        registration.retryPending = NO;
    }
    [self read:registration];
}

- (void)requestMenuForWindow:(unsigned long)window
{
    MBDBusRegistration *registration = [_registry registrationForWindow:window];
    if (registration != nil) {
        if (registration.layout == nil) {
            [self read:registration];
        }
        return;
    }
    if (self.xCommand == nil || window == 0) {
        return;
    }
    __weak MBDBusMenuSource *weakSelf = self;
    NSArray *modes = self.runLoopModes;
    self.xCommand(^(Display *display) {
        NSString *service = nil;
        NSString *path = nil;
        if (!MBDBusMenuReadWindowProperties(display, window, &service, &path)) {
            return;
        }
        NSDictionary *found = @{ @"window": @(window), @"service": service, @"path": path };
        [weakSelf performSelectorOnMainThread:@selector(foundWindowProperties:) withObject:found
                                waitUntilDone:NO modes:modes];
    });
}

- (void)foundWindowProperties:(NSDictionary *)found
{
    unsigned long window = [found[@"window"] unsignedLongValue];
    if ([_registry registrationForWindow:window] == nil) {
        [self registerWindow:window service:found[@"service"] path:found[@"path"] owner:nil];
    }
}

/* The id the program uses now for the item token names. */
- (NSNumber *)idOf:(NSDictionary *)token in:(MBDBusRegistration *)registration
{
    return MBDBusLayoutItemAt(registration.layout, token[@"titles"], token[@"places"])
        ?: token[@"id"];
}

- (void)activate:(MBMenuNode *)item forWindow:(unsigned long)window timestamp:(uint32_t)timestamp
{
    NSDictionary *token = [item.token isKindOfClass:[NSDictionary class]] ? item.token : nil;
    if (token[@"dbus"] == nil || ![token[@"id"] isKindOfClass:[NSNumber class]]) {
        return;
    }
    MBDBusRegistration *registration = [_registry registrationForWindow:window];
    if (registration.loading) {
        if ([registration.waiting count] < MBWaitingLimit) {
            [registration.waiting addObject:@[ item, @(timestamp) ]];
        }
        return;
    }
    NSString *service = registration != nil ? registration.service : token[@"service"];
    NSString *path = registration != nil ? registration.path : token[@"path"];
    NSNumber *itemId = [self idOf:token in:registration];
    [_bus call:service path:path interface:MBMenuInterface method:@"Event" signature:@"isvu"
        arguments:@[ itemId, @"clicked", @"", @(timestamp) ]
        reply:^(MBDBusMessage *reply, NSString *error) {
            if (error != nil) {
                NSLog(@"MenuNext: \"%@\" did not reach its program (%@)", item.title, error);
            }
        }];
}

- (void)runWaitingOf:(MBDBusRegistration *)registration
{
    NSArray *waiting = [registration.waiting copy];
    [registration.waiting removeAllObjects];
    for (NSArray *entry in waiting) {
        [self activate:entry[0] forWindow:registration.window
             timestamp:(uint32_t)[entry[1] unsignedIntValue]];
    }
}

- (void)aboutToShow:(MBMenuNode *)submenu forWindow:(unsigned long)window
{
    NSDictionary *token = [submenu.token isKindOfClass:[NSDictionary class]] ? submenu.token : nil;
    MBDBusRegistration *registration = [_registry registrationForWindow:window];
    if (registration == nil || registration.loading
        || ![token[@"id"] isKindOfClass:[NSNumber class]]) {
        return;
    }
    NSNumber *item = [self idOf:token in:registration];
    __weak MBDBusMenuSource *weakSelf = self;
    [self fetchChildrenOf:item of:registration force:[submenu.children count] == 0
                    reply:^(id subtree) {
                        [weakSelf put:subtree into:item of:registration];
                    }];
}

/* The children of item read again, unless the whole menu is being read. */
- (void)put:(id)subtree into:(NSNumber *)item of:(MBDBusRegistration *)registration
{
    if (subtree == nil || ![_registry isCurrent:registration] || registration.loading) {
        return;
    }
    id changed = MBDBusLayoutReplacingChildren(registration.layout, item, subtree);
    if (![changed isEqual:registration.layout]) {
        registration.layout = changed;
        [self postMenuOf:registration];
    }
}

- (void)send:(NSString *)event item:(NSNumber *)item of:(MBDBusRegistration *)registration
       reply:(MBDBusReply)reply
{
    [_bus call:registration.service path:registration.path interface:MBMenuInterface
        method:@"Event" signature:@"isvu" arguments:@[ item, event, @"", @0 ] reply:reply];
}

/* Serves the bus until done; a program that takes longer is not waited
   for again until it answers or some time has passed. */
- (BOOL)waitFor:(MBDBusRegistration *)registration until:(BOOL (^)(void))done
{
    if ([_bus serveUntil:done within:MBOpeningReplyWait]) {
        return YES;
    }
    registration.silentUntil = MBNow() + MBSilenceLimit;
    return NO;
}

- (void)openSubmenu:(MBMenuNode *)submenu forWindow:(unsigned long)window
{
    NSDictionary *token = [submenu.token isKindOfClass:[NSDictionary class]] ? submenu.token : nil;
    MBDBusRegistration *registration = [_registry registrationForWindow:window];
    if (registration.layout == nil || ![token[@"id"] isKindOfClass:[NSNumber class]]
        || MBNow() < registration.silentUntil
        || ![self waitFor:registration until:^BOOL { return !registration.loading; }]) {
        return;
    }
    NSNumber *item = [self idOf:token in:registration];
    NSUInteger known = registration.changes;
    __block int answers = 0;
    __block BOOL filled = NO;
    void (^answered)(NSString *) = ^(NSString *error) {
        answers++;
        if (![error isEqualToString:MBNoReply]) {
            registration.silentUntil = 0;
        }
    };
    [_bus call:registration.service path:registration.path interface:MBMenuInterface
        method:@"AboutToShow" signature:@"i" arguments:@[ item ]
        reply:^(MBDBusMessage *reply, NSString *error) {
            id needs = [reply.arguments firstObject];
            filled = [needs isKindOfClass:[NSNumber class]] && [needs boolValue];
            answered(error);
        }];
    [self send:@"opened" item:item of:registration
         reply:^(MBDBusMessage *reply, NSString *error) {
             answered(error);
         }];
    if (![self waitFor:registration until:^BOOL { return answers == 2; }]) {
        return;
    }
    [_bus serveUntil:^BOOL { return filled || registration.changes != known; }
              within:MBOpeningChangeWait];
    if (registration.loading) {
        /* The change made the whole menu be read again. */
        [self waitFor:registration until:^BOOL { return !registration.loading; }];
        return;
    }
    /* Read without a word from the program too: Electron fills the menu
       and says that nothing changed. */
    __block BOOL read = NO;
    __weak MBDBusMenuSource *weakSelf = self;
    [_bus call:registration.service path:registration.path interface:MBMenuInterface
        method:@"GetLayout" signature:@"iias" arguments:@[ item, @(-1), @[] ]
        reply:^(MBDBusMessage *reply, NSString *error) {
            NSArray *values = reply.arguments;
            read = YES;
            [weakSelf put:[values count] >= 2 ? values[1] : nil into:item of:registration];
        }];
    [self waitFor:registration until:^BOOL { return read || registration.loading; }];
}

/* Firefox keeps rebuilding an opened menu on every change until it is told
   that the menu was closed. */
- (void)closeSubmenu:(MBMenuNode *)submenu forWindow:(unsigned long)window
{
    NSDictionary *token = [submenu.token isKindOfClass:[NSDictionary class]] ? submenu.token : nil;
    MBDBusRegistration *registration = [_registry registrationForWindow:window];
    if (registration != nil && [token[@"id"] isKindOfClass:[NSNumber class]]) {
        [self send:@"closed" item:[self idOf:token in:registration] of:registration reply:nil];
    }
}

- (void)windowGone:(unsigned long)window
{
    [_registry forgetWindow:window];
}

@end

#pragma mark - X properties

NSString *MBDBusMenuWindowText(Display *display, unsigned long window, const char *name)
{
    Atom atom = XInternAtom(display, name, True);
    if (atom == None) {
        return nil;
    }
    Atom type;
    int format;
    unsigned long count;
    unsigned long after;
    unsigned char *data = NULL;
    NSString *value = nil;
    /* 256 longs: a program cannot hand Menu a property of any size (Q448). */
    if (XGetWindowProperty(display, window, atom, 0, 256, False, AnyPropertyType, &type, &format,
                           &count, &after, &data) == Success && data != NULL) {
        if (format == 8 && count > 0) {
            value = [[NSString alloc] initWithBytes:data length:count encoding:NSUTF8StringEncoding];
        }
        XFree(data);
    }
    return [value length] > 0 ? value : nil;
}

BOOL MBDBusMenuReadWindowProperties(Display *display, unsigned long window,
                                    NSString **service, NSString **path)
{
    NSString *foundService = MBDBusMenuWindowText(display, window, "_KDE_NET_WM_APPMENU_SERVICE_NAME");
    NSString *foundPath = MBDBusMenuWindowText(display, window, "_KDE_NET_WM_APPMENU_OBJECT_PATH");
    if (foundService == nil || foundPath == nil) {
        return NO;
    }
    *service = foundService;
    *path = foundPath;
    return YES;
}

void MBDBusMenuAnnounce(Display *display)
{
    static char *names[] = {
        "_NET_WM_WINDOW_TYPE", "_NET_WM_WINDOW_TYPE_NORMAL", "_NET_ACTIVE_WINDOW",
        "_KDE_NET_WM_APPMENU_SERVICE_NAME", "_KDE_NET_WM_APPMENU_OBJECT_PATH",
        "_GTK_MENUBAR_OBJECT_PATH", "_GTK_APPLICATION_OBJECT_PATH", "_GTK_WINDOW_OBJECT_PATH",
        "_GTK_APP_MENU_OBJECT_PATH"
    };
    enum { count = sizeof(names) / sizeof(names[0]) };
    Window root = DefaultRootWindow(display);
    Atom atoms[count];
    XInternAtoms(display, names, count, False, atoms);
    /* The window manager owns _NET_SUPPORTED: the atoms are added to what
       it lists, never put in its place. */
    Atom supported = XInternAtom(display, "_NET_SUPPORTED", False);
    Atom type;
    int format;
    unsigned long have = 0;
    unsigned long after;
    unsigned char *data = NULL;
    NSMutableData *merged = [NSMutableData data];
    if (XGetWindowProperty(display, root, supported, 0, 4096, False, XA_ATOM, &type, &format,
                           &have, &after, &data) == Success && data != NULL) {
        if (format == 32) {
            [merged appendBytes:data length:have * sizeof(Atom)];
        }
        XFree(data);
    }
    for (int i = 0; i < count; i++) {
        const Atom *list = [merged bytes];
        BOOL present = NO;
        for (NSUInteger j = 0; j < [merged length] / sizeof(Atom) && !present; j++) {
            present = list[j] == atoms[i];
        }
        if (!present) {
            [merged appendBytes:&atoms[i] length:sizeof(Atom)];
        }
    }
    XChangeProperty(display, root, supported, XA_ATOM, 32, PropModeReplace, [merged bytes],
                    (int)([merged length] / sizeof(Atom)));
    /* Chromium looks for _UNITY_SUPPORTED, where Unity lists its hints. */
    XChangeProperty(display, root, XInternAtom(display, "_UNITY_SUPPORTED", False), XA_ATOM, 32,
                    PropModeReplace, (unsigned char *)atoms, count);
    long one = 1;
    XChangeProperty(display, root, XInternAtom(display, "_KDE_GLOBAL_MENU_AVAILABLE", False),
                    XA_CARDINAL, 32, PropModeReplace, (unsigned char *)&one, 1);
    XChangeProperty(display, root, XInternAtom(display, "_UNITY_GLOBAL_MENU", False), XA_CARDINAL,
                    32, PropModeReplace, (unsigned char *)&one, 1);
    XFlush(display);
}
