/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLLibraryStore.h"
#import "SLCovers.h"
#import "SLLibrary.h"
#import "SLLibraryFormat.h"
#import "SLLibraryDatabase.h"
#import "SLSongList.h"
#import "SLTrack.h"
#import "SLGlyphs.h"

static NSString *const kLibraryFileName = @"SoundLibrary Library.xml";
static NSString *const kBackupFileName = @"SoundLibrary Library (Previous).xml";
static NSString *const kUnreadableFileName = @"SoundLibrary Library (Unreadable).xml";
static NSString *const kDatabaseFileName = @"SoundLibrary Library.sqlite";
static NSString *const kUnreadableDatabaseFileName = @"SoundLibrary Library (Unreadable).sqlite";
// Changes a moment apart (a play, then the next song's) go in together
static const NSTimeInterval kWriteDelay = 1.0;
// After a failed write (a full disk): not every second
static const NSTimeInterval kRetryDelay = 30.0;
// The library file is for other programs; minutes behind is fine for
// them and spares writing the whole file after every change
static const NSTimeInterval kLibraryFileDelay = 180.0;

@implementation SLLibraryStore
{
    SLLibraryDatabase *_database;
    SLLibraryChangeTracker *_tracker;
    // Writes the database and the library file, one job after another,
    // so the main thread never waits for the disk
    NSOperationQueue *_writer;
    NSTimer *_writeTimer;
    NSTimer *_libraryFileTimer;
    BOOL _libraryFileNeeded;
    NSError *_failedWrite;          // set on the writer, guarded by self
    NSMutableDictionary *_images;   // persistent ID -> NSImage, or NSNull
    NSImage *_placeholder;
    NSImage *_podcastPlaceholder;
    NSCache *_thumbnails;           // persistent ID or path -> NSImage, or NSNull
}

+ (NSString *)applicationVersion
{
    NSString *v = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    return v ?: @"1.0";
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        NSString *dir = [[NSUserDefaults standardUserDefaults] stringForKey:@"SoundLibraryDirectory"];
        if ([dir length] == 0) {
            NSString *lib = [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES)
                             firstObject];
            dir = [lib stringByAppendingPathComponent:@"SoundLibrary"];
        }
        _directory = [dir stringByExpandingTildeInPath];
        _libraryPath = [_directory stringByAppendingPathComponent:kLibraryFileName];
        _databasePath = [_directory stringByAppendingPathComponent:kDatabaseFileName];
        _images = [NSMutableDictionary dictionary];
        _writer = [[NSOperationQueue alloc] init];
        [_writer setMaxConcurrentOperationCount:1];
        [[NSFileManager defaultManager] createDirectoryAtPath:[self artworkDirectory]
                                  withIntermediateDirectories:YES attributes:nil error:NULL];
        [self load];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(libraryDidChange:)
                                                     name:SLLibraryDidChangeNotification
                                                   object:_library];
    }
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_writer waitUntilAllOperationsAreFinished];
    [_database close];
}

#pragma mark - Loading

// Kept aside, never overwritten: the user may want it back
- (void)setAsideFile:(NSString *)path as:(NSString *)name
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *aside = [_directory stringByAppendingPathComponent:name];
    [fm removeItemAtPath:aside error:NULL];
    [fm moveItemAtPath:path toPath:aside error:NULL];
}

- (void)setAsideDatabase
{
    [_database close];
    _database = nil;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *aside = [_directory stringByAppendingPathComponent:kUnreadableDatabaseFileName];
    for (NSString *suffix in @[@"", @"-wal", @"-shm"]) {
        [fm removeItemAtPath:[aside stringByAppendingString:suffix] error:NULL];
        [fm moveItemAtPath:[_databasePath stringByAppendingString:suffix]
                    toPath:[aside stringByAppendingString:suffix] error:NULL];
    }
}

