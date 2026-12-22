/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PodcastShowSettings.h"
#import "PodcastEpisode.h"

static const NSUInteger kDefaultKeepCount = 5;

@implementation PodcastShowSettings

@synthesize check = _check;
@synthesize download = _download;
@synthesize keep = _keep;
@synthesize keepCount = _keepCount;
@synthesize deletePlayedAfterDays = _deletePlayedAfterDays;

+ (instancetype)defaultSettings
{
    return [[[self alloc] init] autorelease];
}

- (instancetype)init
{
    if ((self = [super init])) {
        _keepCount = kDefaultKeepCount;
    }
    return self;
}

- (id)copyWithZone:(NSZone *)zone
{
    PodcastShowSettings *copy = [[[self class] allocWithZone:zone] init];
    copy->_check = _check;
    copy->_download = _download;
    copy->_keep = _keep;
    copy->_keepCount = _keepCount;
    copy->_deletePlayedAfterDays = _deletePlayedAfterDays;
    return copy;
}

- (void)setKeepCount:(NSUInteger)count
{
    _keepCount = MAX((NSUInteger)1, count);
}

- (BOOL)isDefault
{
    return _check == PodcastCheckDefault && _download == PodcastDownloadDefault && _keep == PodcastKeepAll
        && _keepCount == kDefaultKeepCount && _deletePlayedAfterDays == 0;
}

- (BOOL)isEqual:(id)other
{
    if (![other isKindOfClass:[PodcastShowSettings class]]) {
        return NO;
    }
    return [[self propertyList] isEqual:[other propertyList]];
}

- (NSUInteger)hash
{
    return (NSUInteger)_check ^ ((NSUInteger)_download << 2) ^ ((NSUInteger)_keep << 4) ^ (_keepCount << 6);
}

- (NSDictionary *)propertyList
{
    // Words rather than numbers, so a kept file reads as what was chosen
    static NSString *checks[] = {@"Default", @"Never"};
    static NSString *downloads[] = {@"Default", @"None", @"Latest", @"AllNew"};
    static NSString *keeps[] = {@"All", @"Last", @"Unplayed"};
    return [NSDictionary dictionaryWithObjectsAndKeys:
        checks[_check], @"Check",
        downloads[_download], @"Download",
        keeps[_keep], @"Keep",
        [NSNumber numberWithUnsignedInteger:_keepCount], @"KeepCount",
        [NSNumber numberWithUnsignedInteger:_deletePlayedAfterDays], @"DeletePlayedAfterDays",
        nil];
}

static NSInteger indexOfWord(id word, NSArray *words)
{
    NSUInteger i = [word isKindOfClass:[NSString class]] ? [words indexOfObject:word] : NSNotFound;
    return i == NSNotFound ? 0 : (NSInteger)i;
}

+ (instancetype)settingsWithPropertyList:(NSDictionary *)plist
{
    PodcastShowSettings *s = [self defaultSettings];
    if (![plist isKindOfClass:[NSDictionary class]]) {
        return s;
    }
    s->_check = (PodcastCheckMode)indexOfWord([plist objectForKey:@"Check"],
                                              [NSArray arrayWithObjects:@"Default", @"Never", nil]);
    s->_download = (PodcastDownloadMode)indexOfWord([plist objectForKey:@"Download"],
        [NSArray arrayWithObjects:@"Default", @"None", @"Latest", @"AllNew", nil]);
    s->_keep = (PodcastKeepMode)indexOfWord([plist objectForKey:@"Keep"],
                                            [NSArray arrayWithObjects:@"All", @"Last", @"Unplayed", nil]);
    id count = [plist objectForKey:@"KeepCount"];
    if ([count respondsToSelector:@selector(integerValue)] && [count integerValue] > 0) {
        [s setKeepCount:(NSUInteger)[count integerValue]];
    }
    id days = [plist objectForKey:@"DeletePlayedAfterDays"];
    if ([days respondsToSelector:@selector(integerValue)] && [days integerValue] > 0) {
        s->_deletePlayedAfterDays = (NSUInteger)[days integerValue];
    }
    return s;
}

- (NSArray *)episodesToDownloadAmong:(NSArray *)newEpisodes fallback:(PodcastDownloadMode)fallback
{
    PodcastDownloadMode mode = _download == PodcastDownloadDefault ? fallback : _download;
    if ([newEpisodes count] == 0) {
        return [NSArray array];
    }
    switch (mode) {
    case PodcastDownloadLatest:
        return [NSArray arrayWithObject:[newEpisodes objectAtIndex:0]];
    case PodcastDownloadAllNew:
        return [[newEpisodes copy] autorelease];
    default:
        return [NSArray array];
    }
}

- (NSArray *)downloadsToRemoveAmong:(NSArray *)episodes
                         downloaded:(BOOL (^)(PodcastEpisode *episode))downloaded
                             played:(BOOL (^)(PodcastEpisode *episode))played
                         playedDate:(NSDate *(^)(PodcastEpisode *episode))playedDate
                             atDate:(NSDate *)now
{
    NSMutableArray *remove = [NSMutableArray array];
    NSTimeInterval keepPlayed = (NSTimeInterval)_deletePlayedAfterDays * 86400.0;
    NSUInteger index = 0;
    for (PodcastEpisode *e in episodes) {
        BOOL beyond = _keep == PodcastKeepLast && index >= _keepCount;
        index++;
        if (!downloaded(e)) {
            continue;
        }
        BOOL heard = played(e);
        BOOL go = beyond || (_keep == PodcastKeepUnplayed && heard);
        if (!go && heard && keepPlayed > 0) {
            NSDate *when = playedDate(e);
            go = when != nil && [now timeIntervalSinceDate:when] >= keepPlayed;
        }
        if (go) {
            [remove addObject:e];
        }
    }
    return remove;
}

@end

NSTimeInterval PodcastRefreshSeconds(PodcastRefreshInterval interval)
{
    switch (interval) {
    case PodcastRefreshHourly:
        return 3600.0;
    case PodcastRefreshDaily:
        return 86400.0;
    case PodcastRefreshWeekly:
        return 7 * 86400.0;
    default:
        return 0;
    }
}

BOOL PodcastRefreshIsDue(PodcastRefreshInterval interval, PodcastShowSettings *settings,
                         NSDate *lastCheck, NSDate *now)
{
    NSTimeInterval every = PodcastRefreshSeconds(interval);
    if (every <= 0 || [settings check] == PodcastCheckNever) {
        return NO;
    }
    if (lastCheck == nil) {
        return YES;
    }
    // A minute's slack, so a timer that fires on the hour finds the show due
    return [now timeIntervalSinceDate:lastCheck] >= every - 60.0;
}
