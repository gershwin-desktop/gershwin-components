/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLSoundtrackLibrary.h"
#include <sqlite3.h>

static NSString *const kSoundLibraryDomain = @"io.github.gershwin-desktop.SoundLibrary";
static NSString *const kSoundLibraryDirectoryKey = @"SoundLibraryDirectory";
static NSString *const kDatabaseFileName = @"SoundLibrary Library.sqlite";
static NSString *const kErrorDomain = @"PictureLibrarySoundtrack";

/// The layouts of SoundLibrary's database this reader knows.  A newer
/// one may have moved what is read here, so it is not read at all.
static const int kKnownVersion = 1;
/// A library being written is waited for this long, then given up on.
static const int kBusyMilliseconds = 1500;

@implementation PLSoundtrackSong
@end

@implementation PLSoundtrackPlaylist
@end

static NSError *soundtrackError(NSString *reason)
{
    return [NSError errorWithDomain:kErrorDomain code:1 userInfo:@{NSLocalizedDescriptionKey: reason}];
}

static NSString *textAt(sqlite3_stmt *s, int column)
{
    const unsigned char *text = sqlite3_column_text(s, column);
    return text ? [NSString stringWithUTF8String:(const char *)text] : nil;
}

@implementation PLSoundtrackLibrary {
    NSArray *_songs;
    NSArray *_playlists;
    NSDictionary *_songsByID;
}

+ (NSString *)defaultPath
{
    NSDictionary *prefs = [[NSUserDefaults standardUserDefaults] persistentDomainForName:kSoundLibraryDomain];
    NSString *dir = prefs[kSoundLibraryDirectoryKey];
    if (![dir isKindOfClass:[NSString class]] || [dir length] == 0) {
        NSString *lib = [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES)
                         firstObject];
        dir = [lib stringByAppendingPathComponent:@"SoundLibrary"];
    }
    return [[dir stringByExpandingTildeInPath] stringByAppendingPathComponent:kDatabaseFileName];
}

+ (instancetype)libraryAtPath:(NSString *)path error:(NSError **)error
{
    if ([path length] == 0 || ![[NSFileManager defaultManager] isReadableFileAtPath:path]) {
        if (error) {
            *error = soundtrackError(NSLocalizedString(@"There is no music library.", nil));
        }
        return nil;
    }
    sqlite3 *db = NULL;
    if (sqlite3_open_v2([path fileSystemRepresentation], &db, SQLITE_OPEN_READONLY, NULL) != SQLITE_OK) {
        sqlite3_close(db);
        if (error) {
            *error = soundtrackError(NSLocalizedString(@"The music library cannot be opened.", nil));
        }
        return nil;
    }
    sqlite3_busy_timeout(db, kBusyMilliseconds);
    PLSoundtrackLibrary *library = [[self alloc] init];
    NSString *reason = [library readDatabase:db];
    sqlite3_close(db);
    if (reason) {
        if (error) {
            *error = soundtrackError(reason);
        }
        return nil;
    }
    return library;
}

/// Reads all that is needed in one transaction, so a library written
/// meanwhile is seen as it was at one moment.  The reason it could not
/// be read, else nil.
- (NSString *)readDatabase:(sqlite3 *)db
{
    sqlite3_stmt *s = NULL;
    int version = -1;
    if (sqlite3_prepare_v2(db, "PRAGMA user_version", -1, &s, NULL) == SQLITE_OK && sqlite3_step(s) == SQLITE_ROW) {
        version = sqlite3_column_int(s, 0);
    }
    sqlite3_finalize(s);
    if (version < 0) {
        return NSLocalizedString(@"The music library cannot be read.", nil);
    }
    if (version != kKnownVersion) {
        return NSLocalizedString(@"The music library was made by a version of SoundLibrary this version cannot read.", nil);
    }
    if (sqlite3_exec(db, "BEGIN", NULL, NULL, NULL) != SQLITE_OK) {
        return NSLocalizedString(@"The music library is busy.", nil);
    }
    NSString *reason = [self readSongs:db] ? nil : NSLocalizedString(@"The songs of the music library cannot be read.", nil);
    if (reason == nil && ![self readPlaylists:db]) {
        reason = NSLocalizedString(@"The playlists of the music library cannot be read.", nil);
    }
    sqlite3_exec(db, "COMMIT", NULL, NULL, NULL);
    return reason;
}

