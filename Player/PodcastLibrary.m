/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PodcastLibrary.h"
#import "PodcastSharedFile.h"
#import "PodcastEpisode.h"
#import "PodcastFeedParser.h"
#import "PodcastShowSettings.h"

const NSTimeInterval PodcastNewEpisodeAge = 7 * 86400.0;

/// More than any show needs, so that a feed of thousands of episodes
/// does not make the list slow to save
static const NSUInteger kEpisodeLimit = 1000;

@implementation PodcastLibrary

- (instancetype)initWithFile:(NSString *)path
{
    if ((self = [super init])) {
        _path = [path copy];
        _shows = [[NSMutableDictionary alloc] init];
        _episodeCache = [[NSMutableDictionary alloc] init];
        _playedDates = [[NSMutableDictionary alloc] init];
        if (path) {
            _file = [[PodcastSharedFile alloc] initWithPath:path];
            [_file setFormat:NSPropertyListBinaryFormat_v1_0];
            [self takePropertyList:[_file read]];
        }
    }
    return self;
}

- (void)takePropertyList:(id)plist
{
    [_shows removeAllObjects];
    [_playedDates removeAllObjects];
    [_episodeCache removeAllObjects];
    {
        if ([plist isKindOfClass:[NSDictionary class]]) {
            NSDictionary *shows = [plist objectForKey:@"Shows"];
            if ([shows isKindOfClass:[NSDictionary class]]) {
                for (NSString *feed in shows) {
                    id show = [shows objectForKey:feed];
                    if ([show isKindOfClass:[NSDictionary class]]) {
                        [_shows setObject:[[show mutableCopy] autorelease] forKey:feed];
                    }
                }
            }
            NSDictionary *played = [plist objectForKey:@"Played"];
            if ([played isKindOfClass:[NSDictionary class]]) {
                [_playedDates addEntriesFromDictionary:played];
            }
            [self moveLegacyKeys];
        }
    }
}

- (BOOL)reloadIfChanged
{
    [_lastLook release];
    _lastLook = [[NSDate alloc] init];
    if (_file == nil || _dirty || ![_file changedOnDisk]) {
        return NO;
    }
    [self takePropertyList:[_file read]];
    return YES;
}

/// What the other program wrote shows here within a second
- (void)lookAtFile
{
    if (_lastLook == nil || -[_lastLook timeIntervalSinceNow] >= 1.0) {
        [self reloadIfChanged];
    }
}

- (void)dealloc
{
    [_path release];
    [_file release];
    [_lastLook release];
    [_shows release];
    [_episodeCache release];
    [_playedDates release];
    [super dealloc];
}

/// Episodes were once known by their guid alone, so that two shows'
/// episodes "1" were one: what was kept under such keys moves to the
/// keys of each show's episode. A played mark two shows shared stays
/// with both, since which it was cannot be known.
- (void)moveLegacyKeys
{
    NSMutableDictionary *byLegacy = [NSMutableDictionary dictionary];
    for (NSString *feed in [_shows allKeys]) {
        NSMutableDictionary *show = [_shows objectForKey:feed];
        NSString *prefix = [feed stringByAppendingString:@" "];
        NSDictionary *firstSeen = [show objectForKey:@"FirstSeen"];
        if ([firstSeen isKindOfClass:[NSDictionary class]]) {
            NSMutableDictionary *moved = [NSMutableDictionary dictionary];
            for (NSString *key in firstSeen) {
                NSString *newKey = [key hasPrefix:prefix] ? key : [prefix stringByAppendingString:key];
                [moved setObject:[firstSeen objectForKey:key] forKey:newKey];
            }
            [show setObject:moved forKey:@"FirstSeen"];
        }
        for (PodcastEpisode *e in [self episodesOfFeed:feed]) {
            NSString *legacy = [e legacyIdentifier];
            if (legacy && [e identifier]) {
                NSMutableArray *ids = [byLegacy objectForKey:legacy];
                if (ids == nil) {
                    ids = [NSMutableArray array];
                    [byLegacy setObject:ids forKey:legacy];
                }
                [ids addObject:[e identifier]];
            }
        }
    }
    for (NSString *legacy in byLegacy) {
        id date = [_playedDates objectForKey:legacy];
        if (date == nil) {
            continue;
        }
        for (NSString *identifier in [byLegacy objectForKey:legacy]) {
            if ([_playedDates objectForKey:identifier] == nil) {
                [_playedDates setObject:date forKey:identifier];
            }
        }
        [_playedDates removeObjectForKey:legacy];
        _dirty = YES;
    }
}

