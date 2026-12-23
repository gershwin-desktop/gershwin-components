/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PlayerResumeStore_h
#define PlayerResumeStore_h

#import <Foundation/Foundation.h>

@class PodcastSharedFile;

/// The speeds an item can be played at.
extern const float PlayerResumeMinimumSpeed;   // 0.5
extern const float PlayerResumeMaximumSpeed;   // 3.0
/// How much is replayed on resuming after a long pause, and how long a
/// pause has to be for that.
extern const NSTimeInterval PlayerResumeDefaultRewind;         // 5 s
extern const NSTimeInterval PlayerResumeDefaultRewindAfterPause; // 60 s

/// Where playback goes on after a pause of `paused` seconds at `position`:
/// `rewind` seconds earlier once the pause is longer than `threshold`, so
/// the listener hears again what they had heard last; never before 0.
NSTimeInterval PlayerResumeTimeAfterPause(NSTimeInterval position, NSTimeInterval paused,
                                          NSTimeInterval rewind, NSTimeInterval threshold);

/// A remembered place in an item, with an optional note.
@interface PlayerBookmark : NSObject
{
    NSTimeInterval _time;
    NSString *_note;
    NSDate *_created;
    NSString *_identifier;
}
@property (nonatomic, readonly) NSTimeInterval time;
/// Never nil; empty without a note.
@property (nonatomic, readonly, copy) NSString *note;
@property (nonatomic, readonly, retain) NSDate *created;
/// Unique among the bookmarks of the store, to remove this one.
@property (nonatomic, readonly, copy) NSString *identifier;
@end

/**
 * What Player remembers per item between plays: where it was left (and
 * when, for the rewind on resume), the speed it plays at, and bookmarks.
 * An item is any media with a stable key - a file path, a book's folder,
 * an episode's guid - so audiobooks, podcasts and anything else share
 * one store.  Foundation only; kept as a property list file, by default
 * in Player's Application Support folder (+defaultPath), which Player and
 * SoundLibrary use at once: what the other program writes is read again
 * (at most every second when asked, or at -reloadIfChanged), and a save
 * keeps what the other wrote meanwhile.  Main thread only.
 */
@interface PlayerResumeStore : NSObject
{
    NSString *_path;
    PodcastSharedFile *_file;
    NSDate *_lastLook;
    NSMutableDictionary *_items;   // key -> NSMutableDictionary
    BOOL _dirty;
    NSTimeInterval _rewindSeconds;
    NSTimeInterval _rewindAfterPause;
    unsigned long _bookmarkSerial;
}

/// ~/Library/Application Support/Player/Playback Memory.plist
+ (NSString *)defaultPath;
/// The store at +defaultPath, read once.
+ (instancetype)sharedStore;
/// The speed in the range the store keeps (1 for no number).
+ (float)clampedSpeed:(float)speed;

/// Reads the file at the path if there is one; nil keeps nothing on disk.
- (instancetype)initWithPath:(NSString *)path;

@property (nonatomic, readonly, copy) NSString *path;
/// Default PlayerResumeDefaultRewind and PlayerResumeDefaultRewindAfterPause.
@property (nonatomic, assign) NSTimeInterval rewindSeconds;
@property (nonatomic, assign) NSTimeInterval rewindAfterPause;

/// Reads the file again if another program wrote it since and nothing
/// is waiting to be saved here; YES if it was read again.
- (BOOL)reloadIfChanged;

/// Every item something is remembered of.
- (NSArray *)keys;
/// Forgets everything about the item.
- (void)forgetKey:(NSString *)key;

- (BOOL)hasPositionForKey:(NSString *)key;
/// Seconds from the start of the item; 0 when none is kept.
- (NSTimeInterval)positionForKey:(NSString *)key;
/// When the position was kept; nil when none is.
- (NSDate *)dateOfPositionForKey:(NSString *)key;
/// Keeps the position, dated now.
- (void)setPosition:(NSTimeInterval)position forKey:(NSString *)key;
- (void)setPosition:(NSTimeInterval)position forKey:(NSString *)key atDate:(NSDate *)date;
/// Where to go on at `now`: the kept position, rewound by the rewind rule
/// for the time since it was kept.
- (NSTimeInterval)resumePositionForKey:(NSString *)key atDate:(NSDate *)now;

/// 1 unless another speed was kept for the item.
- (float)speedForKey:(NSString *)key;
/// Kept clamped to PlayerResumeMinimumSpeed...PlayerResumeMaximumSpeed.
- (void)setSpeed:(float)speed forKey:(NSString *)key;

/// PlayerBookmark objects, in the order of their times.
- (NSArray *)bookmarksForKey:(NSString *)key;
- (PlayerBookmark *)addBookmarkAtTime:(NSTimeInterval)time note:(NSString *)note
                               forKey:(NSString *)key;
/// NO if the item has no such bookmark (matched by identifier).
- (BOOL)removeBookmark:(PlayerBookmark *)bookmark forKey:(NSString *)key;

/// Something changed since the file was read or written.
- (BOOL)isDirty;
/// Writes the file (making its folder) if anything changed; YES when
/// everything is on disk, also for a store without a path.
- (BOOL)save;

@end

#endif /* PlayerResumeStore_h */
