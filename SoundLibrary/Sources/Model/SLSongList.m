/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLSongList.h"
#include <stdlib.h>
// Messages only: the model links no part of the player
#import "PlayerPlaylist.h"
#import "SLTrack.h"

NSString *const SLColumnName = @"name";
NSString *const SLColumnArtist = @"artist";
NSString *const SLColumnAlbumArtist = @"albumArtist";
NSString *const SLColumnAlbum = @"album";
NSString *const SLColumnGenre = @"genre";
NSString *const SLColumnComposer = @"composer";
NSString *const SLColumnYear = @"year";
NSString *const SLColumnTime = @"totalTime";
NSString *const SLColumnTrackNumber = @"trackNumber";
NSString *const SLColumnDiscNumber = @"discNumber";
NSString *const SLColumnRating = @"rating";
NSString *const SLColumnPlayCount = @"playCount";
NSString *const SLColumnLastPlayed = @"playDate";
NSString *const SLColumnDateAdded = @"dateAdded";
NSString *const SLColumnBitRate = @"bitRate";
NSString *const SLColumnSampleRate = @"sampleRate";
NSString *const SLColumnSize = @"size";
NSString *const SLColumnKind = @"kind";
NSString *const SLColumnComments = @"comments";
NSString *const SLColumnPlaylistOrder = @"playlistOrder";
NSString *const SLColumnGrouping = @"grouping";
NSString *const SLColumnBPM = @"bpm";
NSString *const SLColumnSkipCount = @"skipCount";
NSString *const SLColumnLastSkipped = @"skipDate";
NSString *const SLCompilationsArtist = @"Compilations";

// Lowercase without accents, so "cafe" finds "Caf\u00e9".  Done by hand:
// the diacritic-insensitive search option is not honored everywhere.
static NSString *folded(NSString *s)
{
    NSString *decomposed = [[s lowercaseString] decomposedStringWithCanonicalMapping];
    NSCharacterSet *marks = [NSCharacterSet nonBaseCharacterSet];
    if ([decomposed rangeOfCharacterFromSet:marks].location == NSNotFound) {
        return decomposed;
    }
    NSMutableString *out = [NSMutableString stringWithCapacity:[decomposed length]];
    NSUInteger i;
    for (i = 0; i < [decomposed length]; i++) {
        unichar c = [decomposed characterAtIndex:i];
        if (![marks characterIsMember:c]) {
            [out appendFormat:@"%C", c];
        }
    }
    return out;
}

NSArray *SLFilterTracks(NSArray *tracks, NSString *searchText)
{
    return SLFilterTracksInScope(tracks, searchText, SLSearchAll);
}

static NSString *searchedText(SLTrack *t, SLSearchScope scope)
{
    switch (scope) {
    case SLSearchArtists:
        return [NSString stringWithFormat:@"%@\n%@", t.artist ?: @"", t.albumArtist ?: @""];
    case SLSearchAlbums:
        return t.album ?: @"";
    case SLSearchComposers:
        return t.composer ?: @"";
    case SLSearchSongs:
        return [t displayName] ?: @"";
    case SLSearchAll:
        break;
    }
    return [NSString stringWithFormat:@"%@\n%@\n%@\n%@\n%@\n%@\n%@", [t displayName],
            t.artist ?: @"", t.albumArtist ?: @"", t.album ?: @"",
            t.genre ?: @"", t.composer ?: @"", t.grouping ?: @""];
}

NSArray *SLDuplicateTracks(NSArray *tracks)
{
    NSMutableDictionary *counts = [NSMutableDictionary dictionary];
    NSMutableArray *keys = [NSMutableArray arrayWithCapacity:[tracks count]];
    for (SLTrack *t in tracks) {
        NSString *key = folded([NSString stringWithFormat:@"%@\n%@", [t displayName], t.artist ?: @""]);
        [keys addObject:key];
        counts[key] = @([counts[key] integerValue] + 1);
    }
    NSMutableArray *dups = [NSMutableArray array];
    [tracks enumerateObjectsUsingBlock:^(SLTrack *t, NSUInteger i, BOOL *stop) {
        if ([counts[keys[i]] integerValue] > 1) {
            [dups addObject:t];
        }
    }];
    return dups;
}