- (void)load
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *error = nil;
    NSString *databaseProblem = nil;
    // The library file read as it is needs no writing until a change
    BOOL fileInStep = NO;
    _database = [SLLibraryDatabase databaseAtPath:_databasePath error:&error];
    if (_database == nil && [fm fileExistsAtPath:_databasePath]) {
        databaseProblem = [error localizedDescription];
        [self setAsideDatabase];
        _database = [SLLibraryDatabase databaseAtPath:_databasePath error:NULL];
    }
    if ([_database hasLibrary]) {
        _library = [_database readLibrary:&error];
        if (_library) {
            _tracker = [[SLLibraryChangeTracker alloc] initWithStoredLibrary:_library database:_database];
        } else {
            databaseProblem = [error localizedDescription];
            [self setAsideDatabase];
            _database = [SLLibraryDatabase databaseAtPath:_databasePath error:NULL];
        }
    }
    if (_library == nil) {
        // The first launch with the database, or its loss: the library
        // file goes into a new database once, and stays as it is
        [self loadLibraryFile];
        _tracker = [[SLLibraryChangeTracker alloc] init];
        fileInStep = _loadProblem == nil && [fm fileExistsAtPath:_libraryPath];
        if (databaseProblem) {
            _loadProblem = [NSString stringWithFormat:
                NSLocalizedString(@"The library database could not be read (%@). It was kept as \"%@\"; the library file was opened instead.%@%@", nil),
                databaseProblem, kUnreadableDatabaseFileName,
                _loadProblem ? @" " : @"", _loadProblem ?: @""];
        }
    }
    if (_library.musicFolder == nil) {
        _library.musicFolder = [[NSURL fileURLWithPath:[self defaultMusicFolder] isDirectory:YES]
                                absoluteString];
    }
    if (_database == nil) {
        NSLog(@"SoundLibrary: the library database cannot be opened; the library is kept in %@ only",
              _libraryPath);
        return;
    }
    // A library from the library file, or a new one, goes in now
    [self writeChanges];
    if (fileInStep) {
        [_libraryFileTimer invalidate];
        _libraryFileTimer = nil;
        _libraryFileNeeded = NO;
    }
}

- (void)loadLibraryFile
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *error = nil;
    if ([fm fileExistsAtPath:_libraryPath]) {
        _library = [SLLibraryFormat readLibraryAtPath:_libraryPath error:&error];
        if (_library == nil) {
            [self setAsideFile:_libraryPath as:kUnreadableFileName];
            NSString *backup = [_directory stringByAppendingPathComponent:kBackupFileName];
            _library = [SLLibraryFormat readLibraryAtPath:backup error:NULL];
            _loadProblem = [NSString stringWithFormat:_library
                ? NSLocalizedString(@"The library file could not be read (%@). It was kept as \"%@\"; the previous library was opened instead.", nil)
                : NSLocalizedString(@"The library file could not be read (%@). It was kept as \"%@\"; a new library was started.", nil),
                [error localizedDescription], kUnreadableFileName];
        }
    }
    if (_library == nil) {
        _library = [[SLLibrary alloc] init];
    }
}

- (NSString *)defaultMusicFolder
{
    NSString *home = NSHomeDirectory();
    return [[home stringByAppendingPathComponent:@"Music"] stringByAppendingPathComponent:@"SoundLibrary"];
}

- (NSString *)musicFolderPath
{
    NSString *path = [[NSURL URLWithString:_library.musicFolder] path];
    return [path length] > 0 ? path : [self defaultMusicFolder];
}

- (void)setMusicFolderPath:(NSString *)path
{
    _library.musicFolder = [[NSURL fileURLWithPath:path ?: [self defaultMusicFolder] isDirectory:YES]
                            absoluteString];
    // The folder is part of the library file
    [_library tracksDidChange:@[]];
}

#pragma mark - Saving

- (void)libraryDidChange:(NSNotification *)n
{
    [self setNeedsWrite];
}

- (void)setNeedsWrite
{
    [self scheduleWriteAfter:kWriteDelay];
}

