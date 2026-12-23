/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef AudiobookLibrary_h
#define AudiobookLibrary_h

#import <Foundation/Foundation.h>

@class Audiobook;
@class PlayerResumeStore;

/**
 * The books the user added, kept as a property list next to the playback
 * memory in Player's Application Support folder; where each book was left,
 * its speed and its bookmarks are in the PlayerResumeStore under the
 * book's identifier.  Foundation only, main thread only.
 */
@interface AudiobookLibrary : NSObject
{
    NSString *_path;
    NSMutableArray *_books;
    PlayerResumeStore *_store;
    BOOL _listUnsaved;     // a change of the list not written yet
}

/// ~/Library/Application Support/Player/Audiobooks.plist
+ (NSString *)defaultPath;
/// The books at +defaultPath, with PlayerResumeStore's shared store.
+ (instancetype)sharedLibrary;

/// Reads the books at the path (nil: kept in memory only).
- (instancetype)initWithPath:(NSString *)path store:(PlayerResumeStore *)store;

@property (nonatomic, readonly) PlayerResumeStore *store;
/// The books, the one added last first.
- (NSArray *)books;
- (Audiobook *)bookWithIdentifier:(NSString *)identifier;
/// Adds the book, or replaces the one of the same file or folder (read
/// again) at its place; returns NO if it was there already.
- (BOOL)addBook:(Audiobook *)book;
/// Removes the book; its memory goes too.
- (void)removeBook:(Audiobook *)book;

/// Book time where it was left; 0 for a book not started.
- (NSTimeInterval)positionOfBook:(Audiobook *)book;
- (void)setPosition:(NSTimeInterval)position ofBook:(Audiobook *)book;
/// Where playing goes on now, with the rewind after a long pause.
- (NSTimeInterval)resumePositionOfBook:(Audiobook *)book;
- (float)speedOfBook:(Audiobook *)book;
- (void)setSpeed:(float)speed ofBook:(Audiobook *)book;
/// 0 to 1.
- (double)progressOfBook:(Audiobook *)book;
/// Listening time left at the book's own speed.
- (NSTimeInterval)remainingTimeOfBook:(Audiobook *)book;
/// AudiobookRemainingText of the time left, or the length of a book not
/// started yet ("5 h 3 min").
- (NSString *)progressTextOfBook:(Audiobook *)book;

/// Writes the list and the memory, each only if it changed.
- (BOOL)save;

@end

#endif /* AudiobookLibrary_h */
