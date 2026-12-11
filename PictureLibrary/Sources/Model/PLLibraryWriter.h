/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLLibraryWriter_h
#define PLLibraryWriter_h

#import <Foundation/Foundation.h>

@class PLLibrary;
@class PLDatabase;

/**
 * Writes a library's changes to its database in the background.  A
 * change is not written at once: the writer waits DELAY for more, so a
 * burst of changes (a slider dragged, many photos rated) becomes one
 * transaction.  The changes are taken on the library's thread, as
 * copies, and written on a thread of the writer's own, which alone uses
 * the database.
 */
@interface PLLibraryWriter : NSObject

/// Seconds a change waits for others; 0.5 unless set.
@property (nonatomic, assign) NSTimeInterval delay;
/// Called on the library's thread when writing failed; the changes are
/// written again with the next ones.
@property (nonatomic, copy) void (^failureHandler)(NSError *error);
/// How many sets of changes were written, for tests.
@property (nonatomic, readonly) NSUInteger writeCount;

/// Watches LIBRARY for changes (PLLibraryDidChangeNotification) and
/// writes them to DATABASE.
- (instancetype)initWithLibrary:(PLLibrary *)library database:(PLDatabase *)database;

/// Takes what has changed now and queues it, without waiting.
- (void)flush;
/// Flushes and waits until everything is written, as when quitting.
- (void)finishWriting;
/// Stops watching; what has changed is written first.
- (void)stop;

@end

#endif /* PLLibraryWriter_h */