NSArray *SLFilterTracksInScope(NSArray *tracks, NSString *searchText, SLSearchScope scope)
{
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *word in [searchText componentsSeparatedByCharactersInSet:
                            [NSCharacterSet whitespaceAndNewlineCharacterSet]]) {
        if ([word length] > 0) {
            [words addObject:folded(word)];
        }
    }
    if ([words count] == 0) {
        return tracks;
    }
    NSMutableArray *found = [NSMutableArray array];
    for (SLTrack *t in tracks) {
        NSString *text = folded(searchedText(t, scope));
        BOOL all = YES;
        for (NSString *word in words) {
            if ([text rangeOfString:word].location == NSNotFound) {
                all = NO;
                break;
            }
        }
        if (all) {
            [found addObject:t];
        }
    }
    return found;
}

// "The Band" is filed under B, as in a record shop
static NSString *sortable(NSString *s)
{
    if ([s length] == 0) {
        return @"";
    }
    for (NSString *article in @[@"the ", @"a ", @"an "]) {
        if ([s length] > [article length]
            && [s rangeOfString:article options:NSCaseInsensitiveSearch | NSAnchoredSearch].location == 0) {
            return [s substringFromIndex:[article length]];
        }
    }
    return s;
}

static NSComparisonResult compareText(NSString *a, NSString *b, BOOL articles)
{
    if (articles) {
        a = sortable(a);
        b = sortable(b);
    }
    a = a ?: @"";
    b = b ?: @"";
    // Songs without the value come after those with it
    if ([a length] == 0 || [b length] == 0) {
        if ([a length] == [b length]) {
            return NSOrderedSame;
        }
        return [a length] == 0 ? NSOrderedDescending : NSOrderedAscending;
    }
    return [a compare:b options:NSCaseInsensitiveSearch | NSNumericSearch];
}

/// Text to sort by, kept as UTF-16 so that comparing it (most of the
/// sorting time on a large library) needs no string machinery
@interface SLSortText : NSObject
{
@public
    unichar *chars;
    NSUInteger length;
}
- (instancetype)initWithString:(NSString *)s;
@end

@implementation SLSortText
- (instancetype)initWithString:(NSString *)s
{
    if ((self = [super init])) {
        length = [s length];
        chars = malloc(sizeof(unichar) * (length + 1));
        [s getCharacters:chars range:NSMakeRange(0, length)];
    }
    return self;
}

- (void)dealloc
{
    free(chars);
}
@end

static BOOL isDigit(unichar c)
{
    return c >= '0' && c <= '9';
}

// Like a numeric search: runs of digits compare by their value, so
// "Track 2" comes before "Track 10"
static NSComparisonResult compareSortTexts(SLSortText *x, SLSortText *y)
{
    const unichar *a = x->chars;
    const unichar *b = y->chars;
    NSUInteger la = x->length, lb = y->length, i = 0, j = 0;
    while (i < la && j < lb) {
        if (isDigit(a[i]) && isDigit(b[j])) {
            while (i < la && a[i] == '0') {
                i++;
            }
            while (j < lb && b[j] == '0') {
                j++;
            }
            NSUInteger si = i, sj = j;
            while (i < la && isDigit(a[i])) {
                i++;
            }
            while (j < lb && isDigit(b[j])) {
                j++;
            }
            if (i - si != j - sj) {
                return i - si < j - sj ? NSOrderedAscending : NSOrderedDescending;
            }
            for (NSUInteger k = 0; k < i - si; k++) {
                if (a[si + k] != b[sj + k]) {
                    return a[si + k] < b[sj + k] ? NSOrderedAscending : NSOrderedDescending;
                }
            }
            continue;
        }
        if (a[i] != b[j]) {
            return a[i] < b[j] ? NSOrderedAscending : NSOrderedDescending;
        }
        i++;
        j++;
    }
    if (i < la || j < lb) {
        return i < la ? NSOrderedDescending : NSOrderedAscending;
    }
    return NSOrderedSame;
}

// What a song is sorted by under a column: the text as it is compared
// (sort-as text, else without a leading article; lowercase), a number or
// a date.  Worked out once per song and sort rather than once per
// comparison, which on a large library is most of the sorting time.
static SLSortText *sortText(NSString *text)
{
    return [[SLSortText alloc] initWithString:[text length] > 0 ? [text lowercaseString] : @""];
}

