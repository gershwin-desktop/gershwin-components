/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLLibraryFormat.h"
#import "SLLibrary.h"
#import "SLTrack.h"
#import "SLPlaylist.h"
#import "SLSmartRules.h"

NSString *const SLOwnKeyPrefix = @"SoundLibrary ";

static NSString *const kSmartRulesKey = @"SoundLibrary Smart Rules";
static NSString *const kErrorDomain = @"SoundLibrary";

// Seconds from 1904-01-01 to 1970-01-01: the epoch of the older "Play Date"
static const double kPlayDateEpochOffset = 2082844800.0;

typedef NS_ENUM(NSInteger, SLKeyType) {
    SLKeyString,
    SLKeyInteger,
    SLKeyDate,
    SLKeyBool
};

typedef struct {
    const char *key;
    const char *property;
    SLKeyType type;
} SLKeyMapping;

// The track keys this program reads and writes, in the order the format
// usually lists them
static const SLKeyMapping kTrackKeys[] = {
    {"Track ID", "trackID", SLKeyInteger},
    {"Name", "name", SLKeyString},
    {"Artist", "artist", SLKeyString},
    {"Album Artist", "albumArtist", SLKeyString},
    {"Composer", "composer", SLKeyString},
    {"Album", "album", SLKeyString},
    {"Genre", "genre", SLKeyString},
    {"Kind", "kind", SLKeyString},
    {"Size", "size", SLKeyInteger},
    {"Total Time", "totalTime", SLKeyInteger},
    {"Disc Number", "discNumber", SLKeyInteger},
    {"Disc Count", "discCount", SLKeyInteger},
    {"Track Number", "trackNumber", SLKeyInteger},
    {"Track Count", "trackCount", SLKeyInteger},
    {"Year", "year", SLKeyInteger},
    {"Date Modified", "dateModified", SLKeyDate},
    {"Date Added", "dateAdded", SLKeyDate},
    {"Bit Rate", "bitRate", SLKeyInteger},
    {"Sample Rate", "sampleRate", SLKeyInteger},
    {"Grouping", "grouping", SLKeyString},
    {"Comments", "comments", SLKeyString},
    {"BPM", "bpm", SLKeyInteger},
    {"Play Count", "playCount", SLKeyInteger},
    {"Play Date UTC", "playDate", SLKeyDate},
    {"Skip Count", "skipCount", SLKeyInteger},
    {"Skip Date", "skipDate", SLKeyDate},
    {"Rating", "rating", SLKeyInteger},
    {"Compilation", "compilation", SLKeyBool},
    {"Disabled", "disabled", SLKeyBool},
    {"Start Time", "startTime", SLKeyInteger},
    {"Stop Time", "stopTime", SLKeyInteger},
    {"Bookmarkable", "bookmarkable", SLKeyBool},
    {"Bookmark Time", "bookmarkTime", SLKeyInteger},
    {"Volume Adjustment", "volumeAdjustment", SLKeyInteger},
    {"Equalizer", "equalizer", SLKeyString},
    {"Sort Name", "sortName", SLKeyString},
    {"Sort Artist", "sortArtist", SLKeyString},
    {"Sort Album Artist", "sortAlbumArtist", SLKeyString},
    {"Sort Album", "sortAlbum", SLKeyString},
    {"Sort Composer", "sortComposer", SLKeyString},
    {"Podcast", "podcast", SLKeyBool},
    {"Persistent ID", "persistentID", SLKeyString},
    {"Track Type", "trackType", SLKeyString},
    {"Location", "location", SLKeyString},
    {"SoundLibrary Has Artwork", "hasArtwork", SLKeyBool},
    {"SoundLibrary Lyrics", "lyrics", SLKeyString},
    {"SoundLibrary Loudness", "loudness", SLKeyInteger},
};

// Written from other properties: never kept as extra data
static NSString *const kDerivedTrackKeys[] = {@"Play Date"};

static NSError *formatError(NSString *reason)
{
    return [NSError errorWithDomain:kErrorDomain code:1
                           userInfo:@{NSLocalizedDescriptionKey: reason}];
}

static NSString *const kBuiltInListKeys[] = {
    @"Master", @"Distinguished Kind", @"Music", @"Movies", @"TV Shows", @"Podcasts",
    @"Audiobooks", @"Purchased Music"
};

@implementation SLImportReport
- (instancetype)init
{
    self = [super init];
    if (self) {
        _missingFiles = [NSMutableArray array];
    }
    return self;
}
@end

