/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "StatusItemRefresh.h"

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
    NSString *path = [[NSBundle bundleForClass:owner] pathForImageResource:name];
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
