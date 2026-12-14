/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLLibraryDatabase.h"
#import "SLLibrary.h"
#import "SLTrack.h"
#import "SLPlaylist.h"
#import "SLSmartRules.h"
#include <sqlite3.h>

const int SLLibraryDatabaseVersion = 1;

static NSString *const kErrorDomain = @"SoundLibrary";

// The song columns after "row", in the order they are bound and read.
// One list makes the schema, the statements, writing and reading, so
// they cannot disagree.  extra (the keys this program has no property
// for) follows them.
#define SL_TRACK_COLUMNS(TEXT, INT, DATE, FLAG, REAL) \
    INT(trackID, "track_id") \
    TEXT(persistentID, "persistent_id") \
    TEXT(name, "name") \
    TEXT(artist, "artist") \
    TEXT(albumArtist, "album_artist") \
    TEXT(composer, "composer") \
    TEXT(album, "album") \
    TEXT(genre, "genre") \
    TEXT(kind, "kind") \
    INT(size, "size") \
    INT(totalTime, "total_time") \
    INT(discNumber, "disc_number") \
    INT(discCount, "disc_count") \
    INT(trackNumber, "track_number") \
    INT(trackCount, "track_count") \
    INT(year, "year") \
    DATE(dateModified, "date_modified") \
    DATE(dateAdded, "date_added") \
    INT(bitRate, "bit_rate") \
    INT(sampleRate, "sample_rate") \
    TEXT(grouping, "grouping") \
    TEXT(comments, "comments") \
    INT(bpm, "bpm") \
    INT(playCount, "play_count") \
    DATE(playDate, "play_date") \
    INT(skipCount, "skip_count") \
    DATE(skipDate, "skip_date") \
    INT(rating, "rating") \
    FLAG(compilation, "compilation") \
    FLAG(disabled, "disabled") \
    INT(startTime, "start_time") \
    INT(stopTime, "stop_time") \
    FLAG(bookmarkable, "bookmarkable") \
    INT(bookmarkTime, "bookmark_time") \
    INT(volumeAdjustment, "volume_adjustment") \
    TEXT(equalizer, "equalizer") \
    TEXT(sortName, "sort_name") \
    TEXT(sortArtist, "sort_artist") \
    TEXT(sortAlbumArtist, "sort_album_artist") \
    TEXT(sortAlbum, "sort_album") \
    TEXT(sortComposer, "sort_composer") \
    FLAG(podcast, "podcast") \
    TEXT(trackType, "track_type") \
    TEXT(location, "location") \
    FLAG(hasArtwork, "has_artwork") \
    TEXT(lyrics, "lyrics") \
    INT(loudness, "loudness") \
    INT(fileDevice, "file_device") \
    INT(fileInode, "file_inode") \
    INT(fileSize, "file_size") \
    REAL(fileModified, "file_modified")

#define SL_COLUMN_NAME(property, column) column,
static const char *const kTrackColumns[] = {
    SL_TRACK_COLUMNS(SL_COLUMN_NAME, SL_COLUMN_NAME, SL_COLUMN_NAME, SL_COLUMN_NAME, SL_COLUMN_NAME)
};
#undef SL_COLUMN_NAME

#define SL_COLUMN_TEXT(property, column) "TEXT",
#define SL_COLUMN_INT(property, column) "INTEGER",
#define SL_COLUMN_REAL(property, column) "REAL",
static const char *const kTrackColumnTypes[] = {
    SL_TRACK_COLUMNS(SL_COLUMN_TEXT, SL_COLUMN_INT, SL_COLUMN_REAL, SL_COLUMN_INT, SL_COLUMN_REAL)
};
#undef SL_COLUMN_TEXT
#undef SL_COLUMN_INT
#undef SL_COLUMN_REAL

static const int kTrackColumnCount = (int)(sizeof(kTrackColumns) / sizeof(kTrackColumns[0]));

static NSString *const kPlaylistColumns[] = {
    @"position", @"playlist_id", @"persistent_id", @"name", @"folder",
    @"parent_persistent_id", @"smart_rules", @"foreign_smart", @"extra"
};
static const int kPlaylistColumnCount = (int)(sizeof(kPlaylistColumns) / sizeof(kPlaylistColumns[0]));

static NSString *const kLibraryPersistentIDKey = @"persistent_id";
static NSString *const kMusicFolderKey = @"music_folder";
static NSString *const kLibraryExtraKey = @"extra";
static NSString *const kPreservedPlaylistsKey = @"preserved_playlists";

static NSError *databaseError(NSString *reason)
{
    return [NSError errorWithDomain:kErrorDomain code:2
                           userInfo:@{NSLocalizedDescriptionKey: reason}];
}

#pragma mark - Values

