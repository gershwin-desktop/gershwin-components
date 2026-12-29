/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SBRemote.h"
#import "SBStatusItemPrivate.h"

static NSUInteger SBServing;

BOOL SBRemoteHostIsServing(void)
{
    return SBServing > 0;
}

static BOOL SBDiffers(id a, id b)
{
    return a != b && ![a isEqual:b];
}

static NSImage *SBImageFromData(NSData *data)
{
    return data != nil ? [[NSImage alloc] initWithData:data] : nil;
}

/* One item of a program, as an item of Menu's own bar. */
@interface SBRemoteMirror : NSObject 
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, strong) NSStatusItem *item;
@property (nonatomic, strong) id<SBRemoteClient> client;
@property (nonatomic, copy) NSDictionary *state;
@property (nonatomic, strong) NSStatusBar *bar;
- (void)apply:(NSDictionary *)state;
- (void)detach;
@end

@implementation SBRemoteMirror
{
    BOOL _open;
    NSArray *_pendingNodes;
    BOOL _applying;
    BOOL _lastShown;
}

- (instancetype)initWithName:(NSString *)name identifier:(NSString *)identifier
                      client:(id<SBRemoteClient>)client bar:(NSStatusBar *)bar
{
    self = [super init];
    if (self) {
        _name = [name copy];
        _identifier = [identifier copy];
        _client = client;
        _bar = bar;
        _item = [bar statusItemWithLength:NSVariableStatusItemLength];
        /* Menu's own saved choice (visibility, place) for the item. */
        [_item setAutosaveName:name];
        [_item setTarget:self];
        [_item setAction:@selector(clicked:)];
        _lastShown = [(SBStatusItem *)_item isShown];
        [_item addObserver:self forKeyPath:@"visible" options:0 context:NULL];
    }
    return self;
}

- (void)detach
{
    [_item removeObserver:self forKeyPath:@"visible"];
    [_bar removeStatusItem:_item];
    _item = nil;
}

/* The person took the item off the bar (or brought it back): the program
   hears of it.  Hiding for the session or for lack of room changes
   nothing it chose. */
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object
                        change:(NSDictionary *)change context:(void *)context
{
    (void)keyPath;
    (void)object;
    (void)change;
    (void)context;
    BOOL shown = [(SBStatusItem *)_item isShown];
    if (!_applying && shown != _lastShown) {
        [_client setVisible:shown ofItem:_identifier];
    }
    _lastShown = shown;
}

- (void)clicked:(id)sender
{
    (void)sender;
    [_client clickItem:_identifier count:1];
}

- (void)doubleClicked:(id)sender
{
    (void)sender;
    [_client clickItem:_identifier count:2];
}

#pragma mark - The menu

- (void)chooseEntry:(NSMenuItem *)entry
{
    [_client chooseMenuItemOf:_identifier path:[entry representedObject]];
}

- (NSMenu *)menuFromNodes:(NSArray *)nodes path:(NSArray *)path
{
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
    [menu setAutoenablesItems:NO];
    for (NSDictionary *node in nodes) {
        if ([node[@"separator"] boolValue]) {
            [menu addItem:[NSMenuItem separatorItem]];
            continue;
        }
        NSMenuItem *entry = [[NSMenuItem alloc] initWithTitle:node[@"title"] ?: @""
                                                       action:@selector(chooseEntry:)
                                                keyEquivalent:@""];
        NSArray *here = [path arrayByAddingObject:@([menu numberOfItems])];
        [entry setTarget:self];
        [entry setRepresentedObject:here];
        [entry setEnabled:[node[@"enabled"] boolValue]];
        [entry setState:[node[@"state"] integerValue]];
        [entry setImage:SBImageFromData(node[@"image"])];
        [menu addItem:entry];
        if (node[@"submenu"] != nil) {
            [menu setSubmenu:[self menuFromNodes:node[@"submenu"] path:here] forItem:entry];
        }
    }
    return menu;
}

- (void)showNodes:(NSArray *)nodes
{
    if (nodes == nil) {
        [_item setMenu:nil];
        return;
    }
    NSMenu *menu = [self menuFromNodes:nodes path:@[]];
    [menu setDelegate:self];
    [_item setMenu:menu];
}

- (void)menuWillOpen:(NSMenu *)menu
{
    (void)menu;
    _open = YES;
    [_client menuOf:_identifier opened:YES];
}