@implementation SLLibraryFormat

#pragma mark - Tracks

+ (NSDictionary *)propertyListForTrack:(SLTrack *)track
{
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithDictionary:track.extraProperties];
    size_t i;
    for (i = 0; i < sizeof(kTrackKeys) / sizeof(kTrackKeys[0]); i++) {
        NSString *key = [NSString stringWithUTF8String:kTrackKeys[i].key];
        id value = [track valueForKey:[NSString stringWithUTF8String:kTrackKeys[i].property]];
        switch (kTrackKeys[i].type) {
        case SLKeyString:
            if ([value length] > 0) {
                d[key] = value;
            }
            break;
        case SLKeyInteger:
            // The format leaves out numbers it does not know, rather than 0
            if ([value longLongValue] != 0) {
                d[key] = [NSNumber numberWithLongLong:[value longLongValue]];
            }
            break;
        case SLKeyDate:
            if (value) {
                d[key] = value;
            }
            break;
        case SLKeyBool:
            if ([value boolValue]) {
                d[key] = [NSNumber numberWithBool:YES];
            }
            break;
        }
    }
    if (track.playDate) {
        // The older key, still read by some programs: local wall clock
        // time in seconds since 1904
        NSInteger offset = [[NSTimeZone localTimeZone] secondsFromGMTForDate:track.playDate];
        double seconds = [track.playDate timeIntervalSince1970] + kPlayDateEpochOffset + offset;
        d[@"Play Date"] = [NSNumber numberWithLongLong:(long long)seconds];
    }
    return d;
}

+ (SLTrack *)trackWithPropertyList:(NSDictionary *)plist
{
    if (![plist isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    SLTrack *track = [[SLTrack alloc] init];
    NSMutableDictionary *extra = [plist mutableCopy];
    size_t i;
    for (i = 0; i < sizeof(kTrackKeys) / sizeof(kTrackKeys[0]); i++) {
        NSString *key = [NSString stringWithUTF8String:kTrackKeys[i].key];
        NSString *property = [NSString stringWithUTF8String:kTrackKeys[i].property];
        id value = plist[key];
        if (value == nil) {
            continue;
        }
        BOOL used = NO;
        switch (kTrackKeys[i].type) {
        case SLKeyString:
            if ([value isKindOfClass:[NSString class]]) {
                [track setValue:value forKey:property];
                used = YES;
            }
            break;
        case SLKeyInteger:
        case SLKeyBool:
            if ([value isKindOfClass:[NSNumber class]]) {
                [track setValue:value forKey:property];
                used = YES;
            }
            break;
        case SLKeyDate:
            if ([value isKindOfClass:[NSDate class]]) {
                [track setValue:value forKey:property];
                used = YES;
            }
            break;
        }
        // A value of an unexpected type stays as it was, for its writer
        if (used) {
            [extra removeObjectForKey:key];
        }
    }
    for (i = 0; i < sizeof(kDerivedTrackKeys) / sizeof(kDerivedTrackKeys[0]); i++) {
        [extra removeObjectForKey:kDerivedTrackKeys[i]];
    }
    track.rating = MAX(0, MIN(100, track.rating));
    track.extraProperties = extra;
    return track;
}

#pragma mark - Playlists

+ (NSDictionary *)builtInPlaylistNamed:(NSString *)name
                                    id:(NSInteger)playlistID
                          persistentID:(NSString *)persistentID
                                  keys:(NSDictionary *)keys
                                tracks:(NSArray *)tracks
{
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithDictionary:keys];
    d[@"Name"] = name;
    d[@"Playlist ID"] = @(playlistID);
    d[@"Playlist Persistent ID"] = persistentID;
    d[@"All Items"] = [NSNumber numberWithBool:YES];
    d[@"Playlist Items"] = [self itemsForTracks:tracks];
    return d;
}

+ (NSArray *)itemsForTracks:(NSArray *)tracks
{
    NSMutableArray *items = [NSMutableArray arrayWithCapacity:[tracks count]];
    for (SLTrack *t in tracks) {
        [items addObject:@{@"Track ID": @(t.trackID)}];
    }
    return items;
}

+ (NSDictionary *)propertyListForPlaylist:(SLPlaylist *)playlist library:(SLLibrary *)library
{
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithDictionary:playlist.extraProperties];
    d[@"Name"] = playlist.name ?: @"";
    d[@"Playlist ID"] = @(playlist.playlistID);
    d[@"Playlist Persistent ID"] = playlist.persistentID ?: @"";
    d[@"All Items"] = [NSNumber numberWithBool:YES];
    if (playlist.smartRules) {
        d[kSmartRulesKey] = [playlist.smartRules propertyList];
    }
    if (playlist.folder) {
        d[@"Folder"] = @YES;
    }
    if ([playlist.parentPersistentID length] > 0) {
        d[@"Parent Persistent ID"] = playlist.parentPersistentID;
    }
    d[@"Playlist Items"] = [self itemsForTracks:[library tracksOfPlaylist:playlist]];
    return d;
}