// Property lists go into blobs in the binary format: smaller and quicker
// to read than XML
static NSData *dataOfPropertyList(id plist)
{
    if (plist == nil || plist == [NSNull null]) {
        return nil;
    }
    if ([plist respondsToSelector:@selector(count)] && [plist count] == 0) {
        return nil;
    }
    return [NSPropertyListSerialization dataWithPropertyList:plist
                                                      format:NSPropertyListBinaryFormat_v1_0
                                                     options:0 error:NULL];
}

static id propertyListOfData(NSData *data)
{
    if ([data length] == 0) {
        return nil;
    }
    return [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable
                                                      format:NULL error:NULL];
}

static void bindText(sqlite3_stmt *s, int i, NSString *text)
{
    if (text == nil) {
        sqlite3_bind_null(s, i);
        return;
    }
    const char *utf8 = [text UTF8String];
    sqlite3_bind_text(s, i, utf8, -1, SQLITE_TRANSIENT);
}

static void bindData(sqlite3_stmt *s, int i, NSData *data)
{
    if (data == nil) {
        sqlite3_bind_null(s, i);
        return;
    }
    sqlite3_bind_blob(s, i, [data bytes], (int)[data length], SQLITE_TRANSIENT);
}

static void bindDate(sqlite3_stmt *s, int i, NSDate *date)
{
    if (date == nil) {
        sqlite3_bind_null(s, i);
        return;
    }
    sqlite3_bind_double(s, i, [date timeIntervalSinceReferenceDate]);
}

// A value of a playlist or library row: text, a number, data or nothing
static void bindValue(sqlite3_stmt *s, int i, id value)
{
    if ([value isKindOfClass:[NSString class]]) {
        bindText(s, i, value);
    } else if ([value isKindOfClass:[NSData class]]) {
        bindData(s, i, value);
    } else if ([value isKindOfClass:[NSNumber class]]) {
        sqlite3_bind_int64(s, i, [value longLongValue]);
    } else {
        sqlite3_bind_null(s, i);
    }
}

static NSString *textAt(sqlite3_stmt *s, int i)
{
    const unsigned char *text = sqlite3_column_text(s, i);
    if (text == NULL) {
        return nil;
    }
    return [[NSString alloc] initWithBytes:text length:(NSUInteger)sqlite3_column_bytes(s, i)
                                  encoding:NSUTF8StringEncoding];
}

static NSData *dataAt(sqlite3_stmt *s, int i)
{
    const void *bytes = sqlite3_column_blob(s, i);
    if (bytes == NULL) {
        return nil;
    }
    return [NSData dataWithBytes:bytes length:(NSUInteger)sqlite3_column_bytes(s, i)];
}

static NSDate *dateAt(sqlite3_stmt *s, int i)
{
    if (sqlite3_column_type(s, i) == SQLITE_NULL) {
        return nil;
    }
    return [NSDate dateWithTimeIntervalSinceReferenceDate:sqlite3_column_double(s, i)];
}

// Binds the song's columns from index first on; returns the next index
static int bindTrack(sqlite3_stmt *s, SLTrack *t, int first)
{
    int i = first;
#define SL_BIND_TEXT(property, column) bindText(s, i++, t.property);
#define SL_BIND_INT(property, column) sqlite3_bind_int64(s, i++, (sqlite3_int64)t.property);
#define SL_BIND_DATE(property, column) bindDate(s, i++, t.property);
#define SL_BIND_FLAG(property, column) sqlite3_bind_int(s, i++, t.property ? 1 : 0);
#define SL_BIND_REAL(property, column) sqlite3_bind_double(s, i++, (double)t.property);
    SL_TRACK_COLUMNS(SL_BIND_TEXT, SL_BIND_INT, SL_BIND_DATE, SL_BIND_FLAG, SL_BIND_REAL)
#undef SL_BIND_TEXT
#undef SL_BIND_INT
#undef SL_BIND_DATE
#undef SL_BIND_FLAG
#undef SL_BIND_REAL
    bindData(s, i++, dataOfPropertyList(t.extraProperties));
    return i;
}

// The song of a row read with "row" first, then the song columns
static SLTrack *trackAtRow(sqlite3_stmt *s)
{
    SLTrack *t = [[SLTrack alloc] init];
    int i = 1;
#define SL_READ_TEXT(property, column) t.property = textAt(s, i++);
#define SL_READ_INT(property, column) t.property = sqlite3_column_int64(s, i++);
#define SL_READ_DATE(property, column) t.property = dateAt(s, i++);
#define SL_READ_FLAG(property, column) t.property = sqlite3_column_int(s, i++) != 0;
#define SL_READ_REAL(property, column) t.property = sqlite3_column_double(s, i++);
    SL_TRACK_COLUMNS(SL_READ_TEXT, SL_READ_INT, SL_READ_DATE, SL_READ_FLAG, SL_READ_REAL)
#undef SL_READ_TEXT
#undef SL_READ_INT
#undef SL_READ_DATE
#undef SL_READ_FLAG
#undef SL_READ_REAL
    NSDictionary *extra = propertyListOfData(dataAt(s, i));
    if ([extra isKindOfClass:[NSDictionary class]] && [extra count] > 0) {
        t.extraProperties = [extra mutableCopy];
    }
    t.storeRow = sqlite3_column_int64(s, 0);
    return t;
}

