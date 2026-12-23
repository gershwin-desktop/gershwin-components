/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "StatusItemRefresh.h"
#include <math.h>
#import <objc/runtime.h>

@implementation StatusItemRefresh
{
    NSStatusItem *_item;
    NSTimeInterval _interval;
    void (^_action)(void);
    NSTimer *_timer;
}

- (instancetype)initWithItem:(NSStatusItem *)item
                    interval:(NSTimeInterval)interval
                      action:(void (^)(void))action
{
    self = [super init];
    if (self) {
        _item = item;
        /* Nothing on the bar needs to change more often than this
           (ARCHITECTURE "Timers"). */
        _interval = MAX(1.0, interval);
        _action = [action copy];
        [_item addObserver:self forKeyPath:@"visible" options:0 context:NULL];
        [self follow];
    }
    return self;
}

- (void)dealloc
{
    [self stop];
}

- (void)stop
{
    [_timer invalidate];
    _timer = nil;
    [_item removeObserver:self forKeyPath:@"visible"];
    _item = nil;
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object
                        change:(NSDictionary *)change context:(void *)context
{
    [self follow];
}

/* A hidden item reads nothing: its bundle stays loaded whether it shows,
   so its values are not worth a process or a request. */
- (void)follow
{
    if (![_item isVisible]) {
        [_timer invalidate];
        _timer = nil;
        return;
    }
    if (_timer != nil) {
        return;
    }
    __weak StatusItemRefresh *weakSelf = self;
    _timer = [NSTimer timerWithTimeInterval:_interval repeats:YES block:^(NSTimer *timer) {
        StatusItemRefresh *strongSelf = weakSelf;
        if (strongSelf != nil) {
            strongSelf->_action();
        }
    }];
    /* An open menu runs the event tracking mode; the values keep up. */
    for (NSString *mode in @[ NSDefaultRunLoopMode, NSEventTrackingRunLoopMode ]) {
        [[NSRunLoop currentRunLoop] addTimer:_timer forMode:mode];
    }
    _action();
}

@end

NSImage *StatusItemImage(Class owner, NSString *name)
{
    static NSMutableDictionary *images;
    NSString *path = name != nil ? [[NSBundle bundleForClass:owner] pathForImageResource:name] : nil;
    if (path == nil) {
        return nil;
    }
    if (images == nil) {
        images = [NSMutableDictionary dictionary];
    }
    NSImage *image = images[path];
    if (image == nil) {
        image = [[NSImage alloc] initWithContentsOfFile:path];
        if (image != nil) {
            images[path] = image;
        }
    }
    return image;
}

/* What a running GNUstep application answers over Distributed Objects
   (the Workspace's services manager). */
@protocol StatusItemURLOpening
- (BOOL)application:(NSApplication *)application openURL:(NSURL *)url;
@end

/* Menu's crash handler gives a thread an alternate signal stack, so a stack
   overflow on it is reported (S38); weak, since tools and the other Menu
   that load this code have none. */
extern void MBCrashHandlerPrepareThread(void) __attribute__((weak));

/* Through the running Workspace, which knows the person's browser
   (NSWorkspace would start it with an argument browsers ignore); on a
   thread, as the Workspace may answer slowly or show an alert. */
void StatusItemOpenURL(NSURL *url)
{
    [NSThread detachNewThreadWithBlock:^{
        if (MBCrashHandlerPrepareThread != NULL) {
            MBCrashHandlerPrepareThread();
        }
        BOOL opened = NO;
        @try {
            id<StatusItemURLOpening> workspace = (id)[NSConnection
                rootProxyForConnectionWithRegisteredName:@"Workspace" host:@""];
            opened = [workspace application:nil openURL:url];
        } @catch (NSException *exception) {
            NSLog(@"Menu: the Workspace did not open %@: %@", url, exception);
        }
        if (!opened) {
            NSLog(@"Menu: could not open %@ through the Workspace", url);
            NSBeep();
        }
    }];
}

@interface StatusItemPaneOpener : NSObject
@end

@implementation StatusItemPaneOpener

/* A task, not NSWorkspace, which would wait on System Preferences over
   Distributed Objects on the thread that draws the bar (Q367). */
+ (void)openPane:(NSMenuItem *)sender
{
    NSString *app = [[NSWorkspace sharedWorkspace] fullPathForApplication:@"SystemPreferences"];
    NSString *executable = app != nil ? [[NSBundle bundleWithPath:app] executablePath] : nil;
    @try {
        if (executable == nil) {
            [NSException raise:NSGenericException format:@"System Preferences is not installed"];
        }
        [NSTask launchedTaskWithLaunchPath:executable arguments:@[ [sender representedObject] ]];
    } @catch (NSException *exception) {
        NSLog(@"Menu: the %@ pane did not open: %@", [sender representedObject], exception);
        NSBeep();
    }
}

@end

NSMenuItem *StatusItemPreferencesItem(NSString *pane, NSString *label)
{
    NSString *title = [NSString stringWithFormat:
        NSLocalizedString(@"Open %@ Preferences...",
                          @"Menu extra: opens the extra's pane in System Preferences"), label];
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:@selector(openPane:)
                                           keyEquivalent:@""];
    [item setTarget:[StatusItemPaneOpener class]];
    [item setRepresentedObject:pane];
    return item;
}