- (void)scheduleWriteAfter:(NSTimeInterval)delay
{
    if (_writeTimer == nil) {
        _writeTimer = [NSTimer scheduledTimerWithTimeInterval:delay target:self
                                                     selector:@selector(writeTimerFired:)
                                                     userInfo:nil repeats:NO];
    }
}

- (void)writeTimerFired:(NSTimer *)timer
{
    _writeTimer = nil;
    [self writeChanges];
}

// Finding the changes is quick (the songs' revisions are compared, the
// few playlists by value); writing them is the writer's job
- (void)writeChanges
{
    [_writeTimer invalidate];
    _writeTimer = nil;
    if (_database == nil) {
        NSError *error = nil;
        if (![self writeLibraryFile:&error]) {
            NSLog(@"SoundLibrary: %@", [error localizedDescription]);
        }
        return;
    }
    SLLibraryChanges *changes = [_tracker takeChangesOfLibrary:_library];
    if ([changes isEmpty]) {
        return;
    }
    [self setNeedsLibraryFile];
    SLLibraryDatabase *database = _database;
    [_writer addOperationWithBlock:^{
        NSError *error = nil;
        if (![database writeChanges:changes error:&error]) {
            NSLog(@"SoundLibrary: %@", [error localizedDescription]);
            @synchronized (self) {
                self->_failedWrite = error;
            }
            [self performSelectorOnMainThread:@selector(writeFailed) withObject:nil waitUntilDone:NO];
        }
    }];
}

- (NSError *)takeFailedWrite
{
    NSError *failed = nil;
    @synchronized (self) {
        failed = _failedWrite;
        _failedWrite = nil;
    }
    return failed;
}

// What was taken but not written is written again with everything else
- (void)writeFailed
{
    if ([self takeFailedWrite] == nil) {
        return;
    }
    [_tracker forgetStoredState];
    [self scheduleWriteAfter:kRetryDelay];
}

- (void)setNeedsLibraryFile
{
    _libraryFileNeeded = YES;
    if (_libraryFileTimer == nil) {
        _libraryFileTimer = [NSTimer scheduledTimerWithTimeInterval:kLibraryFileDelay target:self
                                                           selector:@selector(libraryFileTimerFired:)
                                                           userInfo:nil repeats:NO];
    }
}

// The library file is made from the database, on the writer, after the
// changes before it: the main thread goes on while it is written
- (void)libraryFileTimerFired:(NSTimer *)timer
{
    _libraryFileTimer = nil;
    if (!_libraryFileNeeded || _database == nil) {
        return;
    }
    [self writeChanges];
    _libraryFileNeeded = NO;
    SLLibraryDatabase *database = _database;
    NSString *path = _libraryPath;
    NSString *backup = [_directory stringByAppendingPathComponent:kBackupFileName];
    NSString *version = [SLLibraryStore applicationVersion];
    [_writer addOperationWithBlock:^{
        @autoreleasepool {
            NSError *error = nil;
            SLLibrary *stored = [database readLibrary:&error];
            if (stored == nil || ![SLLibraryFormat writeLibrary:stored toPath:path backupPath:backup
                                              applicationVersion:version error:&error]) {
                NSLog(@"SoundLibrary: the library file was not written: %@", [error localizedDescription]);
                [self performSelectorOnMainThread:@selector(setNeedsLibraryFile) withObject:nil
                                    waitUntilDone:NO];
            }
        }
    }];
}

- (BOOL)writeLibraryFile:(NSError **)error
{
    NSString *backup = [_directory stringByAppendingPathComponent:kBackupFileName];
    return [SLLibraryFormat writeLibrary:_library toPath:_libraryPath backupPath:backup
                      applicationVersion:[SLLibraryStore applicationVersion] error:error];
}