+ (BOOL)isBuiltInPlaylist:(NSDictionary *)d
{
    size_t i;
    for (i = 0; i < sizeof(kBuiltInListKeys) / sizeof(kBuiltInListKeys[0]); i++) {
        if (d[kBuiltInListKeys[i]] != nil) {
            return YES;
        }
    }
    return NO;
}

// The library, the songs and the podcasts are this program's own lists:
// written from the tracks each time, never read back
+ (BOOL)isRegeneratedPlaylist:(NSDictionary *)d
{
    id kind = d[@"Distinguished Kind"];
    if ([d[@"Master"] boolValue] || [d[@"Music"] boolValue] || [d[@"Podcasts"] boolValue]) {
        return YES;
    }
    if ([kind isKindOfClass:[NSNumber class]] && ([kind integerValue] == 4 || [kind integerValue] == 10)) {
        return YES;
    }
    return NO;
}

+ (SLPlaylist *)playlistWithPropertyList:(NSDictionary *)d library:(SLLibrary *)library
{
    SLPlaylist *p = [[SLPlaylist alloc] init];
    NSMutableDictionary *extra = [d mutableCopy];
    id name = d[@"Name"];
    p.name = [name isKindOfClass:[NSString class]] ? name : nil;
    id playlistID = d[@"Playlist ID"];
    p.playlistID = [playlistID isKindOfClass:[NSNumber class]] ? [playlistID integerValue] : 0;
    id persistentID = d[@"Playlist Persistent ID"];
    p.persistentID = [persistentID isKindOfClass:[NSString class]] ? persistentID : nil;
    p.folder = [d[@"Folder"] respondsToSelector:@selector(boolValue)] && [d[@"Folder"] boolValue];
    id parent = d[@"Parent Persistent ID"];
    p.parentPersistentID = [parent isKindOfClass:[NSString class]] ? parent : nil;
    // A folder's songs are written for other readers; here they come
    // from the playlists in it
    NSArray *items = p.folder ? nil : d[@"Playlist Items"];
    if ([items isKindOfClass:[NSArray class]]) {
        for (NSDictionary *item in items) {
            if (![item isKindOfClass:[NSDictionary class]]) {
                continue;
            }
            id trackID = item[@"Track ID"];
            if ([trackID isKindOfClass:[NSNumber class]] && [library trackWithID:[trackID integerValue]]) {
                [p.trackIDs addObject:@([trackID integerValue])];
            }
        }
    }
    SLSmartRules *rules = [SLSmartRules rulesWithPropertyList:d[kSmartRulesKey]];
    if (rules) {
        p.smartRules = rules;
    } else if (d[@"Smart Info"] || d[@"Smart Criteria"]) {
        p.foreignSmart = YES;
    }
    for (NSString *key in @[@"Name", @"Playlist ID", @"Playlist Persistent ID", @"All Items",
                            @"Playlist Items", kSmartRulesKey, @"Folder", @"Parent Persistent ID"]) {
        [extra removeObjectForKey:key];
    }
    p.extraProperties = extra;
    return p;
}

#pragma mark - Library