// Sort-as text counts as it is; the shown text loses a leading article
static SLSortText *sortAsText(NSString *sortAs, NSString *shown)
{
    if ([sortAs length] > 0) {
        return sortText(sortAs);
    }
    NSString *lower = [shown lowercaseString] ?: @"";
    for (NSString *article in @[@"the ", @"a ", @"an "]) {
        if ([lower length] > [article length] && [lower hasPrefix:article]) {
            return [[SLSortText alloc] initWithString:[lower substringFromIndex:[article length]]];
        }
    }
    return [[SLSortText alloc] initWithString:lower];
}

static id sortValue(SLTrack *t, NSString *key)
{
    NSString *text = nil;
    if ([key isEqual:SLColumnName]) {
        return sortAsText(t.sortName, [t displayName]);
    } else if ([key isEqual:SLColumnArtist]) {
        return sortAsText(t.sortArtist, t.artist);
    } else if ([key isEqual:SLColumnAlbumArtist]) {
        return sortAsText([t.albumArtist length] ? t.sortAlbumArtist : t.sortArtist, [t displayAlbumArtist]);
    } else if ([key isEqual:SLColumnAlbum]) {
        return sortAsText(t.sortAlbum, t.album);
    } else if ([key isEqual:SLColumnGenre]) {
        text = t.genre;
    } else if ([key isEqual:SLColumnComposer]) {
        return sortAsText(t.sortComposer, t.composer);
    } else if ([key isEqual:SLColumnGrouping]) {
        text = t.grouping;
    } else if ([key isEqual:SLColumnKind]) {
        text = t.kind;
    } else if ([key isEqual:SLColumnComments]) {
        text = t.comments;
    } else if ([key isEqual:SLColumnBPM]) {
        return @(t.bpm);
    } else if ([key isEqual:SLColumnSkipCount]) {
        return @(t.skipCount);
    } else if ([key isEqual:SLColumnLastSkipped]) {
        return t.skipDate ?: [NSDate distantPast];
    } else if ([key isEqual:SLColumnLastPlayed]) {
        return t.playDate ?: [NSDate distantPast];
    } else if ([key isEqual:SLColumnDateAdded]) {
        return t.dateAdded ?: [NSDate distantPast];
    } else if ([key isEqual:SLColumnYear]) {
        return @(t.year);
    } else if ([key isEqual:SLColumnTime]) {
        return @(t.totalTime);
    } else if ([key isEqual:SLColumnTrackNumber]) {
        return @(t.trackNumber);
    } else if ([key isEqual:SLColumnDiscNumber]) {
        return @(t.discNumber);
    } else if ([key isEqual:SLColumnRating]) {
        return @(t.rating);
    } else if ([key isEqual:SLColumnPlayCount]) {
        return @(t.playCount);
    } else if ([key isEqual:SLColumnBitRate]) {
        return @(t.bitRate);
    } else if ([key isEqual:SLColumnSampleRate]) {
        return @(t.sampleRate);
    } else if ([key isEqual:SLColumnSize]) {
        return @(t.size);
    } else {
        return [NSNull null];
    }
    return sortText(text);
}

static NSComparisonResult compareSortValues(id a, id b)
{
    if ([a isKindOfClass:[SLSortText class]]) {
        SLSortText *x = a;
        SLSortText *y = b;
        // Songs without the value come after those with it
        if (x->length == 0 || y->length == 0) {
            if (x->length == y->length) {
                return NSOrderedSame;
            }
            return x->length == 0 ? NSOrderedDescending : NSOrderedAscending;
        }
        return compareSortTexts(x, y);
    }
    if (a == [NSNull null]) {
        return NSOrderedSame;
    }
    return [a compare:b];
}

