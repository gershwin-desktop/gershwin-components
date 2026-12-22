/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PodcastEpisode.h"
#import "PodcastChapter.h"

@implementation PodcastEpisode

@synthesize title = _title;
@synthesize feedURL = _feedURL;
@synthesize localID = _localID;
@synthesize pubDateString = _pubDateString;
@synthesize pubDate = _pubDate;
@synthesize durationString = _durationString;
@synthesize summary = _summary;
@synthesize streamURL = _streamURL;
@synthesize mimeType = _mimeType;
@synthesize guid = _guid;
@synthesize chapters = _chapters;
@synthesize chaptersURL = _chaptersURL;
@synthesize enclosureLength = _enclosureLength;
@synthesize link = _link;
@synthesize notesHTML = _notesHTML;

- (void)dealloc
{
    [_title release];
    [_pubDateString release];
    [_pubDate release];
    [_durationString release];
    [_summary release];
    [_streamURL release];
    [_mimeType release];
    [_guid release];
    [_chapters release];
    [_chaptersURL release];
    [_link release];
    [_notesHTML release];
    [_feedURL release];
    [_localID release];
    [super dealloc];
}

// <itunes:duration> is written as plain seconds by some feeds and as
// H:MM:SS / MM:SS by others; only the plain-seconds form needs converting.
- (NSString *)formattedDuration
{
    if ([_durationString length] == 0) {
        return @"";
    }
    if ([_durationString rangeOfString:@":"].location != NSNotFound) {
        return _durationString;
    }

    NSCharacterSet *nonDigits = [[NSCharacterSet decimalDigitCharacterSet] invertedSet];
    if ([_durationString rangeOfCharacterFromSet:nonDigits].location != NSNotFound) {
        return _durationString;
    }

    long long totalSeconds = [_durationString longLongValue];
    long long hours = totalSeconds / 3600;
    long long minutes = (totalSeconds % 3600) / 60;
    long long seconds = totalSeconds % 60;
    if (hours > 0) {
        return [NSString stringWithFormat:@"%lld:%02lld:%02lld", hours, minutes, seconds];
    }
    return [NSString stringWithFormat:@"%lld:%02lld", minutes, seconds];
}

- (NSString *)legacyIdentifier
{
    return [_guid length] > 0 ? _guid : _streamURL;
}

- (NSString *)identifier
{
    NSString *local = [_localID length] > 0 ? _localID : [self legacyIdentifier];
    if ([local length] == 0) {
        return nil;
    }
    // A space cannot be part of a feed's address
    return [_feedURL length] > 0 ? [NSString stringWithFormat:@"%@ %@", _feedURL, local] : local;
}

- (NSTimeInterval)durationSeconds
{
    if ([_durationString length] == 0) {
        return 0;
    }
    // Plain seconds, M:SS and H:MM:SS alike: base 60, part by part
    double seconds = 0;
    for (NSString *part in [_durationString componentsSeparatedByString:@":"]) {
        seconds = seconds * 60.0 + [part doubleValue];
    }
    return seconds > 0 ? seconds : 0;
}

- (NSDictionary *)propertyList
{
    NSMutableDictionary *plist = [NSMutableDictionary dictionary];
    [plist setValue:_title forKey:@"title"];
    [plist setValue:_pubDateString forKey:@"pubDateString"];
    [plist setValue:_pubDate forKey:@"pubDate"];
    [plist setValue:_durationString forKey:@"duration"];
    [plist setValue:_summary forKey:@"summary"];
    [plist setValue:_streamURL forKey:@"streamURL"];
    [plist setValue:_mimeType forKey:@"mimeType"];
    [plist setValue:_guid forKey:@"guid"];
    [plist setValue:_chaptersURL forKey:@"chaptersURL"];
    [plist setValue:_link forKey:@"link"];
    [plist setValue:_feedURL forKey:@"feed"];
    [plist setValue:_localID forKey:@"localID"];
    // The summary often says the same; kept once
    if (_notesHTML && ![_notesHTML isEqualToString:_summary]) {
        [plist setObject:_notesHTML forKey:@"notes"];
    }
    if (_enclosureLength > 0) {
        [plist setObject:[NSNumber numberWithLongLong:_enclosureLength] forKey:@"length"];
    }
    if ([_chapters count] > 0) {
        NSMutableArray *chapters = [NSMutableArray array];
        for (PodcastChapter *c in _chapters) {
            [chapters addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                [c title] ?: @"", @"title", [NSNumber numberWithDouble:[c startTime]], @"start", nil]];
        }
        [plist setObject:chapters forKey:@"chapters"];
    }
    return plist;
}

static id episodePlistString(NSDictionary *plist, NSString *key)
{
    id value = [plist objectForKey:key];
    return [value isKindOfClass:[NSString class]] ? value : nil;
}

+ (instancetype)episodeWithPropertyList:(NSDictionary *)plist
{
    if (![plist isKindOfClass:[NSDictionary class]] || episodePlistString(plist, @"streamURL") == nil) {
        return nil;
    }
    PodcastEpisode *e = [[[self alloc] init] autorelease];
    [e setTitle:episodePlistString(plist, @"title")];
    [e setPubDateString:episodePlistString(plist, @"pubDateString")];
    id date = [plist objectForKey:@"pubDate"];
    [e setPubDate:[date isKindOfClass:[NSDate class]] ? date : nil];
    [e setDurationString:episodePlistString(plist, @"duration")];
    [e setSummary:episodePlistString(plist, @"summary")];
    [e setStreamURL:episodePlistString(plist, @"streamURL")];
    [e setMimeType:episodePlistString(plist, @"mimeType")];
    [e setGuid:episodePlistString(plist, @"guid")];
    [e setChaptersURL:episodePlistString(plist, @"chaptersURL")];
    [e setLink:episodePlistString(plist, @"link")];
    [e setFeedURL:episodePlistString(plist, @"feed")];
    [e setLocalID:episodePlistString(plist, @"localID")];
    [e setNotesHTML:episodePlistString(plist, @"notes") ?: [e summary]];
    id length = [plist objectForKey:@"length"];
    [e setEnclosureLength:[length respondsToSelector:@selector(longLongValue)] ? [length longLongValue] : 0];
    NSArray *chapters = [plist objectForKey:@"chapters"];
    if ([chapters isKindOfClass:[NSArray class]] && [chapters count] > 0) {
        NSMutableArray *list = [NSMutableArray array];
        for (NSDictionary *c in chapters) {
            if ([c isKindOfClass:[NSDictionary class]]) {
                PodcastChapter *chapter = [[PodcastChapter alloc] initWithTitle:episodePlistString(c, @"title") ?: @""
                                                                      startTime:[[c objectForKey:@"start"] doubleValue]];
                [list addObject:chapter];
                [chapter release];
            }
        }
        [e setChapters:list];
    }
    return e;
}

- (NSString *)description
{
    return [NSString stringWithFormat:@"<PodcastEpisode: %@>", _title];
}

@end