+ (NSDictionary *)propertyListForLibrary:(SLLibrary *)library
                      applicationVersion:(NSString *)version
                                    date:(NSDate *)date
{
    NSMutableDictionary *root = [NSMutableDictionary dictionaryWithDictionary:library.extraProperties];
    root[@"Major Version"] = @1;
    root[@"Minor Version"] = @1;
    root[@"Application Version"] = version ?: @"1.0";
    root[@"Date"] = date ?: [NSDate date];
    root[@"Features"] = @5;
    root[@"Show Content Ratings"] = [NSNumber numberWithBool:YES];
    if (library.musicFolder) {
        root[@"Music Folder"] = library.musicFolder;
    }
    root[@"Library Persistent ID"] = library.libraryPersistentID;

    NSMutableDictionary *tracks = [NSMutableDictionary dictionary];
    for (SLTrack *t in [library tracks]) {
        tracks[[NSString stringWithFormat:@"%ld", (long)t.trackID]] = [self propertyListForTrack:t];
    }
    root[@"Tracks"] = tracks;

    // The built-in lists get IDs and persistent IDs derived from the
    // library's, so they stay the same from one save to the next
    NSString *base = library.libraryPersistentID ?: @"0000000000000000";
    NSString *prefix = [base substringToIndex:MIN((NSUInteger)12, [base length])];
    NSMutableArray *playlists = [NSMutableArray array];
    [playlists addObject:[self builtInPlaylistNamed:@"Library" id:1
                                       persistentID:[prefix stringByAppendingString:@"0001"]
                                               keys:@{@"Master": [NSNumber numberWithBool:YES],
                                                      @"Visible": [NSNumber numberWithBool:NO]}
                                             tracks:[library tracks]]];
    [playlists addObject:[self builtInPlaylistNamed:@"Music" id:2
                                       persistentID:[prefix stringByAppendingString:@"0002"]
                                               keys:@{@"Distinguished Kind": @4,
                                                      @"Music": [NSNumber numberWithBool:YES]}
                                             tracks:[library musicTracks]]];
    [playlists addObject:[self builtInPlaylistNamed:@"Podcasts" id:3
                                       persistentID:[prefix stringByAppendingString:@"0003"]
                                               keys:@{@"Distinguished Kind": @10,
                                                      @"Podcasts": [NSNumber numberWithBool:YES]}
                                             tracks:[library podcastTracks]]];
    [playlists addObjectsFromArray:library.preservedPlaylists];
    for (SLPlaylist *p in [library playlists]) {
        [playlists addObject:[self propertyListForPlaylist:p library:library]];
    }
    root[@"Playlists"] = playlists;
    return root;
}

+ (SLLibrary *)libraryWithPropertyList:(id)plist error:(NSError **)error
{
    if (![plist isKindOfClass:[NSDictionary class]]
        || (plist[@"Tracks"] && ![plist[@"Tracks"] isKindOfClass:[NSDictionary class]])
        || (plist[@"Playlists"] && ![plist[@"Playlists"] isKindOfClass:[NSArray class]])
        || (!plist[@"Tracks"] && !plist[@"Major Version"])) {
        if (error) {
            *error = formatError(NSLocalizedString(@"The file is not a music library.", nil));
        }
        return nil;
    }
    NSDictionary *root = plist;
    SLLibrary *library = [[SLLibrary alloc] init];
    [library beginChanges];
    NSMutableDictionary *extra = [root mutableCopy];
    for (NSString *key in @[@"Major Version", @"Minor Version", @"Application Version", @"Date",
                            @"Features", @"Show Content Ratings", @"Music Folder",
                            @"Library Persistent ID", @"Tracks", @"Playlists"]) {
        [extra removeObjectForKey:key];
    }
    library.extraProperties = extra;
    if ([root[@"Library Persistent ID"] isKindOfClass:[NSString class]]) {
        library.libraryPersistentID = root[@"Library Persistent ID"];
    }
    if ([root[@"Music Folder"] isKindOfClass:[NSString class]]) {
        library.musicFolder = root[@"Music Folder"];
    }

    // Added in Track ID order, so a library comes back in the order it was
    // built and its IDs stay what they were
    NSDictionary *tracks = root[@"Tracks"];
    NSArray *keys = [[tracks allKeys] sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
        long long x = [a longLongValue];
        long long y = [b longLongValue];
        return x < y ? NSOrderedAscending : x > y ? NSOrderedDescending : NSOrderedSame;
    }];
    for (NSString *key in keys) {
        SLTrack *t = [self trackWithPropertyList:tracks[key]];
        if (t == nil) {
            continue;
        }
        if (t.trackID <= 0) {
            t.trackID = [key integerValue];
        }
        [library addTrack:t];
    }

    for (NSDictionary *d in root[@"Playlists"]) {
        if (![d isKindOfClass:[NSDictionary class]] || [self isRegeneratedPlaylist:d]) {
            continue;
        }
        if ([self isBuiltInPlaylist:d]) {
            [library.preservedPlaylists addObject:d];
            continue;
        }
        [library addPlaylist:[self playlistWithPropertyList:d library:library]];
    }
    [library endChanges];
    return library;
}

