/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLCardWatcher.h"
#import "PLCameraCard.h"
#import "PLMainThread.h"

NSString *const PLCardsDidChangeNotification = @"PLCardsDidChangeNotification";

static const NSTimeInterval kInterval = 2.0;

@implementation PLCardWatcher
{
    NSTimer *_timer;
    BOOL _looking;
    /// Asked for while a look ran, which may have read the mounts before
    /// the change the asker knows of.
    BOOL _lookAgain;
    /// Run after the next look that began after they were asked for.
    NSMutableArray *_waiting;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _cards = @[];
        _waiting = [NSMutableArray array];
    }
    return self;
}

- (void)start
{
    if (_timer) {
        return;
    }
    _timer = [NSTimer scheduledTimerWithTimeInterval:kInterval target:self selector:@selector(tick:)
                                            userInfo:nil repeats:YES];
    [self lookNow];
}

- (void)stop
{
    [_timer invalidate];
    _timer = nil;
}

- (void)tick:(NSTimer *)timer
{
    [self lookNow];
}

- (void)lookNow
{
    if (_looking) {
        _lookAgain = YES;
        return;
    }
    _looking = YES;
    _lookAgain = NO;
    // The blocks asked for so far are run after this look
    NSArray *then = [_waiting copy];
    [_waiting removeAllObjects];
    [NSThread detachNewThreadSelector:@selector(look:) toTarget:self withObject:then];
}

- (void)lookNowThen:(void (^)(void))done
{
    [_waiting addObject:[done copy]];
    if (_looking) {
        _lookAgain = YES;
        return;
    }
    [self lookNow];
}

- (void)look:(NSArray *)then
{
    @autoreleasepool {
        NSArray *(^finder)(void) = self.finder;
        NSArray *found = finder ? finder() : [PLCardDetector currentCards];
        __weak PLCardWatcher *weakSelf = self;
        PLOnMainThread(^{
            PLCardWatcher *watcher = weakSelf;
            if (watcher == nil) {
                return;
            }
            watcher->_looking = NO;
            if (![found isEqual:watcher->_cards]) {
                watcher->_cards = [found copy];
                [[NSNotificationCenter defaultCenter] postNotificationName:PLCardsDidChangeNotification
                                                                    object:watcher];
            }
            for (void (^done)(void) in then) {
                done();
            }
            if (watcher->_lookAgain) {
                [watcher lookNow];
            }
        });
    }
}

@end