- (BOOL)readSongs:(sqlite3 *)db
{
    // Songs that are files: no podcasts, no streams, none switched off
    const char *sql =
        "SELECT track_id, name, COALESCE(NULLIF(album_artist, ''), artist), album, location, total_time"
        " FROM tracks WHERE location LIKE 'file://%' AND COALESCE(podcast, 0) = 0"
        " AND COALESCE(disabled, 0) = 0"
        " ORDER BY COALESCE(NULLIF(sort_album_artist, ''), NULLIF(album_artist, ''), NULLIF(sort_artist, ''),"
        " artist, '') COLLATE NOCASE, COALESCE(NULLIF(sort_album, ''), album, '') COLLATE NOCASE,"
        " disc_number, track_number, name COLLATE NOCASE";
    sqlite3_stmt *s = NULL;
    if (sqlite3_prepare_v2(db, sql, -1, &s, NULL) != SQLITE_OK) {
        sqlite3_finalize(s);
        return NO;
    }
    NSMutableArray *songs = [NSMutableArray array];
    NSMutableDictionary *byID = [NSMutableDictionary dictionary];
    int result;
    while ((result = sqlite3_step(s)) == SQLITE_ROW) {
        NSString *location = textAt(s, 4);
        NSString *path = location ? [[NSURL URLWithString:location] path] : nil;
        if ([path length] == 0) {
            continue;
        }
        PLSoundtrackSong *song = [[PLSoundtrackSong alloc] init];
        song.trackID = sqlite3_column_int64(s, 0);
        song.path = path;
        song.name = textAt(s, 1) ?: [[path lastPathComponent] stringByDeletingPathExtension];
        song.artist = textAt(s, 2) ?: @"";
        song.album = textAt(s, 3) ?: @"";
        // SoundLibrary keeps lengths in milliseconds
        song.seconds = MAX(0, sqlite3_column_int64(s, 5) / 1000.0);
        [songs addObject:song];
        byID[@(song.trackID)] = song;
    }
    sqlite3_finalize(s);
    if (result != SQLITE_DONE) {
        return NO;
    }
    _songs = songs;
    _songsByID = byID;
    return YES;
}

- (BOOL)readPlaylists:(sqlite3 *)db
{
    sqlite3_stmt *s = NULL;
    NSMutableDictionary *items = [NSMutableDictionary dictionary];
    if (sqlite3_prepare_v2(db, "SELECT playlist, track_id FROM playlist_items ORDER BY playlist, position",
                           -1, &s, NULL) != SQLITE_OK) {
        sqlite3_finalize(s);
        return NO;
    }
    int result;
    while ((result = sqlite3_step(s)) == SQLITE_ROW) {
        NSNumber *playlist = @(sqlite3_column_int64(s, 0));
        PLSoundtrackSong *song = _songsByID[@(sqlite3_column_int64(s, 1))];
        if (song == nil) {
            continue;
        }
        NSMutableArray *songs = items[playlist];
        if (songs == nil) {
            songs = [NSMutableArray array];
            items[playlist] = songs;
        }
        [songs addObject:song];
    }
    sqlite3_finalize(s);
    if (result != SQLITE_DONE) {
        return NO;
    }
    // Folders hold playlists, not songs; live smart playlists are worked
    // out by SoundLibrary and have no songs written, so they do not show
    if (sqlite3_prepare_v2(db, "SELECT row, persistent_id, name FROM playlists WHERE COALESCE(folder, 0) = 0"
                               " ORDER BY position, row", -1, &s, NULL) != SQLITE_OK) {
        sqlite3_finalize(s);
        return NO;
    }
    NSMutableArray *playlists = [NSMutableArray array];
    while ((result = sqlite3_step(s)) == SQLITE_ROW) {
        NSArray *songs = items[@(sqlite3_column_int64(s, 0))];
        if ([songs count] == 0) {
            continue;
        }
        PLSoundtrackPlaylist *p = [[PLSoundtrackPlaylist alloc] init];
        p.persistentID = textAt(s, 1) ?: [NSString stringWithFormat:@"row-%lld", sqlite3_column_int64(s, 0)];
        p.name = textAt(s, 2) ?: NSLocalizedString(@"Playlist", nil);
        p.songs = songs;
        [playlists addObject:p];
    }
    sqlite3_finalize(s);
    if (result != SQLITE_DONE) {
        return NO;
    }
    _playlists = playlists;
    return YES;
}

- (NSArray *)songs
{
    return _songs ?: @[];
}

- (NSArray *)playlists
{
    return _playlists ?: @[];
}

- (NSArray *)songsWithIDs:(NSArray *)ids
{
    NSMutableArray *songs = [NSMutableArray array];
    for (id trackID in ids) {
        PLSoundtrackSong *song = [trackID isKindOfClass:[NSNumber class]] ? _songsByID[trackID] : nil;
        if (song) {
            [songs addObject:song];
        }
    }
    return songs;
}

- (PLSoundtrackPlaylist *)playlistWithPersistentID:(NSString *)persistentID
{
    for (PLSoundtrackPlaylist *p in _playlists) {
        if ([p.persistentID isEqual:persistentID]) {
            return p;
        }
    }
    return nil;
}

@end

NSArray *PLSoundtrackPlayableSongs(NSArray *songs)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *playable = [NSMutableArray array];
    for (PLSoundtrackSong *song in songs) {
        if ([fm isReadableFileAtPath:song.path]) {
            [playable addObject:song];
        }
    }
    return playable;
}

double PLSoundtrackLength(NSArray *songs)
{
    double total = 0;
    for (PLSoundtrackSong *song in songs) {
        total += song.seconds;
    }
    return total;
}
