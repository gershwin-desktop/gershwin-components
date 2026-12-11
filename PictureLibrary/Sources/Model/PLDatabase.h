/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLDatabase_h
#define PLDatabase_h

#import <Foundation/Foundation.h>

@class PLLibrary;
@class PLLibraryChanges;

/// The schema this program writes (PRAGMA user_version).
extern const int PLDatabaseVersion;

/**
 * The library kept in an SQLite database: a row per photo, event and
 * album, the photos of each album in order, the keywords and the
 * library's own values.  Changes are written a few rows at a time, each
 * set of changes in one transaction, so a rating costs one UPDATE.
 * The journal is a write-ahead log: reading never waits for writing.
 *
 * Older databases are brought up to date step by step when opened (see
 * PLDatabaseVersion).  One connection: use it from one thread at a time.
 */
@interface PLDatabase : NSObject

@property (nonatomic, readonly) NSString *path;

/// Opens the database, making it if it is new and bringing an older
/// one up to date.  nil, with the reason, if it cannot be opened or was
/// written by a newer version of the program.
+ (instancetype)databaseAtPath:(NSString *)path error:(NSError **)error;
- (void)close;

/// The library as stored.
- (PLLibrary *)readLibrary:(NSError **)error;
/// One transaction; nothing is written if any part fails.
- (BOOL)writeChanges:(PLLibraryChanges *)changes error:(NSError **)error;

/// The schema version stored in the file.
- (int)userVersion;
- (NSString *)journalMode;
/// For tests: the names of the tables, the rows of one, and how many
/// statements the last -writeChanges: ran that changed rows.
- (NSArray *)tableNames;
- (long long)countOfTable:(NSString *)table;
- (int)lastWriteStatementCount;

/// The SQL that made the first version of the database, for tests that
/// start from an old library.
+ (NSString *)firstSchema;

@end

#endif /* PLDatabase_h */
