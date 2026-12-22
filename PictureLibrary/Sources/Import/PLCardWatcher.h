/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLCardWatcher_h
#define PLCardWatcher_h

#import <Foundation/Foundation.h>

/// Posted on the main thread when a card was mounted or went away.
extern NSString *const PLCardsDidChangeNotification;

/**
 * Looks for mounted cards every two seconds.  The looking is done on a
 * thread of its own, so a mount that does not answer never holds up
 * the window; while one look runs no other starts.
 */
@interface PLCardWatcher : NSObject

/// PLCameraCard objects, sorted by name.
@property (nonatomic, readonly, copy) NSArray *cards;

- (void)start;
- (void)stop;
/// Looks at once, as after an eject.
- (void)lookNow;
/// Looks at once and runs DONE on the main thread when the cards are
/// known, after any change was announced: what is said next (the notice
/// after an import) is said about the cards as they are.
- (void)lookNowThen:(void (^)(void))done;
/// Finds the cards; PLCardDetector's by default.
@property (nonatomic, copy) NSArray *(^finder)(void);

@end

#endif /* PLCardWatcher_h */
