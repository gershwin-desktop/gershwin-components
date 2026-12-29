/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SBRemote.h"
#import "SBStatusItemPrivate.h"
#include <unistd.h>

NSString *const SBRemoteHostStartedNotification = @"SBRemoteHostStartedNotification";

NSString *SBRemoteServerName(void)
{
    NSMutableString *display = [NSMutableString string];
    const char *env = getenv("DISPLAY");
    for (const char *c = env != NULL ? env : ""; *c != 0; c++) {
        BOOL plain = (*c >= '0' && *c <= '9') || (*c >= 'a' && *c <= 'z') || (*c >= 'A' && *c <= 'Z');
        [display appendFormat:@"%c", plain ? *c : '_'];
    }
    return [NSString stringWithFormat:@"io.github.gershwin-desktop.StatusItems.%@.%@",
                                      NSUserName(), display];
}

static NSData *SBImageData(NSImage *image)
{
    return image != nil ? [image TIFFRepresentation] : nil;
}

/* The entries of a menu, all levels, as plain values.  The entry's place
   in the list is its identity: Menu answers with the path of indexes. */
static NSArray *SBMenuNodes(NSMenu *menu)
{
    NSMutableArray *nodes = [NSMutableArray array];
    for (NSMenuItem *entry in [menu itemArray]) {
        NSMutableDictionary *node = [NSMutableDictionary dictionary];
        if ([entry isSeparatorItem]) {
            node[@"separator"] = @YES;
        } else {
            node[@"title"] = [entry title] ?: @"";
            node[@"enabled"] = @([entry isEnabled]);
            node[@"state"] = @([entry state]);
            NSData *image = SBImageData([entry image]);
            if (image != nil) {
                node[@"image"] = image;
            }
            if ([entry submenu] != nil) {
                node[@"submenu"] = SBMenuNodes([entry submenu]);
            }
        }
        [nodes addObject:node];
    }
    return nodes;
}

@implementation SBRemoteClient
{
    NSString *_serverName;
    NSString *_bundleIdentifier;
    NSString *_identifier;
    NSConnection *_connection;
    id<SBRemoteHostProtocol> _host;
    NSMapTable *_ids;
    NSUInteger _count;
    BOOL _scheduled;
    BOOL _observing;
}

- (instancetype)initWithServerName:(NSString *)name bundleIdentifier:(NSString *)identifier
{
    self = [super init];
    if (self) {
        _serverName = [name copy];
        _bundleIdentifier = [identifier copy];
        _identifier = [NSString stringWithFormat:@"%d", (int)getpid()];
        _ids = [NSMapTable weakToStrongObjectsMapTable];
    }
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [[NSDistributedNotificationCenter defaultCenter] removeObserver:self];
}

- (BOOL)connected
{
    return _host != nil;
}

- (void)start
{
    if (_bar == nil) {
        _bar = [NSStatusBar systemStatusBar];
    }
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(barChanged:)
                                                 name:SBStatusBarDidChangeNotification
                                               object:_bar];
    [self barChanged:nil];
}

/* One sending per run loop pass, however many changes came in it; also
   while a menu or a panel runs its own loop. */
- (void)barChanged:(NSNotification *)note
{
    (void)note;
    if (!_scheduled) {
        _scheduled = YES;
        [self performSelector:@selector(flush) withObject:nil afterDelay:0
                      inModes:@[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode,
                                 NSEventTrackingRunLoopMode ]];
    }
}

- (void)hostStarted:(NSNotification *)note
{
    (void)note;
    _host = nil;
    [self flush];
}

- (void)connectionDied:(NSNotification *)note
{
    if ([note object] == _connection) {
        _host = nil;
        _connection = nil;
    }
}

- (void)stop
{
    [_connection invalidate];
    _connection = nil;
    _host = nil;
}

- (BOOL)connect
{
    if (_host != nil) {
        return YES;
    }
    NSConnection *connection = nil;
    @try {
        connection = [NSConnection connectionWithRegisteredName:_serverName host:nil];
        /* Bounds the wait for the root object, and a send to Menu. */
        [connection setRequestTimeout:2.0];
        [connection setReplyTimeout:2.0];
        id root = [connection rootProxy];
        /* In Menu's own process (a test) the root is the object itself. */
        if ([root isProxy]) {
            [root setProtocolForProxy:@protocol(SBRemoteHostProtocol)];
        }
        _host = root;
    } @catch (NSException *exception) {
        _host = nil;
    }
    if (_host == nil) {
        return NO;
    }
    _connection = connection;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(connectionDied:)
                                                 name:NSConnectionDidDieNotification
                                               object:connection];
    return YES;
}

- (NSString *)identifierOf:(NSStatusItem *)item
{
    NSString *identifier = [_ids objectForKey:item];
    if (identifier == nil) {
        identifier = [NSString stringWithFormat:@"%lu", (unsigned long)++_count];
        [_ids setObject:identifier forKey:item];
    }
    return identifier;
}