#pragma mark - Changes

// The tracker fills the changes in; others only read them
@interface SLLibraryChanges ()
{
@public
    NSMutableArray *_insertedTracks;
    NSMutableArray *_updatedTracks;
    NSMutableIndexSet *_deletedTrackRows;
    NSMutableArray *_playlists;
    NSMutableIndexSet *_deletedPlaylistRows;
    NSMutableDictionary *_libraryValues;
}
@property (nonatomic, assign) BOOL rewritesEverything;
@end

@implementation SLLibraryChanges

- (instancetype)init
{
    self = [super init];
    if (self) {
        _insertedTracks = [NSMutableArray array];
        _updatedTracks = [NSMutableArray array];
        _deletedTrackRows = [NSMutableIndexSet indexSet];
        _playlists = [NSMutableArray array];
        _deletedPlaylistRows = [NSMutableIndexSet indexSet];
        _libraryValues = [NSMutableDictionary dictionary];
    }
    return self;
}

- (BOOL)isEmpty
{
    return !_rewritesEverything && [_insertedTracks count] == 0 && [_updatedTracks count] == 0
        && [_deletedTrackRows count] == 0 && [_playlists count] == 0
        && [_deletedPlaylistRows count] == 0 && [_libraryValues count] == 0;
}

- (NSString *)description
{
    return [NSString stringWithFormat:@"<SLLibraryChanges +%lu ~%lu -%lu tracks, %lu/-%lu playlists, %lu values%@>",
            (unsigned long)[_insertedTracks count], (unsigned long)[_updatedTracks count],
            (unsigned long)[_deletedTrackRows count], (unsigned long)[_playlists count],
            (unsigned long)[_deletedPlaylistRows count], (unsigned long)[_libraryValues count],
            _rewritesEverything ? @", everything anew" : @""];
}

@end

#pragma mark - Database

@implementation SLLibraryDatabase
{
    sqlite3 *_db;
    int _lastWriteRowCount;
}

+ (instancetype)databaseAtPath:(NSString *)path error:(NSError **)error
{
    SLLibraryDatabase *db = [[self alloc] initWithPath:path];
    return [db open:error] ? db : nil;
}

- (instancetype)initWithPath:(NSString *)path
{
    self = [super init];
    if (self) {
        _path = [path copy];
        _droppedTrackRows = [NSIndexSet indexSet];
    }
    return self;
}

- (void)dealloc
{
    [self close];
}

- (void)close
{
    if (_db) {
        sqlite3_close(_db);
        _db = NULL;
    }
}

- (NSError *)errorWithReason:(NSString *)reason
{
    const char *message = _db ? sqlite3_errmsg(_db) : "";
    return databaseError([NSString stringWithFormat:@"%@ (%s)", reason, message]);
}

- (BOOL)execute:(NSString *)sql error:(NSError **)error
{
    char *message = NULL;
    if (sqlite3_exec(_db, [sql UTF8String], NULL, NULL, &message) != SQLITE_OK) {
        if (error) {
            *error = databaseError([NSString stringWithFormat:NSLocalizedString(@"The library database cannot be written: %s", nil),
                                    message ?: "unknown error"]);
        }
        sqlite3_free(message);
        return NO;
    }
    return YES;
}

- (sqlite3_stmt *)prepare:(NSString *)sql error:(NSError **)error
{
    sqlite3_stmt *s = NULL;
    if (sqlite3_prepare_v2(_db, [sql UTF8String], -1, &s, NULL) != SQLITE_OK) {
        if (error) {
            *error = [self errorWithReason:NSLocalizedString(@"The library database cannot be used", nil)];
        }
        return NULL;
    }
    return s;
}

- (long long)integerForQuery:(NSString *)sql
{
    sqlite3_stmt *s = [self prepare:sql error:NULL];
    long long value = 0;
    if (s && sqlite3_step(s) == SQLITE_ROW) {
        value = sqlite3_column_int64(s, 0);
    }
    sqlite3_finalize(s);
    return value;
}

- (int)userVersion
{
    return (int)[self integerForQuery:@"PRAGMA user_version"];
}