- (BOOL)saveNow:(NSError **)error
{
    [_writeTimer invalidate];
    _writeTimer = nil;
    [_libraryFileTimer invalidate];
    _libraryFileTimer = nil;
    if (_database == nil) {
        return [self writeLibraryFile:error];
    }
    [self writeChanges];
    [_writer waitUntilAllOperationsAreFinished];
    if ([self takeFailedWrite]) {
        // Once more, everything, while waiting for the answer
        [_tracker forgetStoredState];
        if (![_database writeChanges:[_tracker takeChangesOfLibrary:_library] error:error]) {
            return NO;
        }
    }
    if (_libraryFileNeeded || ![[NSFileManager defaultManager] fileExistsAtPath:_libraryPath]) {
        // The writer is idle and the library still: the file is made from
        // the library itself, which is quicker than reading the database
        if (![self writeLibraryFile:error]) {
            return NO;
        }
        _libraryFileNeeded = NO;
    }
    return YES;
}

#pragma mark - Artwork

- (NSString *)artworkDirectory
{
    return [_directory stringByAppendingPathComponent:@"Artwork"];
}

- (NSString *)artworkPathForTrack:(SLTrack *)track
{
    return [[self artworkDirectory] stringByAppendingPathComponent:track.persistentID];
}

- (NSImage *)artworkForTrack:(SLTrack *)track
{
    if (!track.hasArtwork || track.persistentID == nil) {
        return nil;
    }
    id image = _images[track.persistentID];
    if (image == nil) {
        NSData *data = [NSData dataWithContentsOfFile:[self artworkPathForTrack:track]];
        image = data ? [[NSImage alloc] initWithData:data] : nil;
        _images[track.persistentID] = image ?: [NSNull null];
    }
    return [image isKindOfClass:[NSImage class]] ? image : nil;
}

- (NSData *)artworkDataForTrack:(SLTrack *)track
{
    if (!track.hasArtwork || track.persistentID == nil) {
        return nil;
    }
    return [NSData dataWithContentsOfFile:[self artworkPathForTrack:track]];
}

- (NSImage *)artworkForAlbum:(SLAlbum *)album
{
    return [self artworkForTrack:[album artworkTrack]] ?: [self placeholderArtwork];
}

// Covers are drawn at 130 points in the grid and 256 pixels in the
// carousel's textures; more is memory for nothing
static const CGFloat kSLThumbnailLimit = 256;

static NSImage *thumbnailOfData(NSData *data)
{
    NSImage *full = data ? [[NSImage alloc] initWithData:data] : nil;
    NSImageRep *rep = [[full representations] firstObject];
    if (rep == nil) {
        return nil;
    }
    // Pixels, not points: a picture's resolution can make its size small
    NSSize pixels = NSMakeSize([rep pixelsWide], [rep pixelsHigh]);
    if (pixels.width <= 0 || pixels.height <= 0) {
        pixels = [full size];
    }
    NSSize size = SLThumbnailSize(pixels, kSLThumbnailLimit);
    if (size.width <= 0) {
        return nil;
    }
    NSImage *thumb = [[NSImage alloc] initWithSize:size];
    [thumb lockFocus];
    [[NSGraphicsContext currentContext] setImageInterpolation:NSImageInterpolationHigh];
    [full drawInRect:NSMakeRect(0, 0, size.width, size.height) fromRect:NSZeroRect
           operation:NSCompositeCopy fraction:1];
    [thumb unlockFocus];
    return thumb;
}

- (NSCache *)thumbnails
{
    if (_thumbnails == nil) {
        _thumbnails = [[NSCache alloc] init];
        [_thumbnails setCountLimit:400];
    }
    return _thumbnails;
}

- (NSImage *)thumbnailForKey:(NSString *)key path:(NSString *)path
{
    id thumb = [[self thumbnails] objectForKey:key];
    if (thumb == nil) {
        thumb = thumbnailOfData([NSData dataWithContentsOfFile:path]) ?: (id)[NSNull null];
        [[self thumbnails] setObject:thumb forKey:key];
    }
    return [thumb isKindOfClass:[NSImage class]] ? thumb : nil;
}

- (NSImage *)thumbnailForTrack:(SLTrack *)track
{
    if (!track.hasArtwork || track.persistentID == nil) {
        return nil;
    }
    return [self thumbnailForKey:track.persistentID path:[self artworkPathForTrack:track]];
}