/* The program's answer to the opening comes while the menu is open; it
   is shown after it closed, never under the pointer. */
- (void)menuDidClose:(NSMenu *)menu
{
    (void)menu;
    _open = NO;
    [_client menuOf:_identifier opened:NO];
    if (_pendingNodes != nil) {
        NSArray *nodes = _pendingNodes;
        _pendingNodes = nil;
        [self showNodes:nodes];
    }
}

#pragma mark - The state

- (void)apply:(NSDictionary *)state
{
    NSDictionary *old = _state;
    _state = [state copy];
    _applying = YES;
    if (SBDiffers(state[@"title"], old[@"title"])) {
        [_item setTitle:state[@"title"] ?: @""];
    }
    if (SBDiffers(state[@"image"], old[@"image"])) {
        [_item setImage:SBImageFromData(state[@"image"])];
    }
    if (SBDiffers(state[@"alternateImage"], old[@"alternateImage"])) {
        [_item setAlternateImage:SBImageFromData(state[@"alternateImage"])];
    }
    if (SBDiffers(state[@"toolTip"], old[@"toolTip"])) {
        [_item setToolTip:state[@"toolTip"]];
    }
    if (SBDiffers(state[@"enabled"], old[@"enabled"])) {
        [_item setEnabled:[state[@"enabled"] boolValue]];
    }
    if (SBDiffers(state[@"length"], old[@"length"])) {
        [_item setLength:[state[@"length"] doubleValue]];
    }
    if (SBDiffers(state[@"mask"], old[@"mask"])) {
        [_item sendActionOn:[state[@"mask"] integerValue]];
    }
    if (SBDiffers(state[@"doubleAction"], old[@"doubleAction"])) {
        [_item setDoubleAction:[state[@"doubleAction"] boolValue] ? @selector(doubleClicked:) : NULL];
    }
    /* Menu never quits for the program: only the removal is Menu's. */
    [_item setBehavior:(NSStatusItemBehavior)[state[@"behavior"] unsignedIntegerValue]
                       & NSStatusItemBehaviorRemovalAllowed];
    if (SBDiffers(state[@"menu"], old[@"menu"])) {
        if (_open) {
            _pendingNodes = state[@"menu"] ?: @[];
        } else {
            [self showNodes:state[@"menu"]];
        }
    }
    /* What Menu saved wins when the program is first seen; after that the
       program's own changes count. */
    if (old != nil && SBDiffers(state[@"visible"], old[@"visible"])) {
        [_item setVisible:[state[@"visible"] boolValue]];
    }
    _applying = NO;
    _lastShown = [(SBStatusItem *)_item isShown];
    if (old == nil && [state[@"visible"] boolValue] != _lastShown) {
        [_client setVisible:_lastShown ofItem:_identifier];
    }
}

@end

/* One program that sends items. */
@interface SBRemoteProgram : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *bundleIdentifier;
@property (nonatomic, strong) id<SBRemoteClient> client;
@property (nonatomic, strong) NSMutableDictionary *mirrors;
@property (nonatomic, strong) id observer;
@end

@implementation SBRemoteProgram
@end

@interface SBRemoteHost ()
- (SBRemoteProgram *)programNamed:(NSString *)identifier bundle:(NSString *)bundle
                           client:(id<SBRemoteClient>)client;
- (NSString *)uniqueName:(NSString *)wanted;
- (void)drop:(SBRemoteProgram *)program;
@end

@implementation SBRemoteHost
{
    NSString *_name;
    NSConnection *_server;
    NSMutableDictionary *_programs;
}

- (instancetype)initWithName:(NSString *)name
{
    self = [super init];
    if (self) {
        _name = [name copy];
        _programs = [NSMutableDictionary dictionary];
        _announces = YES;
        _bar = [NSStatusBar systemStatusBar];
    }
    return self;
}

- (NSUInteger)clientCount
{
    return [_programs count];
}