NSArray *SLSortTracks(NSArray *tracks, NSString *key, BOOL ascending)
{
    if (key == nil || [key isEqual:SLColumnPlaylistOrder]) {
        return ascending ? tracks : [[tracks reverseObjectEnumerator] allObjects];
    }
    NSArray *tiebreak;
    if ([key isEqual:SLColumnAlbum]) {
        tiebreak = @[SLColumnDiscNumber, SLColumnTrackNumber, SLColumnName];
    } else if ([key isEqual:SLColumnName]) {
        tiebreak = @[SLColumnArtist, SLColumnAlbum];
    } else {
        tiebreak = @[SLColumnAlbumArtist, SLColumnAlbum, SLColumnDiscNumber, SLColumnTrackNumber,
                     SLColumnName];
    }
    // Stable: equal songs keep the order they came in.  Each entry holds
    // the song, its place, and its values for the column and tiebreaks
    NSArray *keys = [@[key] arrayByAddingObjectsFromArray:tiebreak];
    NSUInteger keyCount = [keys count];
    NSMutableArray *indexed = [NSMutableArray arrayWithCapacity:[tracks count]];
    NSUInteger i = 0;
    for (SLTrack *t in tracks) {
        NSMutableArray *entry = [NSMutableArray arrayWithCapacity:keyCount + 2];
        [entry addObject:t];
        [entry addObject:@(i++)];
        for (NSString *k in keys) {
            [entry addObject:sortValue(t, k)];
        }
        [indexed addObject:entry];
    }
    [indexed sortUsingComparator:^NSComparisonResult(NSArray *x, NSArray *y) {
        NSComparisonResult r = compareSortValues(x[2], y[2]);
        if (r != NSOrderedSame) {
            return ascending ? r : (NSComparisonResult)-r;
        }
        for (NSUInteger k = 1; k < keyCount; k++) {
            r = compareSortValues(x[k + 2], y[k + 2]);
            if (r != NSOrderedSame) {
                return r;
            }
        }
        return [x[1] compare:y[1]];
    }];
    NSMutableArray *sorted = [NSMutableArray arrayWithCapacity:[tracks count]];
    for (NSArray *pair in indexed) {
        [sorted addObject:pair[0]];
    }
    return sorted;
}

static NSString *browserValue(SLTrack *t, SLBrowserColumn column)
{
    switch (column) {
    case SLBrowserGenre:
        return t.genre;
    case SLBrowserArtist:
        return t.compilation ? SLCompilationsArtist : [t displayAlbumArtist];
    case SLBrowserAlbum:
        return t.album;
    case SLBrowserComposer:
        return t.composer;
    }
    return nil;
}

NSArray *SLBrowserValues(NSArray *tracks, SLBrowserColumn column)
{
    NSMutableSet *values = [NSMutableSet set];
    for (SLTrack *t in tracks) {
        NSString *v = browserValue(t, column);
        if ([v length] > 0) {
            [values addObject:v];
        }
    }
    BOOL articles = column != SLBrowserGenre;
    BOOL compilations = column == SLBrowserArtist && [values containsObject:SLCompilationsArtist];
    [values removeObject:SLCompilationsArtist];
    NSArray *sorted = [[values allObjects] sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
        return compareText(a, b, articles);
    }];
    return compilations ? [@[SLCompilationsArtist] arrayByAddingObjectsFromArray:sorted] : sorted;
}

NSArray *SLTracksInBrowserColumn(NSArray *tracks, SLBrowserColumn column, NSSet *chosen)
{
    if ([chosen count] == 0) {
        return tracks;
    }
    NSMutableArray *kept = [NSMutableArray array];
    for (SLTrack *t in tracks) {
        if ([chosen containsObject:browserValue(t, column) ?: @""]) {
            [kept addObject:t];
        }
    }
    return kept;
}

NSArray *SLTracksInBrowserSelection(NSArray *tracks, NSSet *genres, NSSet *artists, NSSet *albums)
{
    if ([genres count] == 0 && [artists count] == 0 && [albums count] == 0) {
        return tracks;
    }
    tracks = SLTracksInBrowserColumn(tracks, SLBrowserGenre, genres);
    tracks = SLTracksInBrowserColumn(tracks, SLBrowserArtist, artists);
    return SLTracksInBrowserColumn(tracks, SLBrowserAlbum, albums);
}

@implementation SLPlaybackItems

