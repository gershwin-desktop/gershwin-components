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
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _cards = @[];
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
        return;
    }
    _looking = YES;
    [NSThread detachNewThreadSelector:@selector(look) toTarget:self withObject:nil];
}

- (void)look
{
    @autoreleasepool {
        NSArray *found = [PLCardDetector currentCards];
        __weak PLCardWatcher *weakSelf = self;
        PLOnMainThread(^{
            PLCardWatcher *watcher = weakSelf;
            if (watcher == nil) {
                return;
            }
            watcher->_looking = NO;
            if ([found isEqual:watcher->_cards]) {
                return;
            }
            watcher->_cards = [found copy];
            [[NSNotificationCenter defaultCenter] postNotificationName:PLCardsDidChangeNotification
                                                                object:watcher];
        });
    }
}

@end
