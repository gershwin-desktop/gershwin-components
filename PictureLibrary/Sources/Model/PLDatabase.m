/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLDatabase.h"
#import "PLLibrary.h"
#import "PLPhoto.h"
#import "PLEdits.h"
#import "PLSmartRules.h"
#include <sqlite3.h>

/*
 * Versions:
 *  1  photos (keywords as one comma separated text), events, albums,
 *     their photos and the library's values
 *  2  keywords in a table of their own, linked to the photos, so a
 *     keyword can be found and renamed without reading every photo
 */
const int PLDatabaseVersion = 2;

static NSString *const kErrorDomain = @"PictureLibrary";

static NSString *const kFirstSchema =
    @"CREATE TABLE photos ("
    @" photo_id INTEGER PRIMARY KEY, path TEXT NOT NULL, referenced INTEGER NOT NULL DEFAULT 0,"
    @" original_name TEXT, title TEXT, description TEXT, keywords TEXT,"
    @" rating INTEGER NOT NULL DEFAULT 0, date_taken REAL, date_imported REAL,"
    @" import_id INTEGER, event_id INTEGER, width INTEGER, height INTEGER, file_size INTEGER,"
    @" format TEXT, orientation INTEGER, camera_make TEXT, camera_model TEXT, exposure TEXT,"
    @" edits BLOB, edit_revision INTEGER NOT NULL DEFAULT 0,"
    @" trashed INTEGER NOT NULL DEFAULT 0, trashed_date REAL);"
    @"CREATE INDEX photos_event ON photos(event_id);"
    @"CREATE TABLE events (event_id INTEGER PRIMARY KEY, name TEXT, import_id INTEGER,"
    @" key_photo_id INTEGER);"
    @"CREATE TABLE albums (album_id INTEGER PRIMARY KEY, name TEXT, kind INTEGER NOT NULL DEFAULT 0,"
    @" parent_id INTEGER NOT NULL DEFAULT 0, position INTEGER NOT NULL DEFAULT 0, rules BLOB);"
    @"CREATE TABLE album_photos (album_id INTEGER NOT NULL, position INTEGER NOT NULL,"
    @" photo_id INTEGER NOT NULL, PRIMARY KEY (album_id, position));"
    @"CREATE INDEX album_photos_photo ON album_photos(photo_id);"
    @"CREATE TABLE library (key TEXT PRIMARY KEY, value);";

static NSString *const kKeywordTables =
    @"CREATE TABLE keywords (keyword_id INTEGER PRIMARY KEY,"
    @" name TEXT NOT NULL UNIQUE COLLATE NOCASE);"
    @"CREATE TABLE photo_keywords (photo_id INTEGER NOT NULL, keyword_id INTEGER NOT NULL,"
    @" PRIMARY KEY (photo_id, keyword_id));"
    @"CREATE INDEX photo_keywords_keyword ON photo_keywords(keyword_id);";

// The photo columns written and read, in binding order.  "keywords"
// of the first version is not among them: it stays empty from version 2.
static NSString *const kPhotoColumns[] = {
    @"photo_id", @"path", @"referenced", @"original_name", @"title", @"description", @"rating",
    @"date_taken", @"date_imported", @"import_id", @"event_id", @"width", @"height", @"file_size",
    @"format", @"orientation", @"camera_make", @"camera_model", @"exposure", @"edits", @"edit_revision",
    @"trashed", @"trashed_date"
};
static const int kPhotoColumnCount = (int)(sizeof(kPhotoColumns) / sizeof(kPhotoColumns[0]));

static NSError *databaseError(NSString *reason)
{
    return [NSError errorWithDomain:kErrorDomain code:1 userInfo:@{NSLocalizedDescriptionKey: reason}];
}

#pragma mark - Values

static NSData *dataOfPropertyList(id plist)
{
    if (plist == nil) {
        return nil;
    }
    // Binary: smaller and quicker to read than XML
    return [NSPropertyListSerialization dataWithPropertyList:plist format:NSPropertyListBinaryFormat_v1_0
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
    } else {
        sqlite3_bind_text(s, i, [text UTF8String], -1, SQLITE_TRANSIENT);
    }
}