/* The menu's delegate, kept with the menu; the owner is not kept by it. */
@interface StatusItemMenuFiller : NSObject
{
@public
    __weak id _owner;
    BOOL _filling;
}
@end

@implementation StatusItemMenuFiller

- (void)menuNeedsUpdate:(NSMenu *)menu
{
    if (_filling) {
        return;
    }
    _filling = YES;
    @try {
        [menu removeAllItems];
        [_owner fillMenu:menu];
    } @finally {
        _filling = NO;
    }
}

/* For an owner that reads afresh at each opening (WLAN), in a Menu that
   says when a menu opens. */
- (void)menuWillOpen:(NSMenu *)menu
{
    if ([_owner respondsToSelector:@selector(menuWillOpen:)]) {
        [_owner menuWillOpen:menu];
    }
}

@end

static char StatusItemFillerKey;

NSStatusItem *StatusItemMake(id owner, NSString *menuTitle)
{
    NSStatusItem *item = [[NSStatusBar systemStatusBar] statusItemWithLength:0];
    if (item == nil) {
        return nil;
    }
    NSMenu *menu = [[NSMenu alloc] initWithTitle:menuTitle];
    [menu setAutoenablesItems:NO];
    StatusItemMenuFiller *filler = [StatusItemMenuFiller new];
    filler->_owner = owner;
    objc_setAssociatedObject(menu, &StatusItemFillerKey, filler, OBJC_ASSOCIATION_RETAIN);
    /* GNUstep declares every delegate method required; only
       -menuNeedsUpdate: is used. */
    [menu setDelegate:(id<NSMenuDelegate>)filler];
    [item setMenu:menu];
    return item;
}

/* The old extras' padding around their text (8) and the bar's on both
   sides of an item (4 each).  Images are compared as StatusItemImage
   keeps them. */
void StatusItemShow(NSStatusItem *item, NSString *title, NSImage *image, NSString *sample)
{
    NSStatusBarButton *button = [item button];
    title = title ?: @"";
    if ([button image] == image && [[button title] isEqualToString:title] && [item length] != 0.0) {
        return;
    }
    if ([button image] != image) {
        [button setImage:image];
    }
    if (![[button title] isEqualToString:title]) {
        [button setTitle:title];
    }
    if ([title length] == 0 && image == nil) {
        [item setLength:0.0];
        return;
    }
    NSFont *font = [NSFont menuBarFontOfSize:0];
    CGFloat width = ceil([sample ?: title sizeWithAttributes:@{NSFontAttributeName: font}].width) + 16.0;
    if (image != nil) {
        width += [image size].width + GSCellTextImageXDist;
    }
    [item setLength:width];
}

NSMenuItem *StatusItemAddLine(NSMenu *menu, NSString *title, SEL action, id target)
{
    NSMenuItem *line = [[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:@""];
    [line setTarget:target];
    [line setEnabled:action != NULL];
    [menu addItem:line];
    return line;
}

NSString *StatusItemLocalizedString(NSString *key)
{
    return [[NSBundle bundleForClass:[StatusItemRefresh class]] localizedStringForKey:key
                                                                              value:@""
                                                                              table:nil];
}
