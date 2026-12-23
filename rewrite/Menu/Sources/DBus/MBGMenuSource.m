/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBGMenuSource.h"
#import "MBGMenuModel.h"
#import "MBDBus.h"
#import "MBDBusMenuSource.h"
#import "MBMenuNode.h"

static NSString *const MBGMenuInterface = @"org.gtk.Menus";
static NSString *const MBGActionInterface = @"org.gtk.Actions";

/* Within this time the signals of one change have arrived. */
static const NSTimeInterval MBGMenuBurst = 0.02;

/* The menus of one window. */
@interface MBGMenuWindow : NSObject
@property (nonatomic, assign) unsigned long window;
@property (nonatomic, copy) NSString *service;
@property (nonatomic, copy) NSString *path;
@property (nonatomic, strong) MBGMenuModel *model;
@property (nonatomic, strong) NSArray *matches;
/* Answers still to come before the menus are whole. */
@property (nonatomic, assign) NSUInteger pending;
/* The delegate has its menus. */
@property (nonatomic, assign) BOOL shown;
@property (nonatomic, assign) BOOL postDue;
/* The Changed signals so far. */
@property (nonatomic, assign) NSUInteger changes;
/* Until when the program is not waited for (MBDBusNow). */
@property (nonatomic, assign) NSTimeInterval silentUntil;
@end

@implementation MBGMenuWindow
@end

@implementation MBGMenuSource
{
    MBDBus *_bus;
    NSMutableDictionary *_windows;
}

- (instancetype)initWithBus:(MBDBus *)bus
{
    self = [super init];
    if (self) {
        _bus = bus;
        _windows = [NSMutableDictionary dictionary];
        _runLoopModes = @[ NSDefaultRunLoopMode ];
    }
    return self;
}

- (void)start
{
    __weak MBGMenuSource *weakSelf = self;
    [_bus addMatch:@{ @"sender": @"org.freedesktop.DBus", @"interface": @"org.freedesktop.DBus",
                      @"member": @"NameOwnerChanged" }
           handler:^(MBDBusMessage *signal) {
               NSArray *names = signal.arguments;
               if ([names count] == 3 && [names[2] isEqual:@""]) {
                   [weakSelf clientGone:names[0]];
               }
           }];
}

#pragma mark Finding menus

- (void)requestMenuForWindow:(unsigned long)window
{
    if (self.xCommand == nil || window == 0) {
        return;
    }
    __weak MBGMenuSource *weakSelf = self;
    NSArray *modes = self.runLoopModes;
    self.xCommand(^(Display *display) {
        NSString *service = MBDBusMenuWindowText(display, window, "_GTK_UNIQUE_BUS_NAME");
        NSString *path = MBDBusMenuWindowText(display, window, "_GTK_MENUBAR_OBJECT_PATH");
        /* Only a program's own name: any other could name somebody else. */
        if (![service hasPrefix:@":"] || ![path hasPrefix:@"/"]) {
            return;
        }
        NSMutableDictionary *found = [@{ @"window": @(window), @"service": service,
                                         @"path": path } mutableCopy];
        found[@"app"] = MBDBusMenuWindowText(display, window, "_GTK_APPLICATION_OBJECT_PATH");
        found[@"win"] = MBDBusMenuWindowText(display, window, "_GTK_WINDOW_OBJECT_PATH");
        [weakSelf performSelectorOnMainThread:@selector(foundMenus:) withObject:found
                                waitUntilDone:NO modes:modes];
    });
}

- (BOOL)isCurrent:(MBGMenuWindow *)entry
{
    return entry != nil && _windows[@(entry.window)] == entry;
}