static void bindData(sqlite3_stmt *s, int i, NSData *data)
{
    if (data == nil) {
        sqlite3_bind_null(s, i);
    } else {
        sqlite3_bind_blob(s, i, [data bytes], (int)[data length], SQLITE_TRANSIENT);
    }
}

static void bindDate(sqlite3_stmt *s, int i, NSDate *date)
{
    if (date == nil) {
        sqlite3_bind_null(s, i);
    } else {
        sqlite3_bind_double(s, i, [date timeIntervalSinceReferenceDate]);
    }
}

static void bindValue(sqlite3_stmt *s, int i, id value)
{
    if ([value isKindOfClass:[NSString class]]) {
        bindText(s, i, value);
    } else if ([value isKindOfClass:[NSNumber class]]) {
        sqlite3_bind_int64(s, i, [value longLongValue]);
    } else {
        sqlite3_bind_null(s, i);
    }
}

static NSString *textAt(sqlite3_stmt *s, int i)
{
    const unsigned char *t = sqlite3_column_text(s, i);
    if (t == NULL) {
        return nil;
    }
    return [[NSString alloc] initWithBytes:t length:(NSUInteger)sqlite3_column_bytes(s, i)
                                  encoding:NSUTF8StringEncoding];
}

static NSData *dataAt(sqlite3_stmt *s, int i)
{
    const void *b = sqlite3_column_blob(s, i);
    if (b == NULL) {
        return nil;
    }
    return [NSData dataWithBytes:b length:(NSUInteger)sqlite3_column_bytes(s, i)];
}

static NSDate *dateAt(sqlite3_stmt *s, int i)
{
    if (sqlite3_column_type(s, i) == SQLITE_NULL) {
        return nil;
    }
    return [NSDate dateWithTimeIntervalSinceReferenceDate:sqlite3_column_double(s, i)];
}

static id valueAt(sqlite3_stmt *s, int i)
{
    switch (sqlite3_column_type(s, i)) {
    case SQLITE_INTEGER:
        return @(sqlite3_column_int64(s, i));
    case SQLITE_FLOAT:
        return @(sqlite3_column_double(s, i));
    case SQLITE_TEXT:
        return textAt(s, i);
    default:
        return nil;
    }
}

@implementation PLDatabase
{
    sqlite3 *_db;
    NSMutableDictionary *_statements;
    int _writeCount;
}

+ (NSString *)firstSchema
{
    return kFirstSchema;
}

+ (instancetype)databaseAtPath:(NSString *)path error:(NSError **)error
{
    PLDatabase *d = [[self alloc] init];
    if (![d openAtPath:path error:error]) {
        return nil;
    }
    return d;
}

- (void)dealloc
{
    [self close];
}

- (void)close
{
    for (NSValue *v in [_statements objectEnumerator]) {
        sqlite3_finalize([v pointerValue]);
    }
    [_statements removeAllObjects];
    if (_db) {
        sqlite3_close(_db);
        _db = NULL;
    }
}

- (NSError *)lastError:(NSString *)what
{
    const char *m = _db ? sqlite3_errmsg(_db) : "no database";
    return databaseError([NSString stringWithFormat:@"%@: %s", what, m]);
}

- (BOOL)execute:(NSString *)sql error:(NSError **)error
{
    char *message = NULL;
    if (sqlite3_exec(_db, [sql UTF8String], NULL, NULL, &message) != SQLITE_OK) {
        if (error) {
            *error = databaseError([NSString stringWithFormat:NSLocalizedString(@"The library could not be written: %s", nil),
                                                              message ? message : "unknown error"]);
        }
        sqlite3_free(message);
        return NO;
    }
    return YES;
}

/// A prepared statement, kept for the next use; reset and unbound.
- (sqlite3_stmt *)statement:(NSString *)sql error:(NSError **)error
{
    sqlite3_stmt *s = [_statements[sql] pointerValue];
    if (s) {
        sqlite3_reset(s);
        sqlite3_clear_bindings(s);
        return s;
    }
    if (sqlite3_prepare_v2(_db, [sql UTF8String], -1, &s, NULL) != SQLITE_OK) {
        if (error) {
            *error = [self lastError:NSLocalizedString(@"The library could not be read", nil)];
        }
        return NULL;
    }
    _statements[sql] = [NSValue valueWithPointer:s];
    return s;
}

