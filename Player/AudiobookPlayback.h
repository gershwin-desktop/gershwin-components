/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef AudiobookPlayback_h
#define AudiobookPlayback_h

#import <Foundation/Foundation.h>

@class Audiobook;
@class AudiobookLibrary;
@class PlayerSession;

/**
 * The book that plays: which book the session's files are, where in the
 * book it is (also while a file is still opening), seeking across its
 * files, and what is kept in the library's memory as it plays, stops,
 * switches books and plays to its end.  Foundation only, main thread
 * only; whoever is the session's delegate passes its state and track
 * changes on to -sessionDidChangeState and -sessionDidChangeTrack.
 */
@interface AudiobookPlayback : NSObject
{
    PlayerSession *_session;
    AudiobookLibrary *_library;
    Audiobook *_book;
}

- (instancetype)initWithSession:(PlayerSession *)session library:(AudiobookLibrary *)library;

@property (nonatomic, readonly) PlayerSession *session;
@property (nonatomic, readonly) AudiobookLibrary *library;
/// The book last played, nil if none (or it was removed).
@property (nonatomic, readonly) Audiobook *book;

/// YES if it is the book last played (by identifier).
- (BOOL)isCurrentBook:(Audiobook *)book;
/// YES while the session has the book open or opening.
- (BOOL)isActive;

/// Keeps the place of the book playing so far, then plays this one there.
- (void)playBook:(Audiobook *)book atTime:(NSTimeInterval)time;
/// Within the file open a seek; else that file opens there.  Stopped,
/// only where it goes on moves.
- (void)seekToTime:(NSTimeInterval)time;
- (void)skipBy:(NSTimeInterval)seconds;
/// Stops after keeping the place.
- (void)stop;
/// Stops and forgets the book (it was removed).
- (void)forgetBook;

/// Book time: where it plays, where a file opening will start, or where
/// it was left.
- (NSTimeInterval)currentTime;
/// Puts the place of the book playing into the library's memory; the
/// caller saves.
- (void)keepPosition;

- (void)sessionDidChangeState;
- (void)sessionDidChangeTrack;

@end

#endif /* AudiobookPlayback_h */