- (NSString *)schema
{
    NSMutableString *columns = [NSMutableString stringWithString:@"row INTEGER PRIMARY KEY"];
    int i;
    for (i = 0; i < kTrackColumnCount; i++) {
        [columns appendFormat:@", %s %s", kTrackColumns[i], kTrackColumnTypes[i]];
    }
    [columns appendString:@", extra BLOB"];
    return [NSString stringWithFormat:
        @"CREATE TABLE library (key TEXT PRIMARY KEY, value BLOB);"
        @"CREATE TABLE tracks (%@);"
        @"CREATE INDEX tracks_by_track_id ON tracks (track_id);"
        @"CREATE TABLE playlists (row INTEGER PRIMARY KEY, position INTEGER NOT NULL,"
        @" playlist_id INTEGER, persistent_id TEXT, name TEXT, folder INTEGER,"
        @" parent_persistent_id TEXT, smart_rules BLOB, foreign_smart INTEGER, extra BLOB);"
        @"CREATE TABLE playlist_items (playlist INTEGER NOT NULL, position INTEGER NOT NULL,"
        @" track_id INTEGER NOT NULL, PRIMARY KEY (playlist, position)) WITHOUT ROWID;"
        @"PRAGMA user_version = %d;", columns, SLLibraryDatabaseVersion];
}

- (BOOL)open:(NSError **)error
{
    [[NSFileManager defaultManager] createDirectoryAtPath:[_path stringByDeletingLastPathComponent]
                              withIntermediateDirectories:YES attributes:nil error:NULL];
    int flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX;
    if (sqlite3_open_v2([_path fileSystemRepresentation], &_db, flags, NULL) != SQLITE_OK) {
        if (error) {
            *error = [self errorWithReason:NSLocalizedString(@"The library database cannot be opened", nil)];
        }
        [self close];
        return NO;
    }
    sqlite3_busy_timeout(_db, 5000);
    // A file that is not a database fails here, on its first read
    int version = 0;
    sqlite3_stmt *s = [self prepare:@"PRAGMA user_version" error:error];
    if (s == NULL || sqlite3_step(s) != SQLITE_ROW) {
        if (s && error) {
            *error = [self errorWithReason:NSLocalizedString(@"The library database cannot be read", nil)];
        }
        sqlite3_finalize(s);
        [self close];
        return NO;
    }
    version = sqlite3_column_int(s, 0);
    sqlite3_finalize(s);
    if (version > SLLibraryDatabaseVersion) {
        if (error) {
            *error = databaseError(NSLocalizedString(@"The library database was made by a newer version of SoundLibrary.", nil));
        }
        [self close];
        return NO;
    }
    // WAL: a reader (the library file being written in the background)
    // never waits for a writer, and a commit is one append.  NORMAL
    // synchronizing is safe with WAL: a crash may lose the last commit,
    // never the database
    if (![self execute:@"PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL;" error:error]) {
        [self close];
        return NO;
    }
    if (version == 0) {
        NSString *sql = [NSString stringWithFormat:@"BEGIN IMMEDIATE; %@ COMMIT;", [self schema]];
        if (![self execute:sql error:error]) {
            [self execute:@"ROLLBACK" error:NULL];
            [self close];
            return NO;
        }
    }
    return YES;
}

- (NSArray *)tableNames
{
    NSMutableArray *names = [NSMutableArray array];
    sqlite3_stmt *s = [self prepare:@"SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name"
                              error:NULL];
    while (s && sqlite3_step(s) == SQLITE_ROW) {
        [names addObject:textAt(s, 0)];
    }
    sqlite3_finalize(s);
    return names;
}

- (long long)countOfTable:(NSString *)table
{
    return [self integerForQuery:[NSString stringWithFormat:@"SELECT count(*) FROM %@", table]];
}

- (long long)largestTrackRow
{
    return [self integerForQuery:@"SELECT max(row) FROM tracks"];
}

- (long long)largestPlaylistRow
{
    return [self integerForQuery:@"SELECT max(row) FROM playlists"];
}

- (int)lastWriteRowCount
{
    return _lastWriteRowCount;
}

- (BOOL)hasLibrary
{
    return [self integerForQuery:@"SELECT count(*) FROM library WHERE key = 'persistent_id'"] > 0;
}

#pragma mark Reading

- (SLLibrary *)readLibrary:(NSError **)error
{
    if (_db == NULL) {
        if (error) {
            *error = databaseError(NSLocalizedString(@"The library database is closed.", nil));
        }
        return nil;
    }
    // One read transaction: a consistent library even while another
    // connection writes
    if (![self execute:@"BEGIN" error:error]) {
        return nil;
    }
    SLLibrary *library = [self readLibraryInTransaction:error];
    [self execute:@"COMMIT" error:NULL];
    return library;
}