/// Runs a statement that changes rows; counts it.
- (BOOL)step:(sqlite3_stmt *)s error:(NSError **)error
{
    int rc = sqlite3_step(s);
    sqlite3_reset(s);
    if (rc != SQLITE_DONE && rc != SQLITE_ROW) {
        if (error) {
            *error = [self lastError:NSLocalizedString(@"The library could not be written", nil)];
        }
        return NO;
    }
    _writeCount++;
    return YES;
}

- (long long)integerForQuery:(NSString *)sql
{
    sqlite3_stmt *s = [self statement:sql error:NULL];
    long long v = 0;
    if (s && sqlite3_step(s) == SQLITE_ROW) {
        v = sqlite3_column_int64(s, 0);
    }
    if (s) {
        sqlite3_reset(s);
    }
    return v;
}

- (int)userVersion
{
    return (int)[self integerForQuery:@"PRAGMA user_version"];
}

- (NSString *)journalMode
{
    sqlite3_stmt *s = [self statement:@"PRAGMA journal_mode" error:NULL];
    NSString *mode = nil;
    if (s && sqlite3_step(s) == SQLITE_ROW) {
        mode = textAt(s, 0);
    }
    sqlite3_reset(s);
    return mode;
}

- (NSArray *)tableNames
{
    NSMutableArray *names = [NSMutableArray array];
    sqlite3_stmt *s = [self statement:@"SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name"
                                error:NULL];
    while (s && sqlite3_step(s) == SQLITE_ROW) {
        [names addObject:textAt(s, 0)];
    }
    sqlite3_reset(s);
    return names;
}

- (long long)countOfTable:(NSString *)table
{
    return [self integerForQuery:[NSString stringWithFormat:@"SELECT count(*) FROM \"%@\"", table]];
}

- (int)lastWriteStatementCount
{
    return _writeCount;
}

#pragma mark - Opening and migrating

