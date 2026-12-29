/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuInspector.h"

#include <stdlib.h>
#include <time.h>

NSString *const MenuInspectorServiceName = @"io.github.gershwin-desktop.MenuInspector";

/* Item -> source name, weak keys: an item the bar drops takes its
   entry with it.  Guarded by @synchronized on the table. */
static NSMapTable *MenuInspectorSources(void)
{
    static NSMapTable *table = nil;
    @synchronized ([NSMapTable class]) {
        if (table == nil) {
            table = [NSMapTable weakToStrongObjectsMapTable];
        }
    }
    return table;
}

/* Enough for the longest scenario (a storm of 200 switches notes three
   events each); older events are dropped so a long session cannot grow. */
static const NSUInteger MenuInspectorEventLimit = 2000;

@implementation MenuInspector
{
    NSConnection *_connection;
    __weak id<MenuInspectorSource> _source;
    NSMutableArray *_events;
    /* Index of _events[0] among all events ever noted. */
    unsigned long _firstIndex;
}

+ (instancetype)sharedInspector
{
    static MenuInspector *shared = nil;
    if (shared == nil) {
        shared = [[MenuInspector alloc] init];
    }
    return shared;
}

+ (BOOL)isEnabled
{
    /* Read once: the hooks call this on every focus change, and the
       answer cannot change while Menu runs. */
    static int enabled = -1;
    if (enabled < 0) {
        enabled = [[NSUserDefaults standardUserDefaults]
                      boolForKey:@"MenuInspectorEnabled"] ? 1 : 0;
    }
    return enabled == 1;
}

+ (double)monotonicMilliseconds
{
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (double)now.tv_sec * 1000.0 + (double)now.tv_nsec / 1.0e6;
}

/* One name per display, so a test on a private display never meets the
   inspector of a Menu on another one. */
+ (NSString *)serviceNameForDisplay:(const char *)display
{
    NSMutableString *suffix = [NSMutableString string];
    if (display != NULL) {
        for (const char *c = display; *c != '\0'; c++) {
            if ((*c >= '0' && *c <= '9') || (*c >= 'a' && *c <= 'z') ||
                (*c >= 'A' && *c <= 'Z')) {
                [suffix appendFormat:@"%c", *c];
            }
        }
    }
    if ([suffix length] == 0) {
        return MenuInspectorServiceName;
    }
    return [NSString stringWithFormat:@"%@.%@", MenuInspectorServiceName, suffix];
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _events = [NSMutableArray array];
    }
    return self;
}

- (BOOL)startWithSource:(id<MenuInspectorSource>)source
{
    if (![MenuInspector isEnabled] || _connection != nil) {
        return NO;
    }
    _source = source;
    /* Message ports need no name server daemon and stay private to the
       user, which is all a test runner on the same machine needs. */
    NSConnection *connection =
        [NSConnection connectionWithReceivePort:[NSMessagePort port] sendPort:nil];
    [connection setRootObject:self];
    /* Menus are tracked in their own run loop mode and panels run modal:
       a runner asking then must get its answer, not wait for the menu to
       close. */
    [connection addRequestMode:NSEventTrackingRunLoopMode];
    [connection addRequestMode:NSModalPanelRunLoopMode];
    NSString *name = [MenuInspector serviceNameForDisplay:getenv("DISPLAY")];
    if (![connection registerName:name
                   withNameServer:[NSMessagePortNameServer sharedInstance]]) {
        NSLog(@"MenuInspector: the name %@ is taken", name);
        return NO;
    }
    _connection = connection;
    NSLog(@"MenuInspector: answering as %@", name);
    return YES;
}

- (void)noteEvent:(NSString *)kind details:(NSDictionary *)details
{
    NSMutableDictionary *event = [NSMutableDictionary dictionaryWithDictionary:
                                     details ? details : @{}];
    event[@"kind"] = kind;
    event[@"time"] = @([MenuInspector monotonicMilliseconds]);
    @synchronized (self) {
        [_events addObject:event];
        if ([_events count] > MenuInspectorEventLimit) {
            [_events removeObjectAtIndex:0];
            _firstIndex++;
        }
    }
}

- (bycopy NSDictionary *)eventsSince:(unsigned long)index
{
    @synchronized (self) {
        unsigned long next = _firstIndex + [_events count];
        unsigned long start = index < _firstIndex ? _firstIndex : index;
        NSArray *events = @[];
        if (start < next) {
            events = [_events subarrayWithRange:
                         NSMakeRange(start - _firstIndex, next - start)];
        }
        return @{@"events": events, @"next": @(next)};
    }
}

