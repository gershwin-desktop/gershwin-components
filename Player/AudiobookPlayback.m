/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AudiobookPlayback.h"
#import "Audiobook.h"
#import "AudiobookLibrary.h"
#import "PlayerSession.h"
#import "PlayerPlaylist.h"

@implementation AudiobookPlayback

@synthesize session = _session;
@synthesize library = _library;
@synthesize book = _book;

- (instancetype)initWithSession:(PlayerSession *)session library:(AudiobookLibrary *)library
{
    self = [super init];
    if (self) {
        _session = [session retain];
        _library = [library retain];
    }
    return self;
}

- (void)dealloc
{
    [_session release];
    [_library release];
    [_book release];
    [super dealloc];
}

- (BOOL)isCurrentBook:(Audiobook *)book
{
    return book && _book && [[book identifier] isEqualToString:[_book identifier]];
}

- (BOOL)isActive
{
    PlayerPlaybackState state = [_session state];
    return _book && state != PlayerPlaybackStopped && state != PlayerPlaybackEmpty;
}

// While books are switched the session still has the files of the one
// before: its file index and time say nothing about this book then
- (BOOL)sessionHoldsBook
{
    return _book && [[[_session playlist] items] isEqualToArray:[_book files]];
}

// The session's place in the book, or -1 when it has none.  A file still
// opening is where it will start: skips in quick succession across the
// end of a file add up from there, not from the place kept before.
- (NSTimeInterval)sessionTime
{
    PlayerPlaybackState state = [_session state];
    NSUInteger index = [[_session playlist] currentIndex];
    if (![self sessionHoldsBook] || index == NSNotFound
        || (state != PlayerPlaybackPlaying && state != PlayerPlaybackPaused
            && state != PlayerPlaybackOpening)) {
        return -1;
    }
    return [_book bookTimeForFileIndex:index offset:[_session position]];
}

- (NSTimeInterval)currentTime
{
    if (!_book) {
        return 0;
    }
    NSTimeInterval time = [self sessionTime];
    return time >= 0 ? time : [_library positionOfBook:_book];
}

- (void)keepPosition
{
    NSTimeInterval time = [self sessionTime];
    if (time >= 0) {
        [_library setPosition:time ofBook:_book];
    }
}

- (void)playBook:(Audiobook *)book atTime:(NSTimeInterval)time
{
    if (!book) {
        return;
    }
    if (_book && ![self isCurrentBook:book]) {
        [self keepPosition];
    }
    [_book release];
    _book = [book retain];
    [_session setPlaybackRate:[_library speedOfBook:book]];
    [_library setPosition:time ofBook:book];
    NSTimeInterval offset = 0;
    NSUInteger index = [book fileIndexAtTime:time offset:&offset];
    if (index == NSNotFound) {
        return;
    }
    [_session playItems:[book files] fromIndex:index atTime:offset > 0 ? offset : -1];
}

- (void)seekToTime:(NSTimeInterval)time
{
    if (!_book) {
        return;
    }
    time = MAX(0, MIN(time, [_book duration] - 0.5));
    NSTimeInterval offset = 0;
    NSUInteger index = [_book fileIndexAtTime:time offset:&offset];
    PlayerPlaybackState state = [_session state];
    BOOL active = state == PlayerPlaybackPlaying || state == PlayerPlaybackPaused
        || state == PlayerPlaybackOpening;
    if (active && [self sessionHoldsBook] && index == [[_session playlist] currentIndex]) {
        // A file still opening starts there; it is not opened again
        [_session seekToTime:offset];
    } else if (state == PlayerPlaybackStopped || state == PlayerPlaybackEmpty) {
        [_library setPosition:time ofBook:_book];
    } else {
        [_session playItems:[_book files] fromIndex:index atTime:offset];
    }
}

- (void)skipBy:(NSTimeInterval)seconds
{
    [self seekToTime:[self currentTime] + seconds];
}

- (void)stop
{
    [self keepPosition];
    [_session stop];
}

// Gone before the session stops, so what is told of the stop, an error
// of the book's included, is not told of a book that is no more
- (void)forgetBook
{
    [_book release];
    _book = nil;
    [_session stop];
}

- (void)sessionDidChangeState
{
    if ([_session state] == PlayerPlaybackStopped && [_session playedThrough] && [self sessionHoldsBook]) {
        // Heard to the end: the next Play starts over.  Only the session
        // knows this; a place near the end may as well be a Stop there.
        [_library setPosition:[_book duration] ofBook:_book];
        return;
    }
    [self keepPosition];
}

- (void)sessionDidChangeTrack
{
    [self keepPosition];
}

@end