+ (instancetype)itemsForTracks:(NSArray *)tracks chosen:(SLTrack *)chosen
{
    NSMutableArray *playable = [NSMutableArray arrayWithCapacity:[tracks count]];
    for (SLTrack *t in tracks) {
        if (!t.disabled || t == chosen) {
            [playable addObject:t];
        }
    }
    return [self itemsForTracks:playable];
}

+ (instancetype)itemsForTracks:(NSArray *)tracks
{
    SLPlaybackItems *p = [[self alloc] init];
    NSMutableArray *items = [NSMutableArray array];
    NSMutableArray *kept = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (SLTrack *t in tracks) {
        NSString *item = [t path] ?: t.location;
        // The player keeps each file once; a song listed twice plays once
        if ([item length] == 0 || [seen containsObject:item]) {
            continue;
        }
        [seen addObject:item];
        [items addObject:item];
        [kept addObject:t];
    }
    p->_items = items;
    p->_tracks = kept;
    return p;
}

- (NSUInteger)indexOfTrack:(SLTrack *)track
{
    return [_tracks indexOfObjectIdenticalTo:track];
}

- (NSUInteger)addTrack:(SLTrack *)track
{
    NSString *item = [track path] ?: track.location;
    if ([item length] == 0) {
        return NSNotFound;
    }
    NSUInteger index = [_items indexOfObject:item];
    if (index != NSNotFound) {
        return index;
    }
    _items = [_items arrayByAddingObject:item];
    _tracks = [_tracks arrayByAddingObject:track];
    return [_items count] - 1;
}

@end

NSUInteger SLQueueTracks(PlayerPlaylist *playlist, SLPlaybackItems *items, NSArray *tracks,
                         BOOL next, NSUInteger anchor)
{
    NSUInteger current = [playlist currentIndex];
    BOOL anchorAhead = anchor != NSNotFound
        && [[playlist upcomingIndexes] containsObject:@(anchor)];
    NSUInteger after = (next || !anchorAhead) ? current : anchor;
    NSUInteger last = NSNotFound;
    for (SLTrack *t in tracks) {
        NSUInteger index = [items addTrack:t];
        // The song that plays stays where it is
        if (index == NSNotFound || index == current) {
            continue;
        }
        [playlist placeItem:[items items][index] afterIndex:after];
        after = index;
        last = index;
    }
    if (last == NSNotFound) {
        return anchorAhead ? anchor : NSNotFound;
    }
    // Songs played next go before those queued earlier, which still end
    // the queue
    return (next && anchorAhead) ? anchor : last;
}

NSArray *SLUpcomingTracks(PlayerPlaylist *playlist, SLPlaybackItems *items)
{
    NSMutableArray *upcoming = [NSMutableArray array];
    NSArray *tracks = [items tracks];
    for (NSNumber *n in [playlist upcomingIndexes]) {
        NSUInteger i = [n unsignedIntegerValue];
        if (i < [tracks count]) {
            [upcoming addObject:tracks[i]];
        }
    }
    return upcoming;
}

@implementation SLAlbum

- (instancetype)init
{
    self = [super init];
    if (self) {
        _tracks = [NSMutableArray array];
    }
    return self;
}

- (SLTrack *)artworkTrack
{
    for (SLTrack *t in _tracks) {
        if (t.hasArtwork) {
            return t;
        }
    }
    return [_tracks firstObject];
}

@end

NSArray *SLAlbumsOfTracks(NSArray *tracks)
{
    NSMutableArray *albums = [NSMutableArray array];
    NSMutableDictionary *byKey = [NSMutableDictionary dictionary];
    for (SLTrack *t in tracks) {
        NSString *title = t.album ?: @"";
        // Songs without an album make one per artist, not one big heap
        NSString *artist = t.compilation && [t.albumArtist length] == 0
            ? NSLocalizedString(@"Various Artists", nil) : ([t displayAlbumArtist] ?: @"");
        NSString *key = [NSString stringWithFormat:@"%@\n%@", [artist lowercaseString],
                                                   [title lowercaseString]];
        SLAlbum *album = byKey[key];
        if (album == nil) {
            album = [[SLAlbum alloc] init];
            album.title = title;
            album.artist = artist;
            byKey[key] = album;
            [albums addObject:album];
        }
        [album.tracks addObject:t];
    }
    return albums;
}
