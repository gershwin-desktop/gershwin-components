/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef Audiobook_h
#define Audiobook_h

#import <Foundation/Foundation.h>

/// Compares file names the way people count: "2" before "10", case and
/// accents ignored, so the chapters of a folder come in reading order.
NSComparisonResult AudiobookNaturalCompare(NSString *a, NSString *b);

/// "5 h 3 min", "12 min", "Less than a minute".
NSString *AudiobookLengthText(NSTimeInterval length);

/// "2 h 10 min left", "10 min left", "Less than a minute left", or
/// "Finished" when nothing is left.
NSString *AudiobookRemainingText(NSTimeInterval remaining);

/// A chapter of a book: part of a file (a chapter mark of an M4B), or a
/// whole file of a folder.
@interface AudiobookChapter : NSObject
{
    NSString *_title;
    NSString *_path;
    NSTimeInterval _fileStart;
    NSTimeInterval _duration;
    NSTimeInterval _bookStart;
}
@property (nonatomic, readonly, copy) NSString *title;
/// The file it is in.
@property (nonatomic, readonly, copy) NSString *path;
/// Where it starts in that file.
@property (nonatomic, readonly) NSTimeInterval fileStart;
@property (nonatomic, readonly) NSTimeInterval duration;
/// Where it starts in the whole book.
@property (nonatomic, readonly) NSTimeInterval bookStart;

- (instancetype)initWithTitle:(NSString *)title path:(NSString *)path
                    fileStart:(NSTimeInterval)fileStart duration:(NSTimeInterval)duration;
@end

/**
 * An audiobook: one file with chapter marks (M4B, M4A, MP3 or anything
 * FFmpeg reads with chapters) or a folder of audio files, each a chapter,
 * read once when the book is added and kept as a property list.  Book
 * time runs over all its chapters; the files and the times in them are
 * what is played.  Foundation only (the tags come through
 * PlayerMediaInfo's FFmpeg).
 */
@interface Audiobook : NSObject
{
    NSString *_identifier;
    NSString *_title;
    NSString *_author;
    NSString *_coverPath;
    NSString *_coverMediaPath;
    NSArray *_chapters;
    NSDate *_added;
}

/// The extensions of the audio files a folder book is made of.
+ (NSArray *)audioExtensions;
/// The files that make the chapters of a folder (its subfolders too), in
/// order: by disc and track number when every file has one in its tags,
/// otherwise by the natural order of their paths.
+ (NSArray *)chapterFilesInFolder:(NSString *)folder;
/// A picture of the book in the folder (cover.jpg, folder.png, front.jpg
/// and the like, or else the only picture there), nil if none.
+ (NSString *)coverFileInFolder:(NSString *)folder;
/// The book of a file or a folder; nil when there is no audio to play.
/// Reads the files, so call it off the main thread for big folders.
+ (instancetype)audiobookWithContentsOfPath:(NSString *)path;
/// A book kept with -propertyList; nil for anything unreadable.
+ (instancetype)audiobookWithPropertyList:(NSDictionary *)plist;
- (NSDictionary *)propertyList;

/// The file or folder it was made of; the key of its position, speed and
/// bookmarks in the PlayerResumeStore.
@property (nonatomic, readonly, copy) NSString *identifier;
@property (nonatomic, readonly, copy) NSString *title;
/// Empty when the tags name nobody.
@property (nonatomic, readonly, copy) NSString *author;
/// The cover picture file: a folder book's picture, or the cover.jpg (or
/// folder or front picture) beside a single file without a picture of its
/// own; nil if none.
@property (nonatomic, readonly, copy) NSString *coverPath;
/// The audio file whose embedded picture is the cover when there is no
/// picture file; nil if none of them has one.
@property (nonatomic, readonly, copy) NSString *coverMediaPath;
@property (nonatomic, readonly, retain) NSArray *chapters;
@property (nonatomic, readonly, retain) NSDate *added;

- (NSTimeInterval)duration;
/// The files to play, in order, each once.
- (NSArray *)files;
/// The chapter playing at this book time (the last one past the end).
- (NSUInteger)chapterIndexAtTime:(NSTimeInterval)time;
/// The file (index into -files) and the time in it for a book time.
- (NSUInteger)fileIndexAtTime:(NSTimeInterval)time offset:(NSTimeInterval *)offset;
/// The book time of a time in one of its files.
- (NSTimeInterval)bookTimeForFileIndex:(NSUInteger)index offset:(NSTimeInterval)offset;
/// Book time where the chapter starts; the end for an index past the last.
- (NSTimeInterval)startOfChapterAtIndex:(NSUInteger)index;
/// Where Previous Chapter goes from this time: the start of the current
/// chapter, or of the one before when it has just begun (3 s).
- (NSTimeInterval)previousChapterStartFromTime:(NSTimeInterval)time;
/// Where Next Chapter goes; -1 from the last chapter.
- (NSTimeInterval)nextChapterStartFromTime:(NSTimeInterval)time;

@end

#endif /* Audiobook_h */