/// Episodes read or kept learn which show they belong to
static void setFeedOfEpisodes(NSArray *episodes, NSString *feedURL)
{
    for (PodcastEpisode *e in episodes) {
        if (![[e feedURL] isEqualToString:feedURL]) {
            [e setFeedURL:feedURL];
        }
    }
}

- (NSMutableDictionary *)showOfFeed:(NSString *)feedURL create:(BOOL)create
{
    [self lookAtFile];
    if (feedURL == nil) {
        return nil;
    }
    NSMutableDictionary *show = [_shows objectForKey:feedURL];
    if (show == nil && create) {
        show = [NSMutableDictionary dictionary];
        [_shows setObject:show forKey:feedURL];
    }
    return show;
}

#pragma mark - Episodes

- (NSArray *)episodesOfFeed:(NSString *)feedURL
{
    [self lookAtFile];
    if (feedURL == nil) {
        return nil;
    }
    NSArray *cached = [_episodeCache objectForKey:feedURL];
    if (cached) {
        return cached;
    }
    NSArray *plists = [[self showOfFeed:feedURL create:NO] objectForKey:@"Episodes"];
    if (![plists isKindOfClass:[NSArray class]]) {
        return nil;
    }
    NSMutableArray *episodes = [NSMutableArray arrayWithCapacity:[plists count]];
    for (NSDictionary *plist in plists) {
        PodcastEpisode *e = [PodcastEpisode episodeWithPropertyList:plist];
        if (e) {
            [episodes addObject:e];
        }
    }
    setFeedOfEpisodes(episodes, feedURL);
    [_episodeCache setObject:episodes forKey:feedURL];
    return episodes;
}

- (NSArray *)noteEpisodes:(NSArray *)episodes ofFeed:(NSString *)feedURL atDate:(NSDate *)date
{
    if (feedURL == nil) {
        return [NSArray array];
    }
    NSMutableDictionary *show = [self showOfFeed:feedURL create:YES];
    setFeedOfEpisodes(episodes, feedURL);
    NSArray *before = [self episodesOfFeed:feedURL] ?: [NSArray array];
    NSMutableArray *merged = [NSMutableArray array];
    NSMutableSet *ids = [NSMutableSet set];
    // This reading's copy of an episode wins: a feed corrects titles and notes
    for (PodcastEpisode *e in episodes) {
        NSString *identifier = [e identifier];
        if (identifier && ![ids containsObject:identifier]) {
            [ids addObject:identifier];
            [merged addObject:e];
        }
    }
    NSArray *reading = PodcastEpisodesNewestFirst(merged);
    for (PodcastEpisode *e in before) {
        NSString *identifier = [e identifier];
        if (identifier && ![ids containsObject:identifier]) {
            [ids addObject:identifier];
            [merged addObject:e];
        }
    }
    NSArray *sorted = PodcastEpisodesNewestFirst(merged);
    if ([sorted count] > kEpisodeLimit) {
        sorted = [sorted subarrayWithRange:NSMakeRange(0, kEpisodeLimit)];
    }

    NSMutableDictionary *firstSeen = [show objectForKey:@"FirstSeen"];
    BOOL firstReading = ![firstSeen isKindOfClass:[NSDictionary class]] || [firstSeen count] == 0;
    if (![firstSeen isKindOfClass:[NSMutableDictionary class]]) {
        firstSeen = [firstSeen isKindOfClass:[NSDictionary class]]
            ? [[firstSeen mutableCopy] autorelease] : [NSMutableDictionary dictionary];
        [show setObject:firstSeen forKey:@"FirstSeen"];
    }
    NSMutableArray *fresh = [NSMutableArray array];
    for (PodcastEpisode *e in reading) {
        NSString *identifier = [e identifier];
        if ([firstSeen objectForKey:identifier] != nil) {
            continue;
        }
        // A show just subscribed to: its latest episode is new, its archive is not
        BOOL isNew = !firstReading || [fresh count] == 0;
        [firstSeen setObject:isNew ? date : [NSDate dateWithTimeIntervalSince1970:0] forKey:identifier];
        if (isNew) {
            [fresh addObject:e];
        }
    }

    NSMutableArray *plists = [NSMutableArray arrayWithCapacity:[sorted count]];
    for (PodcastEpisode *e in sorted) {
        [plists addObject:[e propertyList]];
    }
    [show setObject:plists forKey:@"Episodes"];
    [_episodeCache setObject:sorted forKey:feedURL];
    _dirty = YES;
    return fresh;
}