- (void)foundMenus:(NSDictionary *)found
{
    MBGMenuWindow *existing = _windows[found[@"window"]];
    if ([existing.service isEqual:found[@"service"]] && [existing.path isEqual:found[@"path"]]) {
        [self postSoon:existing];
        return;
    }
    if (existing != nil) {
        [self forget:existing];
    }
    MBGMenuWindow *entry = [[MBGMenuWindow alloc] init];
    entry.window = [found[@"window"] unsignedLongValue];
    entry.service = found[@"service"];
    entry.path = found[@"path"];
    entry.model = [[MBGMenuModel alloc] initWithPath:entry.path application:found[@"app"]
                                              window:found[@"win"]];
    _windows[found[@"window"]] = entry;

    __weak MBGMenuSource *weakSelf = self;
    __weak MBGMenuWindow *weakEntry = entry;
    NSMutableArray *matches = [NSMutableArray array];
    /* Listened for before anything is asked, so no change is missed. */
    [matches addObject:[_bus addMatch:@{ @"sender": entry.service, @"path": entry.path,
                                         @"interface": MBGMenuInterface, @"member": @"Changed" }
                              handler:^(MBDBusMessage *signal) {
        weakEntry.changes++;
        [weakEntry.model applyMenuChanges:[signal.arguments firstObject]];
        [weakSelf readGroupsOf:weakEntry];
        [weakSelf postSoon:weakEntry];
    }]];
    for (NSString *path in entry.model.actionPaths) {
        [matches addObject:[_bus addMatch:@{ @"sender": entry.service, @"path": path,
                                             @"interface": MBGActionInterface,
                                             @"member": @"Changed" }
                                  handler:^(MBDBusMessage *signal) {
            weakEntry.changes++;
            [weakEntry.model applyActionChanges:signal.arguments ofPath:path];
            [weakSelf postSoon:weakEntry];
        }]];
    }
    entry.matches = matches;
    for (NSString *path in entry.model.actionPaths) {
        [self ask:entry path:path interface:MBGActionInterface method:@"DescribeAll" signature:nil
             arguments:nil answer:^(NSArray *values) {
            [weakEntry.model setActions:[values firstObject] ofPath:path];
        }];
    }
    [self readGroupsOf:entry];
}

/* Asks entry's program; the menus are shown once every answer is there,
   so a program appears with its items enabled as they are. */
- (void)ask:(MBGMenuWindow *)entry path:(NSString *)path interface:(NSString *)interface
     method:(NSString *)method signature:(NSString *)signature arguments:(NSArray *)arguments
     answer:(void (^)(NSArray *values))answer
{
    entry.pending++;
    __weak MBGMenuSource *weakSelf = self;
    [_bus call:entry.service path:path interface:interface method:method signature:signature
        arguments:arguments reply:^(MBDBusMessage *reply, NSString *error) {
            entry.pending--;
            if (![weakSelf isCurrent:entry]) {
                return;
            }
            /* An object without actions or menus refuses: it has none. */
            if (reply != nil) {
                answer(reply.arguments);
            }
            [weakSelf postSoon:entry];
        }];
}

- (void)readGroupsOf:(MBGMenuWindow *)entry
{
    NSArray *groups = [entry.model takeGroupsToAsk];
    if ([groups count] == 0) {
        return;
    }
    __weak MBGMenuSource *weakSelf = self;
    __weak MBGMenuWindow *weakEntry = entry;
    [self ask:entry path:entry.path interface:MBGMenuInterface method:@"Start" signature:@"au"
         arguments:@[ groups ] answer:^(NSArray *values) {
        [weakEntry.model addMenus:[values firstObject]];
        [weakSelf readGroupsOf:weakEntry];
    }];
}

/* A program changes many actions at once with a signal each: shown
   together. */
- (void)postSoon:(MBGMenuWindow *)entry
{
    if (entry != nil && !entry.postDue) {
        entry.postDue = YES;
        [self performSelector:@selector(post:) withObject:entry afterDelay:0
                      inModes:self.runLoopModes];
    }
}

- (void)post:(MBGMenuWindow *)entry
{
    entry.postDue = NO;
    if (![self isCurrent:entry] || entry.pending > 0) {
        return;
    }
    MBMenuNode *root = [entry.model root];
    if (root != nil) {
        entry.shown = YES;
        [self.delegate gmenuSource:self hasMenu:root forWindow:entry.window client:entry.service];
    } else if (entry.shown) {
        entry.shown = NO;
        [self.delegate gmenuSource:self lostMenuOfWindow:entry.window client:entry.service];
    }
}

#pragma mark Going away

- (void)forget:(MBGMenuWindow *)entry
{
    [_windows removeObjectForKey:@(entry.window)];
    for (id match in entry.matches) {
        [_bus removeMatch:match];
    }
}

