/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PodcastQueue.h"
#import "PodcastSharedFile.h"
#import "PodcastEpisode.h"

@implementation PodcastQueueItem

@synthesize episode = _episode;
@synthesize feedURL = _feedURL;
@synthesize showName = _showName;

- (void)dealloc
{
    [_episode release];
    [_feedURL release];
    [_showName release];
    [super dealloc];
}

@end

@implementation PodcastQueue

- (instancetype)initWithFile:(NSString *)path
{
    if ((self = [super init])) {
        _path = [path copy];
        _items = [[NSMutableArray alloc] init];
        if (path) {
            _file = [[PodcastSharedFile alloc] initWithPath:path];
            [self takePropertyList:[_file read]];
        }
    }
    return self;
}

/// Kept by episode, so that what each program queued or took meanwhile
/// is merged; Order says the place (a list, as kept before, is read too)
- (void)takePropertyList:(id)plist
{
    [_items removeAllObjects];
    NSArray *entries = [plist isKindOfClass:[NSArray class]] ? plist : nil;
    NSDictionary *byEpisode = [plist isKindOfClass:[NSDictionary class]] ? [plist objectForKey:@"Up Next"] : nil;
    if ([byEpisode isKindOfClass:[NSDictionary class]]) {
        entries = [[byEpisode allValues] sortedArrayUsingComparator:^NSComparisonResult(id x, id y) {
            id a = [x isKindOfClass:[NSDictionary class]] ? [x objectForKey:@"Order"] : nil;
            id b = [y isKindOfClass:[NSDictionary class]] ? [y objectForKey:@"Order"] : nil;
            double da = [a isKindOfClass:[NSNumber class]] ? [a doubleValue] : 0;
            double db = [b isKindOfClass:[NSNumber class]] ? [b doubleValue] : 0;
            return da < db ? NSOrderedAscending : da > db ? NSOrderedDescending : NSOrderedSame;
        }];
    }
    {
        {
            for (NSDictionary *entry in entries) {
                if (![entry isKindOfClass:[NSDictionary class]]) {
                    continue;
                }
                PodcastEpisode *e = [PodcastEpisode episodeWithPropertyList:[entry objectForKey:@"Episode"]];
                id feed = [entry objectForKey:@"Feed"];
                id show = [entry objectForKey:@"Show"];
                if ([e feedURL] == nil && [feed isKindOfClass:[NSString class]]) {
                    [e setFeedURL:feed];
                }
                if (e == nil || [self containsEpisode:e]) {
                    continue;
                }
                PodcastQueueItem *item = [[PodcastQueueItem alloc] init];
                [item setEpisode:e];
                [item setFeedURL:[feed isKindOfClass:[NSString class]] ? feed : nil];
                [item setShowName:[show isKindOfClass:[NSString class]] ? show : nil];
                [_items addObject:item];
                [item release];
            }
        }
    }
}

- (BOOL)reloadIfChanged
{
    [_lastLook release];
    _lastLook = [[NSDate alloc] init];
    if (_file == nil || ![_file changedOnDisk]) {
        return NO;
    }
    [self takePropertyList:[_file read]];
    return YES;
}

- (void)dealloc
{
    [_path release];
    [_file release];
    [_lastLook release];
    [_items release];
    [super dealloc];
}

- (NSArray *)items
{
    // What the other program queued shows here within a second
    if (_lastLook == nil || -[_lastLook timeIntervalSinceNow] >= 1.0) {
        [self reloadIfChanged];
    }
    return [[_items copy] autorelease];
}

- (NSUInteger)count
{
    return [_items count];
}

- (NSUInteger)indexOfEpisode:(PodcastEpisode *)episode
{
    NSString *identifier = [episode identifier];
    if (identifier == nil) {
        return NSNotFound;
    }
    NSUInteger i = 0;
    for (PodcastQueueItem *item in _items) {
        if ([[[item episode] identifier] isEqualToString:identifier]) {
            return i;
        }
        i++;
    }
    return NSNotFound;
}

- (BOOL)containsEpisode:(PodcastEpisode *)episode
{
    return [self indexOfEpisode:episode] != NSNotFound;
}

- (void)addEpisode:(PodcastEpisode *)episode feedURL:(NSString *)feedURL showName:(NSString *)showName
              next:(BOOL)next
{
    if ([episode feedURL] == nil && feedURL) {
        [episode setFeedURL:feedURL];
    }
    if ([episode identifier] == nil) {
        return;
    }
    [self removeEpisode:episode];
    PodcastQueueItem *item = [[PodcastQueueItem alloc] init];
    [item setEpisode:episode];
    [item setFeedURL:feedURL];
    [item setShowName:showName];
    if (next) {
        [_items insertObject:item atIndex:0];
    } else {
        [_items addObject:item];
    }
    [item release];
}

- (void)removeEpisode:(PodcastEpisode *)episode
{
    NSUInteger i = [self indexOfEpisode:episode];
    if (i != NSNotFound) {
        [_items removeObjectAtIndex:i];
    }
}

- (PodcastQueueItem *)popNext
{
    if ([_items count] == 0) {
        return nil;
    }
    PodcastQueueItem *item = [[[_items objectAtIndex:0] retain] autorelease];
    [_items removeObjectAtIndex:0];
    return item;
}

- (void)moveItemAtIndex:(NSUInteger)from toIndex:(NSUInteger)to
{
    if (from >= [_items count] || from == to) {
        return;
    }
    PodcastQueueItem *item = [[_items objectAtIndex:from] retain];
    [_items removeObjectAtIndex:from];
    [_items insertObject:item atIndex:MIN(to, [_items count])];
    [item release];
}

- (void)moveItemsAtIndexes:(NSIndexSet *)rows toRow:(NSUInteger)row
{
    NSMutableArray *moved = [NSMutableArray array];
    NSUInteger above = 0;
    for (NSUInteger i = [rows firstIndex]; i != NSNotFound; i = [rows indexGreaterThanIndex:i]) {
        if (i < [_items count]) {
            [moved addObject:[_items objectAtIndex:i]];
            if (i < row) {
                above++;
            }
        }
    }
    if ([moved count] == 0) {
        return;
    }
    [_items removeObjectsInArray:moved];
    NSUInteger at = MIN(row - MIN(row, above), [_items count]);
    [_items replaceObjectsInRange:NSMakeRange(at, 0) withObjectsFromArray:moved];
}

- (void)clear
{
    [_items removeAllObjects];
}

- (BOOL)save
{
    if (_path == nil) {
        return NO;
    }
    NSMutableDictionary *byEpisode = [NSMutableDictionary dictionary];
    NSUInteger order = 0;
    for (PodcastQueueItem *item in _items) {
        NSString *key = [[item episode] identifier] ?: [[item episode] streamURL];
        if (key == nil) {
            continue;
        }
        NSMutableDictionary *entry = [NSMutableDictionary dictionary];
        [entry setObject:[[item episode] propertyList] forKey:@"Episode"];
        [entry setValue:[item feedURL] forKey:@"Feed"];
        [entry setValue:[item showName] forKey:@"Show"];
        [entry setObject:[NSNumber numberWithUnsignedInteger:order++] forKey:@"Order"];
        [byEpisode setObject:entry forKey:key];
    }
    id written = [_file save:[NSDictionary dictionaryWithObject:byEpisode forKey:@"Up Next"]];
    if (written == nil) {
        return NO;
    }
    [self takePropertyList:written];
    return YES;
}

@end