- (SLLibrary *)readLibraryInTransaction:(NSError **)error
{
    SLLibrary *library = [[SLLibrary alloc] init];
    [library beginChanges];
    sqlite3_stmt *s = [self prepare:@"SELECT key, value FROM library" error:error];
    if (s == NULL) {
        return nil;
    }
    while (sqlite3_step(s) == SQLITE_ROW) {
        NSString *key = textAt(s, 0);
        // As reading the library file: a value that is not there leaves
        // the new library's own
        if ([key isEqual:kLibraryPersistentIDKey] && textAt(s, 1)) {
            library.libraryPersistentID = textAt(s, 1);
        } else if ([key isEqual:kMusicFolderKey] && textAt(s, 1)) {
            library.musicFolder = textAt(s, 1);
        } else if ([key isEqual:kLibraryExtraKey]) {
            NSDictionary *extra = propertyListOfData(dataAt(s, 1));
            if ([extra isKindOfClass:[NSDictionary class]]) {
                library.extraProperties = [extra mutableCopy];
            }
        } else if ([key isEqual:kPreservedPlaylistsKey]) {
            NSArray *preserved = propertyListOfData(dataAt(s, 1));
            if ([preserved isKindOfClass:[NSArray class]]) {
                library.preservedPlaylists = [preserved mutableCopy];
            }
        }
    }
    sqlite3_finalize(s);

    NSMutableString *columns = [NSMutableString stringWithString:@"row"];
    int i;
    for (i = 0; i < kTrackColumnCount; i++) {
        [columns appendFormat:@", %s", kTrackColumns[i]];
    }
    // In Track ID order, as reading the library file gives them
    s = [self prepare:[NSString stringWithFormat:@"SELECT %@, extra FROM tracks ORDER BY track_id, row",
                       columns] error:error];
    if (s == NULL) {
        return nil;
    }
    NSMutableIndexSet *dropped = [NSMutableIndexSet indexSet];
    while (sqlite3_step(s) == SQLITE_ROW) {
        SLTrack *t = trackAtRow(s);
        if ([library addTrack:t] != t) {
            [dropped addIndex:(NSUInteger)t.storeRow];
        }
    }
    sqlite3_finalize(s);
    _droppedTrackRows = dropped;

    NSMutableDictionary *items = [NSMutableDictionary dictionary];
    s = [self prepare:@"SELECT playlist, track_id FROM playlist_items ORDER BY playlist, position"
                error:error];
    if (s == NULL) {
        return nil;
    }
    while (sqlite3_step(s) == SQLITE_ROW) {
        NSNumber *row = @(sqlite3_column_int64(s, 0));
        NSMutableArray *ids = items[row];
        if (ids == nil) {
            ids = [NSMutableArray array];
            items[row] = ids;
        }
        NSInteger trackID = (NSInteger)sqlite3_column_int64(s, 1);
        // As reading the library file: songs no longer there are left out
        if ([library trackWithID:trackID]) {
            [ids addObject:@(trackID)];
        }
    }
    sqlite3_finalize(s);

    s = [self prepare:@"SELECT row, playlist_id, persistent_id, name, folder, parent_persistent_id,"
                      @" smart_rules, foreign_smart, extra FROM playlists ORDER BY position, row"
                error:error];
    if (s == NULL) {
        return nil;
    }
    while (sqlite3_step(s) == SQLITE_ROW) {
        SLPlaylist *p = [[SLPlaylist alloc] init];
        p.storeRow = sqlite3_column_int64(s, 0);
        p.playlistID = (NSInteger)sqlite3_column_int64(s, 1);
        p.persistentID = textAt(s, 2);
        p.name = textAt(s, 3);
        p.folder = sqlite3_column_int(s, 4) != 0;
        p.parentPersistentID = textAt(s, 5);
        p.smartRules = [SLSmartRules rulesWithPropertyList:propertyListOfData(dataAt(s, 6))];
        p.foreignSmart = sqlite3_column_int(s, 7) != 0;
        NSDictionary *extra = propertyListOfData(dataAt(s, 8));
        if ([extra isKindOfClass:[NSDictionary class]]) {
            p.extraProperties = [extra mutableCopy];
        }
        NSMutableArray *ids = items[@(p.storeRow)];
        if (ids && !p.folder) {
            p.trackIDs = ids;
        }
        [library addPlaylist:p];
    }
    sqlite3_finalize(s);
    // Ends the batch: the live smart playlists are worked out, as after
    // reading the library file
    [library endChanges];
    return library;
}

#pragma mark Writing

- (BOOL)step:(sqlite3_stmt *)s error:(NSError **)error
{
    int result = sqlite3_step(s);
    sqlite3_reset(s);
    sqlite3_clear_bindings(s);
    if (result != SQLITE_DONE) {
        if (error) {
            *error = [self errorWithReason:NSLocalizedString(@"The library database cannot be written", nil)];
        }
        return NO;
    }
    _lastWriteRowCount += sqlite3_changes(_db);
    return YES;
}

- (NSString *)trackInsertStatement
{
    NSMutableString *names = [NSMutableString stringWithString:@"row"];
    NSMutableString *marks = [NSMutableString stringWithString:@"?"];
    int i;
    for (i = 0; i < kTrackColumnCount; i++) {
        [names appendFormat:@", %s", kTrackColumns[i]];
        [marks appendString:@", ?"];
    }
    return [NSString stringWithFormat:@"INSERT OR REPLACE INTO tracks (%@, extra) VALUES (%@, ?)", names, marks];
}