+ (NSData *)dataForLibrary:(SLLibrary *)library applicationVersion:(NSString *)version
{
    NSDictionary *plist = [self propertyListForLibrary:library applicationVersion:version
                                                  date:[NSDate date]];
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:plist
                                                              format:NSPropertyListXMLFormat_v1_0
                                                             options:0
                                                               error:NULL];
    return [self dataWithoutDocumentType:data];
}

+ (NSData *)dataForPlaylist:(SLPlaylist *)playlist ofLibrary:(SLLibrary *)library
         applicationVersion:(NSString *)version
{
    NSMutableDictionary *root = [NSMutableDictionary dictionary];
    root[@"Major Version"] = @1;
    root[@"Minor Version"] = @1;
    root[@"Application Version"] = version ?: @"1.0";
    root[@"Date"] = [NSDate date];
    root[@"Features"] = @5;
    root[@"Show Content Ratings"] = [NSNumber numberWithBool:YES];
    if (library.libraryPersistentID) {
        root[@"Library Persistent ID"] = library.libraryPersistentID;
    }
    NSArray *songs = [library tracksOfPlaylist:playlist];
    NSMutableDictionary *tracks = [NSMutableDictionary dictionary];
    for (SLTrack *t in songs) {
        tracks[[NSString stringWithFormat:@"%ld", (long)t.trackID]] = [self propertyListForTrack:t];
    }
    root[@"Tracks"] = tracks;
    // On its own, it is a plain list of the songs it holds: no folder
    // around it, no rules a reader could work out differently
    NSMutableDictionary *p = [[self propertyListForPlaylist:playlist library:library] mutableCopy];
    for (NSString *key in @[@"Folder", @"Parent Persistent ID", kSmartRulesKey, @"Smart Info", @"Smart Criteria"]) {
        [p removeObjectForKey:key];
    }
    root[@"Playlists"] = @[p];
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:root
                                                              format:NSPropertyListXMLFormat_v1_0
                                                             options:0
                                                               error:NULL];
    return [self dataWithoutDocumentType:data];
}

// The document type names a vendor's DTD; readers of the format do not
// need it, and none of them fetches it
+ (NSData *)dataWithoutDocumentType:(NSData *)data
{
    NSData *marker = [@"<!DOCTYPE" dataUsingEncoding:NSUTF8StringEncoding];
    NSRange start = [data rangeOfData:marker options:0 range:NSMakeRange(0, MIN([data length], (NSUInteger)512))];
    if (start.location == NSNotFound) {
        return data;
    }
    NSData *close = [@">" dataUsingEncoding:NSUTF8StringEncoding];
    NSRange end = [data rangeOfData:close options:0
                              range:NSMakeRange(start.location, [data length] - start.location)];
    if (end.location == NSNotFound) {
        return data;
    }
    NSUInteger cut = NSMaxRange(end);
    const char *bytes = [data bytes];
    if (cut < [data length] && bytes[cut] == '\n') {
        cut++;
    }
    NSMutableData *clean = [NSMutableData dataWithData:[data subdataWithRange:NSMakeRange(0, start.location)]];
    [clean appendData:[data subdataWithRange:NSMakeRange(cut, [data length] - cut)]];
    return clean;
}

+ (SLLibrary *)libraryWithData:(NSData *)data error:(NSError **)error
{
    if (data == nil) {
        if (error) {
            *error = formatError(NSLocalizedString(@"The file cannot be read.", nil));
        }
        return nil;
    }
    NSError *parseError = nil;
    id plist = [NSPropertyListSerialization propertyListWithData:data
                                                         options:NSPropertyListImmutable
                                                          format:NULL
                                                           error:&parseError];
    if (plist == nil) {
        if (error) {
            *error = formatError(NSLocalizedString(@"The file is not a property list.", nil));
        }
        return nil;
    }
    return [self libraryWithPropertyList:plist error:error];
}

+ (BOOL)writeLibrary:(SLLibrary *)library toPath:(NSString *)path
          backupPath:(NSString *)backupPath
  applicationVersion:(NSString *)version error:(NSError **)error
{
    NSData *data = [self dataForLibrary:library applicationVersion:version];
    if (data == nil) {
        if (error) {
            *error = formatError(NSLocalizedString(@"The library cannot be put into the file format.", nil));
        }
        return NO;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:[path stringByDeletingLastPathComponent]
  withIntermediateDirectories:YES attributes:nil error:NULL];
    if (backupPath && [fm fileExistsAtPath:path]) {
        // A copy, not a move: if writing fails, the library file stays
        [fm removeItemAtPath:backupPath error:NULL];
        [fm copyItemAtPath:path toPath:backupPath error:NULL];
    }
    if (![data writeToFile:path atomically:YES]) {
        if (error) {
            *error = formatError([NSString stringWithFormat:NSLocalizedString(@"The library cannot be written to %@.", nil), path]);
        }
        return NO;
    }
    return YES;
}