- (BOOL)start
{
    if (_server != nil) {
        return YES;
    }
    /* A connection of its own, never the default one the toolkit's
       windows and menus use (Q107). */
    NSConnection *connection = [[NSConnection alloc] initWithReceivePort:[NSPort port]
                                                                sendPort:nil];
    [connection setRootObject:self];
    BOOL registered = NO;
    @try {
        registered = [connection registerName:_name];
    } @catch (NSException *exception) {
        registered = NO;
    }
    if (!registered) {
        [connection invalidate];
        return NO;
    }
    _server = connection;
    SBServing++;
    if (_announces) {
        [[NSDistributedNotificationCenter defaultCenter]
            postNotificationName:SBRemoteHostStartedNotification object:_name userInfo:nil
              deliverImmediately:YES];
    }
    return YES;
}

- (void)stop
{
    if (_server == nil) {
        return;
    }
    [_server invalidate];
    _server = nil;
    SBServing--;
    for (SBRemoteProgram *program in [[_programs allValues] copy]) {
        [self drop:program];
    }
}

- (void)dealloc
{
    [self stop];
}

- (void)drop:(SBRemoteProgram *)program
{
    [[NSNotificationCenter defaultCenter] removeObserver:program.observer];
    for (SBRemoteMirror *mirror in [program.mirrors allValues]) {
        [mirror detach];
    }
    [_programs removeObjectForKey:program.identifier];
}

- (SBRemoteProgram *)programNamed:(NSString *)identifier bundle:(NSString *)bundle
                           client:(id<SBRemoteClient>)client
{
    SBRemoteProgram *program = _programs[identifier];
    if (program != nil) {
        return program;
    }
    program = [[SBRemoteProgram alloc] init];
    program.identifier = identifier;
    program.bundleIdentifier = bundle;
    program.client = client;
    program.mirrors = [NSMutableDictionary dictionary];
    _programs[identifier] = program;
    if ([(id)client isProxy]) {
        NSDistantObject *proxy = (NSDistantObject *)client;
        [proxy setProtocolForProxy:@protocol(SBRemoteClient)];
        NSConnection *connection = [proxy connectionForProxy];
        /* A send to a program that hangs gives up after this. */
        [connection setRequestTimeout:2.0];
        [connection setReplyTimeout:2.0];
        __weak SBRemoteHost *weakSelf = self;
        __weak SBRemoteProgram *weakProgram = program;
        program.observer = [[NSNotificationCenter defaultCenter]
            addObserverForName:NSConnectionDidDieNotification object:connection queue:nil
                    usingBlock:^(NSNotification *note) {
                        (void)note;
                        SBRemoteProgram *gone = weakProgram;
                        if (gone != nil) {
                            [weakSelf drop:gone];
                        }
                    }];
    }
    return program;
}

/* Items of two programs with one bundle identifier (two copies running)
   must not share a saved name, which keys the bar's order. */
- (NSString *)uniqueName:(NSString *)wanted
{
    NSMutableSet *used = [NSMutableSet set];
    for (SBRemoteProgram *program in [_programs allValues]) {
        for (SBRemoteMirror *mirror in [program.mirrors allValues]) {
            [used addObject:mirror.name];
        }
    }
    NSString *name = wanted;
    for (NSUInteger n = 2; [used containsObject:name]; n++) {
        name = [NSString stringWithFormat:@"%@ %lu", wanted, (unsigned long)n];
    }
    return name;
}

- (oneway void)updateItems:(bycopy NSArray *)items client:(bycopy NSString *)identifier
          bundleIdentifier:(bycopy NSString *)bundleIdentifier
                     proxy:(byref id<SBRemoteClient>)client
{
    SBRemoteProgram *program = [self programNamed:identifier bundle:bundleIdentifier
                                           client:client];
    NSMutableSet *kept = [NSMutableSet set];
    for (NSDictionary *state in items) {
        NSString *key = state[@"id"];
        SBRemoteMirror *mirror = program.mirrors[key];
        if (mirror == nil) {
            NSString *wanted = [NSString stringWithFormat:@"%@ %@", program.bundleIdentifier,
                                                          state[@"name"]];
            mirror = [[SBRemoteMirror alloc] initWithName:[self uniqueName:wanted]
                                               identifier:key client:program.client
                                              bar:self.bar];
            program.mirrors[key] = mirror;
        }
        [mirror apply:state];
        [kept addObject:key];
    }
    for (NSString *key in [program.mirrors allKeys]) {
        if (![kept containsObject:key]) {
            [program.mirrors[key] detach];
            [program.mirrors removeObjectForKey:key];
        }
    }
}

@end