- (void)windowGone:(unsigned long)window
{
    MBGMenuWindow *entry = _windows[@(window)];
    if (entry == nil) {
        return;
    }
    [self forget:entry];
    /* The program, which may live on, need not announce changes any more. */
    [_bus call:entry.service path:entry.path interface:MBGMenuInterface method:@"End"
        signature:@"au" arguments:@[ entry.model.askedGroups ] reply:nil];
}

- (void)clientGone:(NSString *)client
{
    BOOL known = NO;
    for (MBGMenuWindow *entry in [_windows allValues]) {
        if ([entry.service isEqual:client]) {
            [self forget:entry];
            known = YES;
        }
    }
    if (known) {
        [self.delegate gmenuSource:self clientGone:client];
    }
}

#pragma mark Submenus that open

- (BOOL)waitFor:(MBGMenuWindow *)entry until:(BOOL (^)(void))done
{
    if ([_bus serveUntil:done within:MBDBusOpeningReplyWait]) {
        return YES;
    }
    entry.silentUntil = MBDBusNow() + MBDBusSilenceLimit;
    return NO;
}

- (void)setSubmenu:(MBMenuNode *)submenu open:(BOOL)open of:(MBGMenuWindow *)entry
             reply:(MBDBusReply)reply
{
    NSDictionary *opens = submenu.token[@"opens"];
    [_bus call:entry.service path:opens[@"path"] interface:MBGActionInterface method:@"SetState"
        signature:@"sva{sv}" arguments:@[ opens[@"action"],
                                          [MBDBusVariant variantWithValue:@(open) signature:@"b"],
                                          @{} ]
        reply:reply];
}

- (void)openSubmenu:(MBMenuNode *)submenu forWindow:(unsigned long)window
{
    MBGMenuWindow *entry = _windows[@(window)];
    if (entry == nil || submenu.token[@"opens"] == nil || MBDBusNow() < entry.silentUntil) {
        return;
    }
    NSUInteger known = entry.changes;
    __block BOOL answered = NO;
    [self setSubmenu:submenu open:YES of:entry reply:^(MBDBusMessage *reply, NSString *error) {
        answered = YES;
        if (![error isEqualToString:MBDBusNoReply]) {
            entry.silentUntil = 0;
        }
    }];
    if (![self waitFor:entry until:^BOOL { return answered; }]) {
        return;
    }
    [_bus serveUntil:^BOOL { return entry.changes != known; } within:MBDBusOpeningChangeWait];
    /* The items and the actions are announced one after the other. */
    [_bus serveUntil:^BOOL { return NO; } within:MBGMenuBurst];
    if ([self waitFor:entry until:^BOOL { return entry.pending == 0; }] && entry.postDue) {
        [self post:entry];
    }
}

- (void)closeSubmenu:(MBMenuNode *)submenu forWindow:(unsigned long)window
{
    MBGMenuWindow *entry = _windows[@(window)];
    if (entry != nil && submenu.token[@"opens"] != nil) {
        [self setSubmenu:submenu open:NO of:entry reply:nil];
    }
}

#pragma mark Choosing

- (void)activate:(MBMenuNode *)item forWindow:(unsigned long)window
{
    MBGMenuWindow *entry = _windows[@(window)];
    NSDictionary *token = [item.token isKindOfClass:[NSDictionary class]] ? item.token : nil;
    if (entry == nil || token[@"action"] == nil) {
        NSLog(@"MenuNext: \"%@\" is not a menu item of the program any more", item.title);
        return;
    }
    NSArray *parameters = token[@"target"] == nil ? @[]
        : @[ [MBDBusVariant variantWithValue:token[@"target"] signature:token[@"parameter"]] ];
    NSString *title = item.title;
    [_bus call:entry.service path:token[@"path"] interface:MBGActionInterface method:@"Activate"
        signature:@"sava{sv}" arguments:@[ token[@"action"], parameters, @{} ]
        reply:^(MBDBusMessage *reply, NSString *error) {
            if (error != nil) {
                NSLog(@"MenuNext: the program did not run \"%@\": %@", title, error);
            }
        }];
}

@end
