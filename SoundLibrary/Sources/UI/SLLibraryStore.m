/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLLibraryStore.h"
#import "SLCovers.h"
#import "SLLibrary.h"
#import "SLLibraryFormat.h"
#import "SLSongList.h"
#import "SLTrack.h"
#import "SLGlyphs.h"

static NSString *const kLibraryFileName = @"SoundLibrary Library.xml";
static NSString *const kBackupFileName = @"SoundLibrary Library (Previous).xml";
static NSString *const kUnreadableFileName = @"SoundLibrary Library (Unreadable).xml";
static const NSTimeInterval kSaveDelay = 2.0;

@implementation SLLibraryStore
{
    NSUInteger _savedChangeCount;
    NSTimer *_saveTimer;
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
        _images = [NSMutableDictionary dictionary];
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
}

- (void)load
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *error = nil;
    if ([fm fileExistsAtPath:_libraryPath]) {
        _library = [SLLibraryFormat readLibraryAtPath:_libraryPath error:&error];
        if (_library == nil) {
            // Kept aside, never overwritten: the user may want it back
            NSString *aside = [_directory stringByAppendingPathComponent:kUnreadableFileName];
            [fm removeItemAtPath:aside error:NULL];
            [fm moveItemAtPath:_libraryPath toPath:aside error:NULL];
            NSString *backup = [_directory stringByAppendingPathComponent:kBackupFileName];
            _library = [SLLibraryFormat readLibraryAtPath:backup error:NULL];
            _loadProblem = [NSString stringWithFormat:
                @"The library file could not be read (%@). It was kept as \"%@\"; %@",
                [error localizedDescription], kUnreadableFileName,
                _library ? @"the previous library was opened instead."
                         : @"a new library was started."];
        }
    }
    if (_library == nil) {
        _library = [[SLLibrary alloc] init];
    }
    if (_library.musicFolder == nil) {
        _library.musicFolder = [[NSURL fileURLWithPath:[self defaultMusicFolder] isDirectory:YES]
                                absoluteString];
    }
    _savedChangeCount = [_library changeCount];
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

- (void)libraryDidChange:(NSNotification *)n
{
    if (_saveTimer == nil) {
        _saveTimer = [NSTimer scheduledTimerWithTimeInterval:kSaveDelay target:self
                                                    selector:@selector(saveTimerFired:)
                                                    userInfo:nil repeats:NO];
    }
}

- (void)saveTimerFired:(NSTimer *)timer
{
    _saveTimer = nil;
    NSError *error = nil;
    if (![self saveNow:&error]) {
        NSLog(@"SoundLibrary: %@", [error localizedDescription]);
    }
}

- (BOOL)saveNow:(NSError **)error
{
    [_saveTimer invalidate];
    _saveTimer = nil;
    if ([_library changeCount] == _savedChangeCount && [[NSFileManager defaultManager]
                                                        fileExistsAtPath:_libraryPath]) {
        return YES;
    }
    NSString *backup = [_directory stringByAppendingPathComponent:kBackupFileName];
    if (![SLLibraryFormat writeLibrary:_library toPath:_libraryPath backupPath:backup
                    applicationVersion:[SLLibraryStore applicationVersion] error:error]) {
        return NO;
    }
    _savedChangeCount = [_library changeCount];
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

// A record sleeve without a picture: a soft gradient with a disc and a
// note, drawn here so no picture file needs to ship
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
    [[NSColor colorWithCalibratedWhite:0.62 alpha:1] set];
    NSBezierPath *groove = [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(disc, 22, 22)];
    [groove setLineWidth:1.5];
    [groove stroke];
    groove = [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(disc, 40, 40)];
    [groove stroke];
    [[NSColor colorWithCalibratedWhite:0.90 alpha:1] set];
    [[NSBezierPath bezierPathWithOvalInRect:NSInsetRect(disc, 62, 62)] fill];
    [[NSColor colorWithCalibratedWhite:0.55 alpha:1] set];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(125, 125, 6, 6)] fill];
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