- (NSString *)trackUpdateStatement
{
    NSMutableString *sets = [NSMutableString string];
    int i;
    for (i = 0; i < kTrackColumnCount; i++) {
        [sets appendFormat:@"%s = ?, ", kTrackColumns[i]];
    }
    return [NSString stringWithFormat:@"UPDATE tracks SET %@extra = ? WHERE row = ?", sets];
}

- (NSString *)playlistInsertStatement
{
    NSMutableString *names = [NSMutableString stringWithString:@"row"];
    NSMutableString *marks = [NSMutableString stringWithString:@"?"];
    int i;
    for (i = 0; i < kPlaylistColumnCount; i++) {
        [names appendFormat:@", %@", kPlaylistColumns[i]];
        [marks appendString:@", ?"];
    }
    return [NSString stringWithFormat:@"INSERT OR REPLACE INTO playlists (%@) VALUES (%@)", names, marks];
}

- (BOOL)writeChanges:(SLLibraryChanges *)changes error:(NSError **)error
{
    _lastWriteRowCount = 0;
    if ([changes isEmpty]) {
        return YES;
    }
    if (_db == NULL) {
        if (error) {
            *error = databaseError(NSLocalizedString(@"The library database is closed.", nil));
        }
        return NO;
    }
    if (![self execute:@"BEGIN IMMEDIATE" error:error]) {
        return NO;
    }
    if ([self writeChangesInTransaction:changes error:error]
        && [self execute:@"COMMIT" error:error]) {
        return YES;
    }
    [self execute:@"ROLLBACK" error:NULL];
    return NO;
}

- (BOOL)writeChangesInTransaction:(SLLibraryChanges *)changes error:(NSError **)error
{
    if (changes.rewritesEverything
        && ![self execute:@"DELETE FROM library; DELETE FROM tracks; DELETE FROM playlists;"
                          @" DELETE FROM playlist_items;" error:error]) {
        return NO;
    }
    BOOL ok = YES;
    sqlite3_stmt *s = NULL;

    if ([changes.libraryValues count] > 0) {
        s = [self prepare:@"INSERT OR REPLACE INTO library (key, value) VALUES (?, ?)" error:error];
        for (NSString *key in changes.libraryValues) {
            if (!ok || s == NULL) {
                break;
            }
            bindText(s, 1, key);
            bindValue(s, 2, changes.libraryValues[key]);
            ok = [self step:s error:error];
        }
        ok = ok && s != NULL;
        sqlite3_finalize(s);
    }

    if (ok && [changes.deletedTrackRows count] > 0) {
        s = [self prepare:@"DELETE FROM tracks WHERE row = ?" error:error];
        ok = s != NULL;
        NSUInteger row = [changes.deletedTrackRows firstIndex];
        while (ok && row != NSNotFound) {
            sqlite3_bind_int64(s, 1, (sqlite3_int64)row);
            ok = [self step:s error:error];
            row = [changes.deletedTrackRows indexGreaterThanIndex:row];
        }
        sqlite3_finalize(s);
    }

    if (ok && [changes.insertedTracks count] > 0) {
        s = [self prepare:[self trackInsertStatement] error:error];
        ok = s != NULL;
        for (SLTrack *t in changes.insertedTracks) {
            if (!ok) {
                break;
            }
            sqlite3_bind_int64(s, 1, t.storeRow);
            bindTrack(s, t, 2);
            ok = [self step:s error:error];
        }
        sqlite3_finalize(s);
    }

    if (ok && [changes.updatedTracks count] > 0) {
        s = [self prepare:[self trackUpdateStatement] error:error];
        ok = s != NULL;
        for (SLTrack *t in changes.updatedTracks) {
            if (!ok) {
                break;
            }
            int next = bindTrack(s, t, 1);
            sqlite3_bind_int64(s, next, t.storeRow);
            ok = [self step:s error:error];
        }
        sqlite3_finalize(s);
    }

    if (ok && [changes.deletedPlaylistRows count] > 0) {
        s = [self prepare:@"DELETE FROM playlists WHERE row = ?" error:error];
        sqlite3_stmt *items = [self prepare:@"DELETE FROM playlist_items WHERE playlist = ?" error:error];
        ok = s != NULL && items != NULL;
        NSUInteger row = [changes.deletedPlaylistRows firstIndex];
        while (ok && row != NSNotFound) {
            sqlite3_bind_int64(s, 1, (sqlite3_int64)row);
            sqlite3_bind_int64(items, 1, (sqlite3_int64)row);
            ok = [self step:s error:error] && [self step:items error:error];
            row = [changes.deletedPlaylistRows indexGreaterThanIndex:row];
        }
        sqlite3_finalize(s);
        sqlite3_finalize(items);
    }

    if (ok && [changes.playlists count] > 0) {
        s = [self prepare:[self playlistInsertStatement] error:error];
        sqlite3_stmt *clear = [self prepare:@"DELETE FROM playlist_items WHERE playlist = ?" error:error];
        sqlite3_stmt *add = [self prepare:@"INSERT INTO playlist_items (playlist, position, track_id)"
                                          @" VALUES (?, ?, ?)" error:error];
        ok = s != NULL && clear != NULL && add != NULL;
        for (NSDictionary *p in changes.playlists) {
            if (!ok) {
                break;
            }
            long long row = [p[@"row"] longLongValue];
            sqlite3_bind_int64(s, 1, row);
            int i;
            for (i = 0; i < kPlaylistColumnCount; i++) {
                bindValue(s, i + 2, p[kPlaylistColumns[i]]);
            }
            ok = [self step:s error:error];
            NSArray *ids = p[@"items"];
            if (!ok || ids == nil) {
                continue;
            }
            sqlite3_bind_int64(clear, 1, row);
            ok = [self step:clear error:error];
            NSUInteger position = 0;
            for (NSNumber *trackID in ids) {
                if (!ok) {
                    break;
                }
                sqlite3_bind_int64(add, 1, row);
                sqlite3_bind_int64(add, 2, (sqlite3_int64)position++);
                sqlite3_bind_int64(add, 3, [trackID longLongValue]);
                ok = [self step:add error:error];
            }
        }
        sqlite3_finalize(s);
        sqlite3_finalize(clear);
        sqlite3_finalize(add);
    }
    return ok;
}

