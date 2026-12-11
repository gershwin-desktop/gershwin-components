/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLLibraryWriter.h"
#import "PLLibrary.h"
#import "PLDatabase.h"

@implementation PLLibraryWriter
{
    PLLibrary *_library;
    PLDatabase *_database;
    NSOperationQueue *_queue;
    NSTimer *_timer;
    NSUInteger _written;
    NSLock *_lock;
}

- (instancetype)initWithLibrary:(PLLibrary *)library database:(PLDatabase *)database
{
    self = [super init];
    if (self) {
        _library = library;
        _database = database;
        _delay = 0.5;
        _lock = [[NSLock alloc] init];
        _queue = [[NSOperationQueue alloc] init];
        // One at a time and in order: the database has one connection
        [_queue setMaxConcurrentOperationCount:1];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(libraryDidChange:)
                                                     name:PLLibraryDidChangeNotification object:library];
    }
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_timer invalidate];
}

- (NSUInteger)writeCount
{
    [_lock lock];
    NSUInteger n = _written;
    [_lock unlock];
    return n;
}

- (void)libraryDidChange:(NSNotification *)n
{
    // The first change of a burst starts the wait; the others join it
    if (_timer == nil) {
        _timer = [NSTimer scheduledTimerWithTimeInterval:_delay target:self selector:@selector(timerFired:)
                                                userInfo:nil repeats:NO];
    }
}

- (void)timerFired:(NSTimer *)timer
{
    _timer = nil;
    [self flush];
}

- (void)flush
{
    [_timer invalidate];
    _timer = nil;
    PLLibraryChanges *changes = [_library takeChanges];
    if (changes == nil) {
        return;
    }
    PLDatabase *database = _database;
    PLLibrary *library = _library;
    __weak PLLibraryWriter *weakSelf = self;
    NSThread *origin = [NSThread currentThread];
    [_queue addOperationWithBlock:^{
        NSError *error = nil;
        BOOL ok = [database writeChanges:changes error:&error];
        PLLibraryWriter *writer = weakSelf;
        if (ok) {
            [writer countWrite];
            return;
        }
        // The library is changed on its own thread only
        NSDictionary *failure = @{@"changes": changes, @"error": error ?: [NSNull null],
                                  @"library": library};
        [writer performSelector:@selector(writeFailed:) onThread:origin withObject:failure waitUntilDone:NO];
    }];
}

- (void)countWrite
{
    [_lock lock];
    _written++;
    [_lock unlock];
}

- (void)writeFailed:(NSDictionary *)failure
{
    [failure[@"library"] takeBackChanges:failure[@"changes"]];
    NSError *error = failure[@"error"];
    if (_failureHandler) {
        _failureHandler([error isKindOfClass:[NSError class]] ? error : nil);
    }
}

- (void)finishWriting
{
    [self flush];
    [_queue waitUntilAllOperationsAreFinished];
}

- (void)stop
{
    [self finishWriting];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

@end