- (NSImage *)thumbnailForAlbum:(SLAlbum *)album
{
    return [self thumbnailForTrack:[album artworkTrack]] ?: [self placeholderArtwork];
}

- (NSImage *)thumbnailOfFile:(NSString *)path
{
    return path ? [self thumbnailForKey:path path:path] : nil;
}

- (void)forgetThumbnailOfFile:(NSString *)path
{
    if (path) {
        [[self thumbnails] removeObjectForKey:path];
    }
}

- (void)storeArtwork:(NSData *)data forTrack:(SLTrack *)track
{
    if ([data length] == 0 || track.persistentID == nil) {
        return;
    }
    [data writeToFile:[self artworkPathForTrack:track] atomically:YES];
    [_images removeObjectForKey:track.persistentID];
    [[self thumbnails] removeObjectForKey:track.persistentID];
    track.hasArtwork = YES;
}

- (void)pruneArtwork
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = [self artworkDirectory];
    for (NSString *name in [fm contentsOfDirectoryAtPath:dir error:NULL]) {
        if ([_library trackWithPersistentID:name] == nil) {
            [fm removeItemAtPath:[dir stringByAppendingPathComponent:name] error:NULL];
        }
    }
}

- (void)removeArtworkForTracks:(NSArray *)tracks
{
    for (SLTrack *t in tracks) {
        if (t.persistentID) {
            [[NSFileManager defaultManager] removeItemAtPath:[self artworkPathForTrack:t] error:NULL];
            [_images removeObjectForKey:t.persistentID];
            [[self thumbnails] removeObjectForKey:t.persistentID];
            t.hasArtwork = NO;
        }
    }
}

// A record sleeve without a picture: a soft gradient with a plain disc,
// drawn here so no picture file needs to ship
- (NSImage *)placeholderArtwork
{
    if (_placeholder) {
        return _placeholder;
    }
    NSSize size = NSMakeSize(256, 256);
    NSImage *image = [[NSImage alloc] initWithSize:size];
    [image lockFocus];
    NSGradient *g = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedWhite:0.93 alpha:1]
                                                  endingColor:[NSColor colorWithCalibratedWhite:0.78 alpha:1]];
    [g drawInRect:NSMakeRect(0, 0, size.width, size.height) angle:-90];
    NSRect disc = NSMakeRect(48, 48, 160, 160);
    [[NSColor colorWithCalibratedWhite:0.70 alpha:1] set];
    [[NSBezierPath bezierPathWithOvalInRect:disc] fill];
    // Only the disc and its light middle: grooves and a spindle dot
    // made the symbol busy at the small sizes the lists show it at
    [[NSColor colorWithCalibratedWhite:0.90 alpha:1] set];
    [[NSBezierPath bezierPathWithOvalInRect:NSInsetRect(disc, 62, 62)] fill];
    [image unlockFocus];
    _placeholder = image;
    return image;
}

// A podcast without a picture of its own: the same soft gradient as
// the record sleeve, with the podcast mark the source list shows
- (NSImage *)placeholderPodcastArtwork
{
    if (_podcastPlaceholder) {
        return _podcastPlaceholder;
    }
    NSSize size = NSMakeSize(256, 256);
    NSImage *image = [[NSImage alloc] initWithSize:size];
    [image lockFocus];
    NSGradient *g = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedWhite:0.93 alpha:1]
                                                  endingColor:[NSColor colorWithCalibratedWhite:0.78 alpha:1]];
    [g drawInRect:NSMakeRect(0, 0, size.width, size.height) angle:-90];
    NSImage *mark = [SLGlyphs imageNamed:@"podcast" size:144 color:[NSColor colorWithCalibratedWhite:0.62 alpha:1]];
    [mark drawInRect:NSMakeRect(56, 56, 144, 144) fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1];
    [image unlockFocus];
    _podcastPlaceholder = image;
    return image;
}

@end