@end

#pragma mark - Change tracker

@implementation SLLibraryChangeTracker
{
    NSMutableIndexSet *_storedTrackRows;
    long long _nextTrackRow;
    // Playlist row -> @[its column values, its songs] as last written
    NSMutableDictionary *_storedPlaylists;
    long long _nextPlaylistRow;
    NSMutableDictionary *_storedValues;
    BOOL _rewrite;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _storedTrackRows = [NSMutableIndexSet indexSet];
        _storedPlaylists = [NSMutableDictionary dictionary];
        _storedValues = [NSMutableDictionary dictionary];
        _nextTrackRow = 1;
        _nextPlaylistRow = 1;
        _rewrite = YES;
    }
    return self;
}

- (instancetype)initWithStoredLibrary:(SLLibrary *)library database:(SLLibraryDatabase *)database
{
    self = [self init];
    if (self) {
        _rewrite = NO;
        _nextTrackRow = MAX([database largestTrackRow] + 1, 1);
        _nextPlaylistRow = MAX([database largestPlaylistRow] + 1, 1);
        for (SLTrack *t in [library tracks]) {
            [_storedTrackRows addIndex:(NSUInteger)t.storeRow];
            t.storedRevision = t.revision;
        }
        // Rows the reading could not use go with the first changes
        [_storedTrackRows addIndexes:database.droppedTrackRows];
        NSArray *playlists = [library playlists];
        [playlists enumerateObjectsUsingBlock:^(SLPlaylist *p, NSUInteger i, BOOL *stop) {
            self->_storedPlaylists[@(p.storeRow)] = @[[self valuesOfPlaylist:p position:i],
                                                      [self itemsOfPlaylist:p]];
        }];
        [_storedValues setDictionary:[self valuesOfLibrary:library]];
    }
    return self;
}

- (void)forgetStoredState
{
    _rewrite = YES;
}

- (NSDictionary *)valuesOfLibrary:(SLLibrary *)library
{
    return @{kLibraryPersistentIDKey: library.libraryPersistentID ?: (id)[NSNull null],
             kMusicFolderKey: library.musicFolder ?: (id)[NSNull null],
             kLibraryExtraKey: [library.extraProperties copy] ?: @{},
             kPreservedPlaylistsKey: [library.preservedPlaylists copy] ?: @[]};
}

// The columns as compared: property lists, serialized only when written
- (NSDictionary *)valuesOfPlaylist:(SLPlaylist *)p position:(NSUInteger)position
{
    return @{@"position": @(position),
             @"playlist_id": @(p.playlistID),
             @"persistent_id": p.persistentID ?: (id)[NSNull null],
             @"name": p.name ?: (id)[NSNull null],
             @"folder": @(p.folder ? 1 : 0),
             @"parent_persistent_id": p.parentPersistentID ?: (id)[NSNull null],
             @"smart_rules": [p.smartRules propertyList] ?: (id)[NSNull null],
             @"foreign_smart": @(p.foreignSmart ? 1 : 0),
             @"extra": [p.extraProperties copy] ?: @{}};
}

// A live smart playlist is worked out when the library is read: its
// songs, which change with every play, are not written
- (NSArray *)itemsOfPlaylist:(SLPlaylist *)p
{
    if (p.folder || p.smartRules.liveUpdating) {
        return @[];
    }
    return [p.trackIDs copy] ?: @[];
}