- (BOOL)openAtPath:(NSString *)path error:(NSError **)error
{
    _path = [path copy];
    _statements = [NSMutableDictionary dictionary];
    [[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                              withIntermediateDirectories:YES attributes:nil error:NULL];
    if (sqlite3_open_v2([path fileSystemRepresentation], &_db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE,
                        NULL) != SQLITE_OK) {
        if (error) {
            *error = [self lastError:[NSString stringWithFormat:NSLocalizedString(@"The library at %@ could not be opened", nil), path]];
        }
        [self close];
        return NO;
    }
    // Another program (or a second copy of this one) holding the file
    // makes this wait a little rather than fail at once
    sqlite3_busy_timeout(_db, 5000);
    int version = [self userVersion];
    if (version > PLDatabaseVersion) {
        if (error) {
            *error = databaseError(NSLocalizedString(@"The library was made by a newer version of PictureLibrary.", nil));
        }
        [self close];
        return NO;
    }
    // The log lets the window read while a change is written; NORMAL is
    // safe with it and does not wait for the disk after every change
    if (![self execute:@"PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL;" error:error]) {
        [self close];
        return NO;
    }
    while (version < PLDatabaseVersion) {
        version++;
        if (![self migrateToVersion:version error:error]) {
            [self close];
            return NO;
        }
    }
    return YES;
}

/// One step, in a transaction of its own: a library left between two
/// versions starts again from the last one it reached.
- (BOOL)migrateToVersion:(int)version error:(NSError **)error
{
    if (![self execute:@"BEGIN IMMEDIATE" error:error]) {
        return NO;
    }
    BOOL ok = NO;
    switch (version) {
    case 1:
        ok = [self execute:kFirstSchema error:error];
        break;
    case 2:
        ok = [self execute:kKeywordTables error:error] && [self moveKeywordsIntoTable:error];
        break;
    default:
        break;
    }
    NSString *set = [NSString stringWithFormat:@"PRAGMA user_version = %d", version];
    if (ok && [self execute:set error:error] && [self execute:@"COMMIT" error:error]) {
        return YES;
    }
    [self execute:@"ROLLBACK" error:NULL];
    return NO;
}

- (BOOL)moveKeywordsIntoTable:(NSError **)error
{
    sqlite3_stmt *s = [self statement:@"SELECT photo_id, keywords FROM photos WHERE keywords IS NOT NULL"
                                error:error];
    if (s == NULL) {
        return NO;
    }
    NSMutableDictionary *lists = [NSMutableDictionary dictionary];
    while (sqlite3_step(s) == SQLITE_ROW) {
        NSString *text = textAt(s, 1);
        lists[@(sqlite3_column_int64(s, 0))] = [text componentsSeparatedByString:@","];
    }
    sqlite3_reset(s);
    for (NSNumber *photoID in lists) {
        PLPhoto *p = [[PLPhoto alloc] init];
        // The photo cleans the list up: trimmed, each once
        p.keywords = lists[photoID];
        if (![self writeKeywords:p.keywords ofPhoto:[photoID longLongValue] error:error]) {
            return NO;
        }
    }
    return [self execute:@"UPDATE photos SET keywords = NULL" error:error];
}

#pragma mark - Reading

- (PLPhoto *)photoFromRow:(sqlite3_stmt *)s
{
    PLPhoto *p = [[PLPhoto alloc] init];
    int i = 0;
    p.photoID = sqlite3_column_int64(s, i++);
    p.path = textAt(s, i++);
    p.referenced = sqlite3_column_int(s, i++) != 0;
    p.originalName = textAt(s, i++);
    p.title = textAt(s, i++);
    p.photoDescription = textAt(s, i++);
    p.rating = sqlite3_column_int(s, i++);
    p.dateTaken = dateAt(s, i++);
    p.dateImported = dateAt(s, i++);
    p.importID = sqlite3_column_int64(s, i++);
    p.eventID = sqlite3_column_int64(s, i++);
    p.width = sqlite3_column_int(s, i++);
    p.height = sqlite3_column_int(s, i++);
    p.fileSize = sqlite3_column_int64(s, i++);
    p.format = textAt(s, i++);
    p.orientation = sqlite3_column_int(s, i++) ?: 1;
    p.cameraMake = textAt(s, i++);
    p.cameraModel = textAt(s, i++);
    p.exposure = textAt(s, i++);
    p.edits = [PLEdits editsWithPropertyList:propertyListOfData(dataAt(s, i++))];
    p.editRevision = sqlite3_column_int(s, i++);
    p.trashed = sqlite3_column_int(s, i++) != 0;
    p.trashedDate = dateAt(s, i++);
    return p;
}

- (PLLibrary *)readLibrary:(NSError **)error
{
    NSMutableArray *columns = [NSMutableArray array];
    int i;
    for (i = 0; i < kPhotoColumnCount; i++) {
        [columns addObject:kPhotoColumns[i]];
    }
    NSString *sql = [NSString stringWithFormat:@"SELECT %@ FROM photos", [columns componentsJoinedByString:@", "]];
    sqlite3_stmt *s = [self statement:sql error:error];
    if (s == NULL) {
        return nil;
    }
    NSMutableDictionary *photos = [NSMutableDictionary dictionary];
    while (sqlite3_step(s) == SQLITE_ROW) {
        PLPhoto *p = [self photoFromRow:s];
        photos[@(p.photoID)] = p;
    }
    sqlite3_reset(s);

    s = [self statement:@"SELECT pk.photo_id, k.name FROM photo_keywords pk"
                        @" JOIN keywords k ON k.keyword_id = pk.keyword_id" error:error];
    if (s == NULL) {
        return nil;
    }
    NSMutableDictionary *keywords = [NSMutableDictionary dictionary];
    while (sqlite3_step(s) == SQLITE_ROW) {
        NSNumber *photoID = @(sqlite3_column_int64(s, 0));
        NSMutableArray *list = keywords[photoID];
        if (list == nil) {
            list = [NSMutableArray array];
            keywords[photoID] = list;
        }
        [list addObject:textAt(s, 1) ?: @""];
    }
    sqlite3_reset(s);
    for (NSNumber *photoID in keywords) {
        [photos[photoID] setKeywords:keywords[photoID]];
    }

    NSMutableArray *events = [NSMutableArray array];
    s = [self statement:@"SELECT event_id, name, import_id, key_photo_id FROM events" error:error];
    if (s == NULL) {
        return nil;
    }
    while (sqlite3_step(s) == SQLITE_ROW) {
        PLEvent *e = [[PLEvent alloc] init];
        e.eventID = sqlite3_column_int64(s, 0);
        e.name = textAt(s, 1);
        e.importID = sqlite3_column_int64(s, 2);
        e.keyPhotoID = sqlite3_column_int64(s, 3);
        [events addObject:e];
    }
    sqlite3_reset(s);

    NSMutableDictionary *albums = [NSMutableDictionary dictionary];
    s = [self statement:@"SELECT album_id, name, kind, parent_id, position, rules FROM albums" error:error];
    if (s == NULL) {
        return nil;
    }
    while (sqlite3_step(s) == SQLITE_ROW) {
        PLAlbum *a = [[PLAlbum alloc] init];
        a.albumID = sqlite3_column_int64(s, 0);
        a.name = textAt(s, 1);
        a.kind = sqlite3_column_int(s, 2);
        a.parentID = sqlite3_column_int64(s, 3);
        a.position = sqlite3_column_int(s, 4);
        if (a.kind == PLAlbumKindSmart) {
            a.rules = [PLSmartRules rulesWithPropertyList:propertyListOfData(dataAt(s, 5))];
        }
        albums[@(a.albumID)] = a;
    }
    sqlite3_reset(s);
    s = [self statement:@"SELECT album_id, photo_id FROM album_photos ORDER BY album_id, position" error:error];
    if (s == NULL) {
        return nil;
    }
    while (sqlite3_step(s) == SQLITE_ROW) {
        PLAlbum *a = albums[@(sqlite3_column_int64(s, 0))];
        [a.photoIDs addObject:@(sqlite3_column_int64(s, 1))];
    }
    sqlite3_reset(s);

    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    s = [self statement:@"SELECT key, value FROM library" error:error];
    if (s == NULL) {
        return nil;
    }
    while (sqlite3_step(s) == SQLITE_ROW) {
        id v = valueAt(s, 1);
        if (v) {
            values[textAt(s, 0)] = v;
        }
    }
    sqlite3_reset(s);
    return [[PLLibrary alloc] initWithPhotos:[photos allValues] events:events albums:[albums allValues]
                                      values:values];
}

#pragma mark - Writing

- (NSString *)photoUpsert
{
    NSMutableArray *names = [NSMutableArray array];
    NSMutableArray *marks = [NSMutableArray array];
    NSMutableArray *sets = [NSMutableArray array];
    int i;
    for (i = 0; i < kPhotoColumnCount; i++) {
        [names addObject:kPhotoColumns[i]];
        [marks addObject:@"?"];
        if (i > 0) {
            [sets addObject:[NSString stringWithFormat:@"%@ = excluded.%@", kPhotoColumns[i], kPhotoColumns[i]]];
        }
    }
    // An insert for a new photo, an update for one already there: writing
    // the same changes again after a failure does no harm
    return [NSString stringWithFormat:@"INSERT INTO photos (%@) VALUES (%@) ON CONFLICT(photo_id) DO UPDATE SET %@",
                                      [names componentsJoinedByString:@", "],
                                      [marks componentsJoinedByString:@", "],
                                      [sets componentsJoinedByString:@", "]];
}

- (BOOL)writePhoto:(PLPhoto *)p error:(NSError **)error
{
    sqlite3_stmt *s = [self statement:[self photoUpsert] error:error];
    if (s == NULL) {
        return NO;
    }
    int i = 1;
    sqlite3_bind_int64(s, i++, p.photoID);
    bindText(s, i++, p.path ?: @"");
    sqlite3_bind_int(s, i++, p.referenced ? 1 : 0);
    bindText(s, i++, p.originalName);
    bindText(s, i++, p.title);
    bindText(s, i++, p.photoDescription);
    sqlite3_bind_int(s, i++, (int)p.rating);
    bindDate(s, i++, p.dateTaken);
    bindDate(s, i++, p.dateImported);
    sqlite3_bind_int64(s, i++, p.importID);
    sqlite3_bind_int64(s, i++, p.eventID);
    sqlite3_bind_int(s, i++, (int)p.width);
    sqlite3_bind_int(s, i++, (int)p.height);
    sqlite3_bind_int64(s, i++, p.fileSize);
    bindText(s, i++, p.format);
    sqlite3_bind_int(s, i++, (int)p.orientation);
    bindText(s, i++, p.cameraMake);
    bindText(s, i++, p.cameraModel);
    bindText(s, i++, p.exposure);
    bindData(s, i++, dataOfPropertyList([p.edits propertyList]));
    sqlite3_bind_int(s, i++, (int)p.editRevision);
    sqlite3_bind_int(s, i++, p.trashed ? 1 : 0);
    bindDate(s, i++, p.trashedDate);
    return [self step:s error:error];
}

- (BOOL)writeKeywords:(NSArray *)keywords ofPhoto:(int64_t)photoID error:(NSError **)error
{
    sqlite3_stmt *s = [self statement:@"DELETE FROM photo_keywords WHERE photo_id = ?" error:error];
    if (s == NULL) {
        return NO;
    }
    sqlite3_bind_int64(s, 1, photoID);
    if (![self step:s error:error]) {
        return NO;
    }
    for (NSString *k in keywords) {
        s = [self statement:@"INSERT OR IGNORE INTO keywords (name) VALUES (?)" error:error];
        if (s == NULL) {
            return NO;
        }
        bindText(s, 1, k);
        if (![self step:s error:error]) {
            return NO;
        }
        s = [self statement:@"INSERT OR IGNORE INTO photo_keywords (photo_id, keyword_id)"
                            @" SELECT ?, keyword_id FROM keywords WHERE name = ?" error:error];
        if (s == NULL) {
            return NO;
        }
        sqlite3_bind_int64(s, 1, photoID);
        bindText(s, 2, k);
        if (![self step:s error:error]) {
            return NO;
        }
    }
    return YES;
}

- (BOOL)deleteRowsOf:(NSString *)sql ids:(NSSet *)ids error:(NSError **)error
{
    for (NSNumber *n in ids) {
        sqlite3_stmt *s = [self statement:sql error:error];
        if (s == NULL) {
            return NO;
        }
        sqlite3_bind_int64(s, 1, [n longLongValue]);
        if (![self step:s error:error]) {
            return NO;
        }
    }
    return YES;
}

- (BOOL)writeEvent:(PLEvent *)e error:(NSError **)error
{
    sqlite3_stmt *s = [self statement:@"INSERT OR REPLACE INTO events (event_id, name, import_id, key_photo_id)"
                                      @" VALUES (?, ?, ?, ?)" error:error];
    if (s == NULL) {
        return NO;
    }
    sqlite3_bind_int64(s, 1, e.eventID);
    bindText(s, 2, e.name);
    sqlite3_bind_int64(s, 3, e.importID);
    sqlite3_bind_int64(s, 4, e.keyPhotoID);
    return [self step:s error:error];
}

- (BOOL)writeAlbum:(PLAlbum *)a members:(BOOL)members error:(NSError **)error
{
    sqlite3_stmt *s = [self statement:@"INSERT OR REPLACE INTO albums (album_id, name, kind, parent_id, position,"
                                      @" rules) VALUES (?, ?, ?, ?, ?, ?)" error:error];
    if (s == NULL) {
        return NO;
    }
    sqlite3_bind_int64(s, 1, a.albumID);
    bindText(s, 2, a.name);
    sqlite3_bind_int(s, 3, (int)a.kind);
    sqlite3_bind_int64(s, 4, a.parentID);
    sqlite3_bind_int(s, 5, (int)a.position);
    bindData(s, 6, a.kind == PLAlbumKindSmart ? dataOfPropertyList([a.rules propertyList]) : nil);
    if (![self step:s error:error]) {
        return NO;
    }
    if (!members) {
        return YES;
    }
    if (![self deleteRowsOf:@"DELETE FROM album_photos WHERE album_id = ?" ids:[NSSet setWithObject:@(a.albumID)]
                      error:error]) {
        return NO;
    }
    NSInteger position = 0;
    for (NSNumber *photoID in a.photoIDs) {
        s = [self statement:@"INSERT INTO album_photos (album_id, position, photo_id) VALUES (?, ?, ?)" error:error];
        if (s == NULL) {
            return NO;
        }
        sqlite3_bind_int64(s, 1, a.albumID);
        sqlite3_bind_int64(s, 2, position++);
        sqlite3_bind_int64(s, 3, [photoID longLongValue]);
        if (![self step:s error:error]) {
            return NO;
        }
    }
    return YES;
}

- (BOOL)writeAll:(PLLibraryChanges *)c error:(NSError **)error
{
    NSMutableDictionary *photos = [NSMutableDictionary dictionary];
    for (PLPhoto *p in c.insertedPhotos) {
        photos[@(p.photoID)] = p;
    }
    for (PLPhoto *p in c.updatedPhotos) {
        photos[@(p.photoID)] = p;
    }
    for (PLPhoto *p in [photos objectEnumerator]) {
        if (![self writePhoto:p error:error]) {
            return NO;
        }
    }
    for (NSNumber *n in c.keywordPhotoIDs) {
        PLPhoto *p = photos[n];
        if (p && ![self writeKeywords:p.keywords ofPhoto:p.photoID error:error]) {
            return NO;
        }
    }
    if (![self deleteRowsOf:@"DELETE FROM photos WHERE photo_id = ?" ids:c.deletedPhotoIDs error:error]
        || ![self deleteRowsOf:@"DELETE FROM photo_keywords WHERE photo_id = ?" ids:c.deletedPhotoIDs error:error]
        || ![self deleteRowsOf:@"DELETE FROM album_photos WHERE photo_id = ?" ids:c.deletedPhotoIDs error:error]) {
        return NO;
    }
    for (PLEvent *e in c.events) {
        if (![self writeEvent:e error:error]) {
            return NO;
        }
    }
    if (![self deleteRowsOf:@"DELETE FROM events WHERE event_id = ?" ids:c.deletedEventIDs error:error]) {
        return NO;
    }
    for (PLAlbum *a in c.albums) {
        if (![self writeAlbum:a members:[c.albumMemberIDs containsObject:@(a.albumID)] error:error]) {
            return NO;
        }
    }
    if (![self deleteRowsOf:@"DELETE FROM albums WHERE album_id = ?" ids:c.deletedAlbumIDs error:error]
        || ![self deleteRowsOf:@"DELETE FROM album_photos WHERE album_id = ?" ids:c.deletedAlbumIDs error:error]) {
        return NO;
    }
    for (NSString *key in c.values) {
        sqlite3_stmt *s = [self statement:@"INSERT OR REPLACE INTO library (key, value) VALUES (?, ?)" error:error];
        if (s == NULL) {
            return NO;
        }
        bindText(s, 1, key);
        bindValue(s, 2, c.values[key]);
        if (![self step:s error:error]) {
            return NO;
        }
    }
    return YES;
}

- (BOOL)writeChanges:(PLLibraryChanges *)changes error:(NSError **)error
{
    _writeCount = 0;
    if (changes == nil || [changes isEmpty]) {
        return YES;
    }
    if (_db == NULL) {
        if (error) {
            *error = databaseError(NSLocalizedString(@"The library is closed.", nil));
        }
        return NO;
    }
    if (![self execute:@"BEGIN IMMEDIATE" error:error]) {
        return NO;
    }
    if ([self writeAll:changes error:error] && [self execute:@"COMMIT" error:error]) {
        return YES;
    }
    [self execute:@"ROLLBACK" error:NULL];
    return NO;
}

@end
