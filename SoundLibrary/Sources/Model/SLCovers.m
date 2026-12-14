/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLCovers.h"
#import "SLSongList.h"
#import "Podcast.h"
#import "RadioStation.h"
#include <math.h>

NSSize SLThumbnailSize(NSSize size, CGFloat limit)
{
    if (size.width <= 0 || size.height <= 0 || limit <= 0) {
        return NSZeroSize;
    }
    CGFloat longer = MAX(size.width, size.height);
    if (longer <= limit) {
        return size;
    }
    CGFloat scale = limit / longer;
    return NSMakeSize(MAX(1, round(size.width * scale)), MAX(1, round(size.height * scale)));
}

NSRange SLCoverRange(NSUInteger selected, NSUInteger count, NSUInteger radius)
{
    if (count == 0) {
        return NSMakeRange(0, 0);
    }
    if (selected >= count) {
        selected = count - 1;
    }
    NSUInteger first = selected > radius ? selected - radius : 0;
    NSUInteger end = MIN(count, selected + radius + 1);
    return NSMakeRange(first, end - first);
}

@implementation SLAlbumRowLayout
{
    NSMutableData *_starts;   // NSUInteger: the first row of each group, then the row count
    NSMutableData *_firsts;   // NSUInteger: the index in -tracks of each group's first song
}

- (instancetype)initWithGroups:(NSArray *)groups minimumRows:(NSUInteger (^)(id group))minimum
{
    self = [super init];
    if (self) {
        _groups = [groups copy];
        NSMutableArray *rows = [NSMutableArray array];
        NSMutableArray *tracks = [NSMutableArray array];
        _starts = [NSMutableData dataWithLength:([groups count] + 1) * sizeof(NSUInteger)];
        NSUInteger *starts = [_starts mutableBytes];
        _firsts = [NSMutableData dataWithLength:([groups count] + 1) * sizeof(NSUInteger)];
        NSUInteger *firsts = [_firsts mutableBytes];
        NSUInteger g = 0;
        for (id group in groups) {
            firsts[g] = [tracks count];
            starts[g++] = [rows count];
            NSArray *items = [group tracks];
            [rows addObjectsFromArray:items];
            [tracks addObjectsFromArray:items];
            NSUInteger need = minimum ? minimum(group) : 0;
            for (NSUInteger n = [items count]; n < need; n++) {
                [rows addObject:[NSNull null]];
            }
        }
        starts[g] = [rows count];
        _rows = rows;
        _tracks = tracks;
    }
    return self;
}

- (NSRange)rowsOfGroup:(NSUInteger)group
{
    if (group >= [_groups count]) {
        return NSMakeRange(NSNotFound, 0);
    }
    const NSUInteger *starts = [_starts bytes];
    return NSMakeRange(starts[group], starts[group + 1] - starts[group]);
}

- (NSUInteger)groupOfRow:(NSUInteger)row
{
    NSUInteger count = [_groups count];
    const NSUInteger *starts = [_starts bytes];
    if (count == 0 || row >= starts[count]) {
        return NSNotFound;
    }
    // The last group starting at or before the row
    NSUInteger low = 0, high = count - 1;
    while (low < high) {
        NSUInteger mid = (low + high + 1) / 2;
        if (starts[mid] <= row) {
            low = mid;
        } else {
            high = mid - 1;
        }
    }
    return low;
}

- (NSUInteger)trackIndexOfRow:(NSUInteger)row
{
    NSUInteger group = [self groupOfRow:row];
    if (group == NSNotFound) {
        return NSNotFound;
    }
    const NSUInteger *starts = [_starts bytes];
    const NSUInteger *firsts = [_firsts bytes];
    NSUInteger offset = row - starts[group];
    NSUInteger songs = (group + 1 < [_groups count] ? firsts[group + 1] : [_tracks count]) - firsts[group];
    return offset < songs ? firsts[group] + offset : NSNotFound;
}

@end

@implementation SLCoverItem

