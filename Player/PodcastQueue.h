/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PodcastQueue_h
#define PodcastQueue_h

#import <Foundation/Foundation.h>

@class PodcastEpisode;
@class PodcastSharedFile;

/// One episode waiting in Up Next, with the show it belongs to.
@interface PodcastQueueItem : NSObject
{
@private
    PodcastEpisode *_episode;
    NSString *_feedURL;
    NSString *_showName;
}
@property (nonatomic, retain) PodcastEpisode *episode;
@property (nonatomic, copy) NSString *feedURL;
@property (nonatomic, copy) NSString *showName;
@end

/**
 * PodcastQueue
 *
 * Up Next: the episodes to play one after the other, put there with
 * Play Next (to the front) or Play Later (to the end), kept between
 * launches in a property list. An episode is in it once at most.
 */
@interface PodcastQueue : NSObject
{
@private
    NSString *_path;
    PodcastSharedFile *_file;
    NSDate *_lastLook;
    NSMutableArray *_items;
}

- (instancetype)initWithFile:(NSString *)path;

/// PodcastQueueItem objects, the next first.
- (NSArray *)items;
- (NSUInteger)count;
- (BOOL)containsEpisode:(PodcastEpisode *)episode;
/// Puts the episode first (NEXT) or last; one queued already moves there.
- (void)addEpisode:(PodcastEpisode *)episode feedURL:(NSString *)feedURL showName:(NSString *)showName
              next:(BOOL)next;
- (void)removeEpisode:(PodcastEpisode *)episode;
/// Takes the next item out of the queue; nil when it is empty.
- (PodcastQueueItem *)popNext;
- (void)moveItemAtIndex:(NSUInteger)from toIndex:(NSUInteger)to;
/// Moves the items at ROWS above the item at ROW as a list shows them
/// before the move (a row past the last puts them at the end), keeping
/// their order: what dragging rows in a list does.
- (void)moveItemsAtIndexes:(NSIndexSet *)rows toRow:(NSUInteger)row;
- (void)clear;

/// Writes the queue atomically.
- (BOOL)save;
/// Reads the file again if the other program wrote it since; YES if it
/// was. Done on its own, at most every second, when -items is asked.
- (BOOL)reloadIfChanged;

@end

#endif /* PodcastQueue_h */