- (NSArray *)noteFetch:(PodcastFeedFetch *)fetch ofFeed:(NSString *)feedURL atDate:(NSDate *)date
{
    NSMutableDictionary *show = [self showOfFeed:feedURL create:YES];
    if (show == nil) {
        return [NSArray array];
    }
    [show setObject:date forKey:@"LastCheck"];
    _dirty = YES;
    if ([fetch outcome] == PodcastFetchFailed) {
        [show setObject:[fetch errorText] ?: @"" forKey:@"Error"];
        return [NSArray array];
    }
    [show removeObjectForKey:@"Error"];
    // An unchanged answer may leave out the validators; the old ones hold
    if ([fetch etag] || [fetch lastModified]) {
        [show setValue:[fetch etag] forKey:@"ETag"];
        [show setValue:[fetch lastModified] forKey:@"LastModified"];
    }
    if ([fetch outcome] != PodcastFetchRead) {
        return [NSArray array];
    }
    return [self noteEpisodes:[[fetch feed] episodes] ofFeed:feedURL atDate:date];
}

- (NSDate *)firstSeenDateOfEpisode:(PodcastEpisode *)episode ofFeed:(NSString *)feedURL
{
    if (feedURL && ![[episode feedURL] isEqualToString:feedURL]) {
        [episode setFeedURL:feedURL];
    }
    NSDictionary *firstSeen = [[self showOfFeed:feedURL create:NO] objectForKey:@"FirstSeen"];
    NSString *identifier = [episode identifier];
    id date = identifier && [firstSeen isKindOfClass:[NSDictionary class]] ? [firstSeen objectForKey:identifier] : nil;
    return [date isKindOfClass:[NSDate class]] ? date : nil;
}

- (BOOL)isEpisodeNew:(PodcastEpisode *)episode ofFeed:(NSString *)feedURL atDate:(NSDate *)now
{
    NSDate *seen = [self firstSeenDateOfEpisode:episode ofFeed:feedURL];
    return seen != nil && [now timeIntervalSinceDate:seen] < PodcastNewEpisodeAge;
}

#pragma mark - Checks

- (NSString *)stringForKey:(NSString *)key ofFeed:(NSString *)feedURL
{
    id value = [[self showOfFeed:feedURL create:NO] objectForKey:key];
    return [value isKindOfClass:[NSString class]] && [value length] > 0 ? value : nil;
}

- (NSString *)etagOfFeed:(NSString *)feedURL
{
    return [self stringForKey:@"ETag" ofFeed:feedURL];
}

- (NSString *)lastModifiedOfFeed:(NSString *)feedURL
{
    return [self stringForKey:@"LastModified" ofFeed:feedURL];
}

- (NSDate *)lastCheckOfFeed:(NSString *)feedURL
{
    id date = [[self showOfFeed:feedURL create:NO] objectForKey:@"LastCheck"];
    return [date isKindOfClass:[NSDate class]] ? date : nil;
}

