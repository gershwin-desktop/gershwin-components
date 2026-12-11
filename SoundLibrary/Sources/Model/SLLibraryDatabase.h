/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLLibraryDatabase_h
#define SLLibraryDatabase_h

#import <Foundation/Foundation.h>

@class SLLibrary;

/// The schema this program writes (PRAGMA user_version).
extern const int SLLibraryDatabaseVersion;

/**
 * What changed in a library since it was last written: plain values and
 * copies of the songs, so another thread can write them while the
 * library goes on changing.  Made by SLLibraryChangeTracker.
 */
@interface SLLibraryChanges : NSObject
/// The database is emptied first and everything is written anew.
@property (nonatomic, readonly) BOOL rewritesEverything;
@property (nonatomic, readonly) NSArray *insertedTracks;
@property (nonatomic, readonly) NSArray *updatedTracks;
@property (nonatomic, readonly) NSIndexSet *deletedTrackRows;
/// Playlists to write: each a dictionary of column values, with "items"
/// (track IDs) only when the songs changed.
@property (nonatomic, readonly) NSArray *playlists;
@property (nonatomic, readonly) NSIndexSet *deletedPlaylistRows;
/// Library values to write, by key.
@property (nonatomic, readonly) NSDictionary *libraryValues;
- (BOOL)isEmpty;
@end

/**
 * The library kept in an SQLite database, the store the program works
 * from: a row per song, one per playlist and its songs in order, and the
 * library's own values.  Written a change at a time instead of as a
 * whole, so a play count costs one UPDATE.  One connection: use it from
 * one thread at a time.
 */
@interface SLLibraryDatabase : NSObject

@property (nonatomic, readonly) NSString *path;
/// Rows of songs that could not be added on reading (a second song for
/// one file); the tracker deletes them with the next changes.
@property (nonatomic, readonly) NSIndexSet *droppedTrackRows;

/// Opens the database, making it with the current schema if it is new.
/// nil, with the reason, if it cannot be opened or is from a newer
/// version of the program.
+ (instancetype)databaseAtPath:(NSString *)path error:(NSError **)error;
- (void)close;

/// The database holds a library (it is not new, nor a write that never
/// finished).
- (BOOL)hasLibrary;
/// The library as stored; its songs and playlists know their rows.
- (SLLibrary *)readLibrary:(NSError **)error;
/// One transaction; nothing is written if any part fails.
- (BOOL)writeChanges:(SLLibraryChanges *)changes error:(NSError **)error;

- (long long)largestTrackRow;
- (long long)largestPlaylistRow;
/// The schema version stored in the file.
- (int)userVersion;
/// The names of the tables, for tests.
- (NSArray *)tableNames;
/// The number of rows of a table, for tests.
- (long long)countOfTable:(NSString *)table;
/// How many rows the last -writeChanges: inserted, updated or deleted.
- (int)lastWriteRowCount;

@end

/**
 * Finds what changed in a library since the last changes were taken,
 * cheaply enough to run on the main thread after every change: songs by
 * their revision, playlists and library values by comparing them with
 * what was last written.  Use it on the thread that changes the library.
 */
@interface SLLibraryChangeTracker : NSObject

/// For a library just read from the database: nothing has changed yet.
- (instancetype)initWithStoredLibrary:(SLLibrary *)library database:(SLLibraryDatabase *)database;
/// For a database that holds nothing yet: the first changes write
/// everything.
- (instancetype)init;

- (SLLibraryChanges *)takeChangesOfLibrary:(SLLibrary *)library;
/// Writing failed: the next changes write everything anew, so nothing
/// that was taken but not written is lost.
- (void)forgetStoredState;

@end

#endif /* SLLibraryDatabase_h */