+ (instancetype)itemWithTitle:(NSString *)title subtitle:(NSString *)subtitle
                        badge:(NSString *)badge object:(id)object
{
    SLCoverItem *item = [[self alloc] init];
    item->_title = [title copy];
    item->_subtitle = [subtitle copy];
    item->_badge = [badge copy];
    item->_object = object;
    return item;
}

@end

NSArray *SLCoverItemsOfAlbums(NSArray *albums)
{
    NSMutableArray *items = [NSMutableArray arrayWithCapacity:[albums count]];
    for (SLAlbum *album in albums) {
        SLCoverItem *item = [SLCoverItem itemWithTitle:[album.title length] ? album.title : NSLocalizedString(@"Unknown Album", nil)
                                              subtitle:[album.artist length] ? album.artist : NSLocalizedString(@"Unknown Artist", nil)
                                                 badge:nil object:album];
        item.tracks = album.tracks;
        [items addObject:item];
    }
    return items;
}

NSString *SLUnplayedBadge(NSInteger count)
{
    return count > 0 ? [NSString stringWithFormat:@"%ld", (long)count] : nil;
}

NSArray *SLCoverItemsOfPodcasts(NSArray *shows, NSInteger (^unplayed)(id show))
{
    NSMutableArray *items = [NSMutableArray arrayWithCapacity:[shows count]];
    for (Podcast *show in shows) {
        NSString *title = [[show name] length] ? [show name] : [show feedURL];
        [items addObject:[SLCoverItem itemWithTitle:title ?: NSLocalizedString(@"Podcast", nil) subtitle:[show artistName] ?: @""
                                              badge:unplayed ? SLUnplayedBadge(unplayed(show)) : nil
                                             object:show]];
    }
    return items;
}

NSArray *SLCoverItemsOfStations(NSArray *stations)
{
    NSMutableArray *items = [NSMutableArray arrayWithCapacity:[stations count]];
    for (RadioStation *station in stations) {
        NSString *name = [[station name] length] ? [station name] : NSLocalizedString(@"Radio Station", nil);
        [items addObject:[SLCoverItem itemWithTitle:name subtitle:[station subtext] ?: @""
                                              badge:nil object:station]];
    }
    return items;
}

NSUInteger SLIndexOfCoverObject(NSArray *items, id object)
{
    if (object == nil) {
        return NSNotFound;
    }
    return [items indexOfObjectPassingTest:^BOOL(SLCoverItem *item, NSUInteger i, BOOL *stop) {
        return [item.object isEqual:object];
    }];
}

NSArray *SLTracksOfCoverItems(NSArray *items, NSIndexSet *indexes)
{
    NSMutableArray *tracks = [NSMutableArray array];
    [indexes enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        if (i >= [items count]) {
            *stop = YES;
            return;
        }
        NSArray *beneath = [items[i] tracks];
        if (beneath != nil) {
            [tracks addObjectsFromArray:beneath];
        }
    }];
    return tracks;
}

NSIndexSet *SLIndexesOfCoverItemsWithTracks(NSArray *items, NSArray *tracks)
{
    NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];
    if ([tracks count] == 0) {
        return indexes;
    }
    // Songs are the same objects from one filtering to the next, while
    // the albums holding them are made anew
    NSHashTable *wanted = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (id t in tracks) {
        [wanted addObject:t];
    }
    [items enumerateObjectsUsingBlock:^(SLCoverItem *item, NSUInteger i, BOOL *stop) {
        for (id t in item.tracks) {
            if ([wanted containsObject:t]) {
                [indexes addIndex:i];
                break;
            }
        }
    }];
    return indexes;
}

CGFloat SLCoverPaneHeight(CGFloat height, double fraction, CGFloat minCovers, CGFloat minList)
{
    if (height <= 0) {
        return 0;
    }
    if (!(fraction > 0 && fraction < 1)) {
        fraction = 0.45;
    }
    if (height < minCovers + minList) {
        // No room for both minimums: share what there is by the fraction
        return floor(height * fraction);
    }
    return floor(MAX(minCovers, MIN(height - minList, height * fraction)));
}
