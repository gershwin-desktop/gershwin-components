/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLSongList.h"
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

// The sort-as text is used as it is; only the shown text loses its article
static NSComparisonResult compareSortAs(NSString *sortA, NSString *a, NSString *sortB, NSString *b)
{
    NSString *x = [sortA length] > 0 ? sortA : sortable(a);
    NSString *y = [sortB length] > 0 ? sortB : sortable(b);
    return compareText(x, y, NO);
}

static NSComparisonResult compareNumbers(long long a, long long b)
{
    return a < b ? NSOrderedAscending : a > b ? NSOrderedDescending : NSOrderedSame;
}

static NSComparisonResult compareDates(NSDate *a, NSDate *b)
{
    return [(a ?: [NSDate distantPast]) compare:(b ?: [NSDate distantPast])];
}

static NSComparisonResult compareByKey(SLTrack *a, SLTrack *b, NSString *key)
{
    if ([key isEqual:SLColumnName]) {
        return compareSortAs(a.sortName, [a displayName], b.sortName, [b displayName]);
    }
    if ([key isEqual:SLColumnArtist]) {
        return compareSortAs(a.sortArtist, a.artist, b.sortArtist, b.artist);
    }
    if ([key isEqual:SLColumnAlbumArtist]) {
        NSString *sa = [a.albumArtist length] ? a.sortAlbumArtist : a.sortArtist;
        NSString *sb = [b.albumArtist length] ? b.sortAlbumArtist : b.sortArtist;
        return compareSortAs(sa, [a displayAlbumArtist], sb, [b displayAlbumArtist]);
    }
    if ([key isEqual:SLColumnAlbum]) {
        return compareSortAs(a.sortAlbum, a.album, b.sortAlbum, b.album);
    }
    if ([key isEqual:SLColumnGenre]) {
        return compareText(a.genre, b.genre, NO);
    }
    if ([key isEqual:SLColumnComposer]) {
        return compareSortAs(a.sortComposer, a.composer, b.sortComposer, b.composer);
    }
    if ([key isEqual:SLColumnGrouping]) {
        return compareText(a.grouping, b.grouping, NO);
    }
    if ([key isEqual:SLColumnBPM]) {
        return compareNumbers(a.bpm, b.bpm);
    }
    if ([key isEqual:SLColumnSkipCount]) {
        return compareNumbers(a.skipCount, b.skipCount);
    }
    if ([key isEqual:SLColumnLastSkipped]) {
        return compareDates(a.skipDate, b.skipDate);
    }
    if ([key isEqual:SLColumnKind]) {
        return compareText(a.kind, b.kind, NO);
    }
    if ([key isEqual:SLColumnComments]) {
        return compareText(a.comments, b.comments, NO);
    }
    if ([key isEqual:SLColumnLastPlayed]) {
        return compareDates(a.playDate, b.playDate);
    }
    if ([key isEqual:SLColumnDateAdded]) {
        return compareDates(a.dateAdded, b.dateAdded);
    }
    if ([key isEqual:SLColumnYear]) {
        return compareNumbers(a.year, b.year);
    }
    if ([key isEqual:SLColumnTime]) {
        return compareNumbers(a.totalTime, b.totalTime);
    }
    if ([key isEqual:SLColumnTrackNumber]) {
        return compareNumbers(a.trackNumber, b.trackNumber);
    }
    if ([key isEqual:SLColumnDiscNumber]) {
        return compareNumbers(a.discNumber, b.discNumber);
    }
    if ([key isEqual:SLColumnRating]) {
        return compareNumbers(a.rating, b.rating);
    }
    if ([key isEqual:SLColumnPlayCount]) {
        return compareNumbers(a.playCount, b.playCount);
    }
    if ([key isEqual:SLColumnBitRate]) {
        return compareNumbers(a.bitRate, b.bitRate);
    }
    if ([key isEqual:SLColumnSampleRate]) {
        return compareNumbers(a.sampleRate, b.sampleRate);
    }
    if ([key isEqual:SLColumnSize]) {
        return compareNumbers(a.size, b.size);
    }
    return NSOrderedSame;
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
    // Stable: equal songs keep the order they came in
    NSMutableArray *indexed = [NSMutableArray arrayWithCapacity:[tracks count]];
    NSUInteger i = 0;
    for (SLTrack *t in tracks) {
        [indexed addObject:@[t, @(i++)]];
    }
    [indexed sortUsingComparator:^NSComparisonResult(NSArray *x, NSArray *y) {
        SLTrack *a = x[0];
        SLTrack *b = y[0];
        NSComparisonResult r = compareByKey(a, b, key);
        if (r != NSOrderedSame) {
            return ascending ? r : (NSComparisonResult)-r;
        }
        for (NSString *k in tiebreak) {
            r = compareByKey(a, b, k);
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
            ? @"Various Artists" : ([t displayAlbumArtist] ?: @"");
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
