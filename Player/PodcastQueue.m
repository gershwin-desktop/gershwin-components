/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PodcastQueue.h"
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
        NSData *data = path ? [NSData dataWithContentsOfFile:path] : nil;
        id plist = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL] : nil;
        if ([plist isKindOfClass:[NSArray class]]) {
            for (NSDictionary *entry in plist) {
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
    return self;
}

- (void)dealloc
{
    [_path release];
    [_items release];
    [super dealloc];
}

- (NSArray *)items
{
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
    NSMutableArray *plist = [NSMutableArray array];
    for (PodcastQueueItem *item in _items) {
        NSMutableDictionary *entry = [NSMutableDictionary dictionary];
        [entry setObject:[[item episode] propertyList] forKey:@"Episode"];
        [entry setValue:[item feedURL] forKey:@"Feed"];
        [entry setValue:[item showName] forKey:@"Show"];
        [plist addObject:entry];
    }
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:plist
                                                              format:NSPropertyListBinaryFormat_v1_0
                                                             options:0 error:NULL];
    [[NSFileManager defaultManager] createDirectoryAtPath:[_path stringByDeletingLastPathComponent]
                              withIntermediateDirectories:YES attributes:nil error:NULL];
    return data != nil && [data writeToFile:_path atomically:YES];
}

@end