- (NSString *)errorOfFeed:(NSString *)feedURL
{
    id error = [[self showOfFeed:feedURL create:NO] objectForKey:@"Error"];
    if (![error isKindOfClass:[NSString class]]) {
        return nil;
    }
    // Kept by an earlier version as the connection wrote it
    if ([error length] == 0 || [error rangeOfString:@"Error Domain="].location != NSNotFound) {
        return NSLocalizedString(@"The feed could not be read.", @"");
    }
    return error;
}

#pragma mark - Settings

- (PodcastShowSettings *)settingsOfFeed:(NSString *)feedURL
{
    return [PodcastShowSettings settingsWithPropertyList:[[self showOfFeed:feedURL create:NO] objectForKey:@"Settings"]];
}

- (void)setSettings:(PodcastShowSettings *)settings ofFeed:(NSString *)feedURL
{
    NSMutableDictionary *show = [self showOfFeed:feedURL create:YES];
    if (settings == nil || [settings isDefault]) {
        [show removeObjectForKey:@"Settings"];
    } else {
        [show setObject:[settings propertyList] forKey:@"Settings"];
    }
    _dirty = YES;
}

#pragma mark - Played

- (NSDate *)playedDateOfEpisode:(PodcastEpisode *)episode
{
    [self lookAtFile];
    NSString *identifier = [episode identifier];
    id date = identifier ? [_playedDates objectForKey:identifier] : nil;
    return [date isKindOfClass:[NSDate class]] ? date : nil;
}

- (void)setPlayedDate:(NSDate *)date ofEpisode:(PodcastEpisode *)episode
{
    NSString *identifier = [episode identifier];
    if (identifier == nil) {
        return;
    }
    if (date) {
        [_playedDates setObject:date forKey:identifier];
    } else {
        [_playedDates removeObjectForKey:identifier];
    }
    _dirty = YES;
}

#pragma mark - Keeping

- (void)forgetFeed:(NSString *)feedURL
{
    if (feedURL == nil) {
        return;
    }
    for (PodcastEpisode *e in [self episodesOfFeed:feedURL]) {
        if ([e identifier]) {
            [_playedDates removeObjectForKey:[e identifier]];
        }
    }
    [_shows removeObjectForKey:feedURL];
    [_episodeCache removeObjectForKey:feedURL];
    _dirty = YES;
}

- (NSArray *)feeds
{
    [self lookAtFile];
    return [_shows allKeys];
}

- (BOOL)isDirty
{
    return _dirty;
}

- (BOOL)save
{
    if (_path == nil) {
        return NO;
    }
    NSDictionary *plist = [NSDictionary dictionaryWithObjectsAndKeys:
        _shows, @"Shows", _playedDates, @"Played", nil];
    // With what the other program wrote since, taken in here too
    id written = [_file save:plist];
    if (written == nil) {
        return NO;
    }
    [self takePropertyList:written];
    _dirty = NO;
    return YES;
}

@end

NSArray *PodcastEpisodesNewestFirst(NSArray *episodes)
{
    return [episodes sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(id a, id b) {
        NSDate *da = [(PodcastEpisode *)a pubDate];
        NSDate *db = [(PodcastEpisode *)b pubDate];
        if (da == nil || db == nil) {
            return da ? NSOrderedAscending : (db ? NSOrderedDescending : NSOrderedSame);
        }
        return [db compare:da];
    }];
}

NSArray *PodcastFilterEpisodes(NSArray *episodes, PodcastEpisodeFilter filter,
                               BOOL (^played)(PodcastEpisode *episode),
                               BOOL (^downloaded)(PodcastEpisode *episode))
{
    if (filter == PodcastEpisodesAll) {
        return episodes;
    }
    NSMutableArray *shown = [NSMutableArray array];
    for (PodcastEpisode *e in episodes) {
        BOOL keep = filter == PodcastEpisodesUnplayed ? !played(e) : downloaded(e);
        if (keep) {
            [shown addObject:e];
        }
    }
    return shown;
}

NSUInteger PodcastUnplayedCount(NSArray *episodes, BOOL (^played)(PodcastEpisode *episode))
{
    NSUInteger count = 0;
    for (PodcastEpisode *e in episodes) {
        if (!played(e)) {
            count++;
        }
    }
    return count;
}