static NSArray *MenuInspectorModifierNames(NSUInteger mask)
{
    NSMutableArray *names = [NSMutableArray array];
    if (mask & NSControlKeyMask) {
        [names addObject:@"control"];
    }
    if (mask & NSAlternateKeyMask) {
        [names addObject:@"alternate"];
    }
    if (mask & NSShiftKeyMask) {
        [names addObject:@"shift"];
    }
    if (mask & NSCommandKeyMask) {
        [names addObject:@"command"];
    }
    return names;
}

+ (void)noteSource:(NSString *)source forItem:(NSMenuItem *)item
{
    if (item == nil || source == nil) {
        return;
    }
    NSMapTable *table = MenuInspectorSources();
    @synchronized (table) {
        [table setObject:source forKey:item];
    }
}

+ (NSString *)sourceOfItem:(NSMenuItem *)item
{
    if (item == nil) {
        return nil;
    }
    NSMapTable *table = MenuInspectorSources();
    @synchronized (table) {
        return [table objectForKey:item];
    }
}

static NSDictionary *MenuInspectorDescribeMenu(NSMenu *menu, NSString *fallbackSource);

static NSDictionary *MenuInspectorDescribeItem(NSMenuItem *item, NSString *fallbackSource)
{
    if ([item isSeparatorItem]) {
        return @{@"separator": @YES};
    }
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[@"title"] = [item title] ? [item title] : @"";
    NSString *source = [MenuInspector sourceOfItem:item];
    if (source == nil) {
        source = fallbackSource;
    }
    if (source != nil) {
        d[@"source"] = source;
    }
    NSString *key = [item keyEquivalent];
    if ([key length] > 0) {
        d[@"key"] = key;
        d[@"modifiers"] = MenuInspectorModifierNames([item keyEquivalentModifierMask]);
    }
    d[@"enabled"] = @([item isEnabled]);
    if ([item state] == NSOnState) {
        d[@"state"] = @"on";
    } else if ([item state] == NSMixedState) {
        d[@"state"] = @"mixed";
    }
    if ([item hasSubmenu]) {
        d[@"submenu"] = MenuInspectorDescribeMenu([item submenu], nil);
    }
    return d;
}

static NSDictionary *MenuInspectorDescribeMenu(NSMenu *menu, NSString *fallbackSource)
{
    if (menu == nil) {
        return @{};
    }
    /* itemArray, not numberOfItems through the delegate: a delegate that
       fills a submenu when asked (Electron's menus through D-Bus) must not
       be asked by a test, or the test changes what it measures. */
    NSMutableArray *items = [NSMutableArray array];
    for (NSMenuItem *item in [menu itemArray]) {
        [items addObject:MenuInspectorDescribeItem(item, fallbackSource)];
    }
    return @{@"title": [menu title] ? [menu title] : @"", @"items": items};
}

+ (NSDictionary *)describeMenu:(NSMenu *)menu
{
    return MenuInspectorDescribeMenu(menu, nil);
}

+ (NSDictionary *)describeBarMenu:(NSMenu *)menu
{
    /* Only the top level falls back to "menu": what a source gave is
       noted when the bar's menu is built (MBNoteSources), so what is left
       there is Menu's own. */
    return MenuInspectorDescribeMenu(menu, @"menu");
}

- (bycopy NSDictionary *)snapshot
{
    id<MenuInspectorSource> source = _source;
    NSMutableDictionary *answer = [NSMutableDictionary dictionary];
    answer[@"implementation"] = @"Menu";
    answer[@"time"] = @([MenuInspector monotonicMilliseconds]);
    if (source == nil) {
        return answer;
    }
    NSDictionary *state = [source inspectorBarState];
    if (state != nil) {
        [answer addEntriesFromDictionary:state];
    }
    answer[@"menu"] = [MenuInspector describeBarMenu:[source inspectorShownMenu]];
    NSArray *extras = [source inspectorExtras];
    answer[@"extras"] = extras ? extras : @[];
    NSRect frame = [source inspectorBarFrame];
    answer[@"barFrame"] = @[@(frame.origin.x), @(frame.origin.y),
                            @(frame.size.width), @(frame.size.height)];
    return answer;
}

@end

void MenuInspectorNote(NSString *kind, NSDictionary *details)
{
    if ([MenuInspector isEnabled]) {
        [[MenuInspector sharedInspector] noteEvent:kind details:details];
    }
}

void MenuInspectorNoteSource(NSMenu *menu, NSString *source)
{
    if (![MenuInspector isEnabled] || menu == nil) {
        return;
    }
    for (NSMenuItem *item in [menu itemArray]) {
        [MenuInspector noteSource:source forItem:item];
    }
}