- (NSMutableDictionary *)rowOfPlaylistValues:(NSDictionary *)values row:(long long)row
{
    NSMutableDictionary *d = [values mutableCopy];
    d[@"row"] = @(row);
    d[@"smart_rules"] = dataOfPropertyList(values[@"smart_rules"]) ?: (id)[NSNull null];
    d[@"extra"] = dataOfPropertyList(values[@"extra"]) ?: (id)[NSNull null];
    return d;
}

- (SLTrack *)snapshotOfTrack:(SLTrack *)t row:(long long)row
{
    SLTrack *copy = [t copy];
    copy.storeRow = row;
    return copy;
}

- (SLLibraryChanges *)takeChangesOfLibrary:(SLLibrary *)library
{
    SLLibraryChanges *changes = [[SLLibraryChanges alloc] init];
    if (_rewrite) {
        // Everything gets a row anew; nothing is assumed written
        _rewrite = NO;
        changes.rewritesEverything = YES;
        [_storedTrackRows removeAllIndexes];
        [_storedPlaylists removeAllObjects];
        [_storedValues removeAllObjects];
        for (SLTrack *t in [library tracks]) {
            t.storeRow = 0;
        }
        for (SLPlaylist *p in [library playlists]) {
            p.storeRow = 0;
        }
    }

    // Rows are never given twice (a copy of a song has none), so when
    // as many songs as stored rows are found, none was removed, and the
    // rows seen need not be collected: the common case, a play, stays
    // a single pass
    NSArray *tracks = [library tracks];
    for (SLTrack *t in tracks) {
        if (t.storeRow <= 0 || ![_storedTrackRows containsIndex:(NSUInteger)t.storeRow]) {
            // New, or back (undo) after its row was deleted
            t.storeRow = _nextTrackRow++;
            [changes->_insertedTracks addObject:[self snapshotOfTrack:t row:t.storeRow]];
            [_storedTrackRows addIndex:(NSUInteger)t.storeRow];
            t.storedRevision = t.revision;
        } else if (t.revision != t.storedRevision) {
            [changes->_updatedTracks addObject:[self snapshotOfTrack:t row:t.storeRow]];
            t.storedRevision = t.revision;
        }
    }
    if ([_storedTrackRows count] != [tracks count]) {
        NSMutableIndexSet *gone = [_storedTrackRows mutableCopy];
        for (SLTrack *t in tracks) {
            [gone removeIndex:(NSUInteger)t.storeRow];
        }
        [changes->_deletedTrackRows addIndexes:gone];
        [_storedTrackRows removeIndexes:gone];
    }

    NSMutableSet *seenPlaylists = [NSMutableSet set];
    NSArray *playlists = [library playlists];
    NSUInteger position = 0;
    for (SLPlaylist *p in playlists) {
        NSDictionary *values = [self valuesOfPlaylist:p position:position++];
        NSArray *items = [self itemsOfPlaylist:p];
        NSArray *stored = p.storeRow > 0 ? _storedPlaylists[@(p.storeRow)] : nil;
        if (stored == nil || [seenPlaylists containsObject:@(p.storeRow)]) {
            p.storeRow = _nextPlaylistRow++;
            NSMutableDictionary *row = [self rowOfPlaylistValues:values row:p.storeRow];
            row[@"items"] = items;
            [changes->_playlists addObject:row];
        } else {
            BOOL valuesChanged = ![stored[0] isEqual:values];
            BOOL itemsChanged = ![stored[1] isEqualToArray:items];
            if (valuesChanged || itemsChanged) {
                NSMutableDictionary *row = [self rowOfPlaylistValues:values row:p.storeRow];
                if (itemsChanged) {
                    row[@"items"] = items;
                }
                [changes->_playlists addObject:row];
            }
        }
        _storedPlaylists[@(p.storeRow)] = @[values, items];
        [seenPlaylists addObject:@(p.storeRow)];
    }
    for (NSNumber *row in [_storedPlaylists allKeys]) {
        if (![seenPlaylists containsObject:row]) {
            [changes->_deletedPlaylistRows addIndex:[row unsignedIntegerValue]];
            [_storedPlaylists removeObjectForKey:row];
        }
    }

    NSDictionary *values = [self valuesOfLibrary:library];
    for (NSString *key in values) {
        id value = values[key];
        if ([value isEqual:_storedValues[key]]) {
            continue;
        }
        _storedValues[key] = value;
        if ([value isKindOfClass:[NSDictionary class]] || [value isKindOfClass:[NSArray class]]) {
            changes->_libraryValues[key] = dataOfPropertyList(value) ?: (id)[NSNull null];
        } else {
            changes->_libraryValues[key] = value;
        }
    }
    return changes;
}

@end