- (NSDictionary *)stateOf:(NSStatusItem *)item
{
    NSMutableDictionary *state = [NSMutableDictionary dictionary];
    state[@"id"] = [self identifierOf:item];
    state[@"title"] = [item title] ?: @"";
    state[@"length"] = @([item length]);
    state[@"visible"] = @([item isVisible]);
    state[@"enabled"] = @([item isEnabled]);
    state[@"name"] = [item autosaveName] ?: @"";
    state[@"behavior"] = @([item behavior]);
    state[@"mask"] = @([(SBStatusItem *)item actionMask]);
    state[@"doubleAction"] = @([item doubleAction] != NULL);
    if ([item toolTip] != nil) {
        state[@"toolTip"] = [item toolTip];
    }
    NSData *image = SBImageData([item image]);
    if (image != nil) {
        state[@"image"] = image;
    }
    image = SBImageData([item alternateImage]);
    if (image != nil) {
        state[@"alternateImage"] = image;
    }
    if ([item menu] != nil) {
        state[@"menu"] = SBMenuNodes([item menu]);
    }
    return state;
}

- (void)flush
{
    _scheduled = NO;
    /* The bar Menu shows needs no sending. */
    if (SBRemoteHostIsServing() && _bar == [NSStatusBar systemStatusBar]) {
        [[NSNotificationCenter defaultCenter] removeObserver:self];
        return;
    }
    NSArray *items = SBStatusBarItems(_bar);
    if (_host == nil && [items count] == 0) {
        return;
    }
    if (!_observing) {
        _observing = YES;
        [[NSDistributedNotificationCenter defaultCenter]
            addObserver:self selector:@selector(hostStarted:)
                   name:SBRemoteHostStartedNotification object:_serverName];
    }
    if (![self connect]) {
        return;
    }
    NSMutableArray *states = [NSMutableArray array];
    for (NSStatusItem *item in items) {
        if ([item isKindOfClass:[SBStatusItem class]]) {
            [states addObject:[self stateOf:item]];
        }
    }
    @try {
        [_host updateItems:states client:_identifier bundleIdentifier:_bundleIdentifier proxy:self];
    } @catch (NSException *exception) {
        _host = nil;
    }
}

#pragma mark - What Menu sends back

- (NSStatusItem *)itemWithIdentifier:(NSString *)identifier
{
    for (NSStatusItem *item in SBStatusBarItems(_bar)) {
        if ([[_ids objectForKey:item] isEqualToString:identifier]) {
            return item;
        }
    }
    return nil;
}

- (oneway void)clickItem:(bycopy NSString *)identifier count:(NSInteger)count
{
    NSStatusItem *item = [self itemWithIdentifier:identifier];
    if (item != nil) {
        SBStatusItemSendAction(item, count);
    }
}

- (oneway void)chooseMenuItemOf:(bycopy NSString *)identifier path:(bycopy NSArray *)path
{
    NSMenu *menu = [[self itemWithIdentifier:identifier] menu];
    for (NSUInteger level = 0; menu != nil && level < [path count]; level++) {
        NSInteger index = [path[level] integerValue];
        if (index < 0 || index >= [menu numberOfItems]) {
            return;
        }
        if (level + 1 == [path count]) {
            [menu performActionForItemAtIndex:index];
        } else {
            menu = [[menu itemAtIndex:index] submenu];
        }
    }
}

/* The menu's delegate fills the menu when it is about to open; the new
   contents go to Menu at once and show the next time the menu opens. */
- (oneway void)menuOf:(bycopy NSString *)identifier opened:(BOOL)opened
{
    NSMenu *menu = [[self itemWithIdentifier:identifier] menu];
    id delegate = [menu delegate];
    if (opened) {
        if ([delegate respondsToSelector:@selector(menuNeedsUpdate:)]) {
            [delegate menuNeedsUpdate:menu];
        }
        if ([delegate respondsToSelector:@selector(menuWillOpen:)]) {
            [delegate menuWillOpen:menu];
        }
    } else if ([delegate respondsToSelector:@selector(menuDidClose:)]) {
        [delegate menuDidClose:menu];
    }
    [self barChanged:nil];
}

- (oneway void)setVisible:(BOOL)visible ofItem:(bycopy NSString *)identifier
{
    NSStatusItem *item = [self itemWithIdentifier:identifier];
    if (item == nil || visible == [item isVisible]) {
        return;
    }
    NSStatusItemBehavior removal = NSStatusItemBehaviorRemovalAllowed;
    NSStatusItemBehavior quit = NSStatusItemBehaviorTerminationOnRemoval;
    BOOL leaves = !visible && ([item behavior] & removal) != 0 && ([item behavior] & quit) != 0;
    [item setVisible:visible];
    if (leaves) {
        [NSApp terminate:nil];
    }
}

@end

void SBRemoteClientStartForProgram(void)
{
    static SBRemoteClient *client;
    if (client != nil) {
        return;
    }
    NSString *identifier = [[NSBundle mainBundle] bundleIdentifier]
                           ?: [[NSProcessInfo processInfo] processName];
    client = [[SBRemoteClient alloc] initWithServerName:SBRemoteServerName()
                                       bundleIdentifier:identifier];
    [client start];
}