+ (SLLibrary *)readLibraryAtPath:(NSString *)path error:(NSError **)error
{
    return [self libraryWithData:[NSData dataWithContentsOfFile:path] error:error];
}

#pragma mark - Import

+ (NSString *)canonicalFileLocation:(NSString *)location
{
    if (![location isKindOfClass:[NSString class]] || ![location hasPrefix:@"file:"]) {
        return nil;
    }
    NSString *path = [[NSURL URLWithString:location] path];
    if ([path length] == 0) {
        // Not escaped as a URL must be: take the rest as a path
        NSString *rest = [location substringFromIndex:5];
        while ([rest hasPrefix:@"//"]) {
            rest = [rest substringFromIndex:1];
        }
        if ([rest hasPrefix:@"/localhost/"]) {
            rest = [rest substringFromIndex:10];
        }
        path = [rest stringByRemovingPercentEncoding] ?: rest;
    }
    if ([path length] == 0) {
        return nil;
    }
    return [[NSURL fileURLWithPath:path] absoluteString];
}

+ (SLImportReport *)importLibraryAtPath:(NSString *)path into:(SLLibrary *)library
                                  error:(NSError **)error
{
    SLLibrary *source = [self readLibraryAtPath:path error:error];
    if (source == nil) {
        return nil;
    }
    return [self importLibrary:source into:library];
}

+ (SLImportReport *)importLibrary:(SLLibrary *)source into:(SLLibrary *)library
{
    SLImportReport *report = [[SLImportReport alloc] init];
    NSMutableDictionary *idMap = [NSMutableDictionary dictionary];
    NSFileManager *fm = [NSFileManager defaultManager];
    [library beginChanges];
    for (SLTrack *foreign in [source tracks]) {
        SLTrack *t = [foreign copy];
        NSString *canonical = [self canonicalFileLocation:t.location];
        if (canonical) {
            t.location = canonical;
            if (![fm fileExistsAtPath:[t path]]) {
                [report.missingFiles addObject:[t path]];
            }
        }
        SLTrack *existing = [library trackWithLocation:t.location];
        if (existing) {
            existing.playCount = MAX(existing.playCount, t.playCount);
            if (t.playDate && (!existing.playDate || [t.playDate compare:existing.playDate] == NSOrderedDescending)) {
                existing.playDate = t.playDate;
            }
            if (existing.rating == 0) {
                existing.rating = t.rating;
            }
            idMap[@(foreign.trackID)] = @(existing.trackID);
            report.tracksMerged++;
            continue;
        }
        // A new ID; its persistent ID is kept unless this library has it
        t.trackID = 0;
        SLTrack *added = [library addTrack:t];
        idMap[@(foreign.trackID)] = @(added.trackID);
        report.tracksAdded++;
    }
    NSMutableDictionary *renamed = [NSMutableDictionary dictionary];
    NSMutableArray *added = [NSMutableArray array];
    for (SLPlaylist *foreign in [source playlists]) {
        SLPlaylist *p = [[SLPlaylist alloc] init];
        p.name = foreign.name;
        p.persistentID = foreign.persistentID;
        p.smartRules = [foreign.smartRules copy];
        p.foreignSmart = foreign.foreignSmart;
        p.folder = foreign.folder;
        p.parentPersistentID = foreign.parentPersistentID;
        p.extraProperties = [foreign.extraProperties mutableCopy];
        for (NSNumber *n in foreign.trackIDs) {
            NSNumber *mapped = idMap[n];
            if (mapped) {
                [p.trackIDs addObject:mapped];
            }
        }
        [library addPlaylist:p];
        if (foreign.persistentID) {
            renamed[foreign.persistentID] = p.persistentID;
        }
        [added addObject:p];
        report.playlistsAdded++;
    }
    // A playlist that clashed with one here got a new persistent ID; the
    // playlists in it follow
    for (SLPlaylist *p in added) {
        if (p.parentPersistentID && renamed[p.parentPersistentID]) {
            p.parentPersistentID = renamed[p.parentPersistentID];
        }
    }
    [library endChanges];
    return report;
}

@end
