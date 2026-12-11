/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLThumbnailCache.h"
#import "PLBitmapIO.h"
#import "PLRender.h"
#import "PLEdits.h"
#import "PLPhoto.h"
#import "PLLibraryFolder.h"
#import "PLMainThread.h"

NSString *const PLThumbnailDidLoadNotification = @"PLThumbnailDidLoad";
const NSUInteger PLThumbnailSide = 360;

// Thumbnails kept in memory: a few screens full at the largest size
static const NSUInteger kMemoryCount = 900;
// Requests waiting: the oldest go first when scrolling asks for more
static const NSUInteger kMaxPending = 600;

/// What a worker needs to read or make one thumbnail, taken on the main
/// thread so the photo itself is not touched by the worker.
@interface PLThumbRequest : NSObject
@property (nonatomic, assign) int64_t photoID;
@property (nonatomic, copy) NSString *key;
@property (nonatomic, copy) NSString *sourcePath;
@property (nonatomic, copy) NSString *thumbPath;
@property (nonatomic, assign) NSInteger orientation;
@property (nonatomic, strong) PLEdits *edits;
@property (nonatomic, assign) NSInteger width;
@property (nonatomic, assign) NSInteger height;
/// Only made when missing, nothing is loaded into memory.
@property (nonatomic, assign) BOOL background;
@end

@implementation PLThumbRequest
@end

@implementation PLThumbnailCache
{
    PLLibraryFolder *_folder;
    NSCache *_memory;
    NSOperationQueue *_thumbQueue;
    NSOperationQueue *_renderQueue;
    NSLock *_lock;
    NSMutableArray *_pending;          // newest last
    NSMutableArray *_backgroundPending; // the first to make last
    NSMutableSet *_backgroundKeys;
    NSMutableSet *_pendingKeys;
    NSMutableDictionary *_generations; // channel -> NSNumber
    // The last picture read for large rendering, so changing an edit
    // does not read the file again
    NSString *_sourceKey;
    PLBitmap *_source;
}

- (instancetype)initWithFolder:(PLLibraryFolder *)folder
{
    self = [super init];
    if (self) {
        _folder = folder;
        _memory = [[NSCache alloc] init];
        [_memory setCountLimit:kMemoryCount];
        _thumbQueue = [[NSOperationQueue alloc] init];
        [_thumbQueue setMaxConcurrentOperationCount:2];
        _renderQueue = [[NSOperationQueue alloc] init];
        [_renderQueue setMaxConcurrentOperationCount:1];
        _lock = [[NSLock alloc] init];
        _pending = [NSMutableArray array];
        _backgroundPending = [NSMutableArray array];
        _backgroundKeys = [NSMutableSet set];
        _pendingKeys = [NSMutableSet set];
        _generations = [NSMutableDictionary dictionary];
    }
    return self;
}

static NSString *keyOf(PLPhoto *photo)
{
    return [NSString stringWithFormat:@"%lld-%ld", (long long)photo.photoID, (long)photo.editRevision];
}

- (PLThumbRequest *)requestFor:(PLPhoto *)photo
{
    PLThumbRequest *r = [[PLThumbRequest alloc] init];
    r.photoID = photo.photoID;
    r.key = keyOf(photo);
    r.sourcePath = [_folder fileOfPhoto:photo];
    r.thumbPath = [_folder thumbnailOfPhoto:photo];
    r.orientation = photo.orientation;
    r.edits = photo.edits;
    r.width = photo.width;
    r.height = photo.height;
    return r;
}

- (NSImage *)cachedThumbnailForPhoto:(PLPhoto *)photo
{
    return [_memory objectForKey:keyOf(photo)];
}

- (NSImage *)thumbnailForPhoto:(PLPhoto *)photo
{
    NSImage *image = [_memory objectForKey:keyOf(photo)];
    if (image) {
        return image;
    }
    PLThumbRequest *r = [self requestFor:photo];
    [_lock lock];
    BOOL queued = [_pendingKeys containsObject:r.key];
    if (queued) {
        // Asked for again: to the front of the line
        NSUInteger i = [_pending indexOfObjectPassingTest:^BOOL(PLThumbRequest *obj, NSUInteger idx, BOOL *stop) {
            return [obj.key isEqual:r.key];
        }];
        if (i != NSNotFound) {
            PLThumbRequest *old = _pending[i];
            [_pending removeObjectAtIndex:i];
            [_pending addObject:old];
        }
    } else {
        [_pendingKeys addObject:r.key];
        [_pending addObject:r];
        if ([_pending count] > kMaxPending) {
            // Scrolled past long ago: asked for again when shown again
            [_pendingKeys removeObject:[_pending[0] key]];
            [_pending removeObjectAtIndex:0];
        }
    }
    [_lock unlock];
    if (!queued) {
        [self startWorker];
    }
    return nil;
}

- (void)prepareThumbnailsForPhotos:(NSArray *)photos
{
    // Whether a thumbnail is on disk already is found out by the workers,
    // not here on the main thread; each photo is queued once
    [_lock lock];
    for (PLPhoto *p in [photos reverseObjectEnumerator]) {
        NSString *key = keyOf(p);
        if ([_pendingKeys containsObject:key] || [_backgroundKeys containsObject:key]
            || [_memory objectForKey:key] != nil) {
            continue;
        }
        PLThumbRequest *r = [self requestFor:p];
        r.background = YES;
        [_backgroundKeys addObject:key];
        [_backgroundPending addObject:r];
    }
    NSUInteger count = [_backgroundPending count];
    [_lock unlock];
    NSUInteger i;
    for (i = 0; i < MIN(count, (NSUInteger)2); i++) {
        [self startWorker];
    }
}

/// Each operation takes whichever request is newest when it runs.
- (void)startWorker
{
    __weak PLThumbnailCache *weakSelf = self;
    [_thumbQueue addOperationWithBlock:^{
        [weakSelf work];
    }];
}

- (void)work
{
    for (;;) {
        PLThumbRequest *r = nil;
        [_lock lock];
        if ([_pending count] > 0) {
            r = [_pending lastObject];
            [_pending removeLastObject];
        } else if ([_backgroundPending count] > 0) {
            r = [_backgroundPending lastObject];
            [_backgroundPending removeLastObject];
            [_backgroundKeys removeObject:r.key];
        }
        [_lock unlock];
        if (r == nil) {
            return;
        }
        @autoreleasepool {
            NSBitmapImageRep *rep = [self thumbnailRepFor:r];
            // Made ahead of time only for the disk: nobody waits for it,
            // and a thumbnail written meanwhile is no failure
            if (r.background) {
                continue;
            }
            [_lock lock];
            [_pendingKeys removeObject:r.key];
            [_lock unlock];
            NSDictionary *done = @{@"request": r, @"rep": rep ?: [NSNull null]};
            [self performSelectorOnMainThread:@selector(thumbnailDone:) withObject:done waitUntilDone:NO];
        }
    }
}

/// Reads the thumbnail from disk, or makes it from the original.
- (NSBitmapImageRep *)thumbnailRepFor:(PLThumbRequest *)r
{
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:r.thumbPath]) {
        if (r.background) {
            return nil;
        }
        NSData *data = [NSData dataWithContentsOfFile:r.thumbPath];
        NSBitmapImageRep *rep = data ? [NSBitmapImageRep imageRepWithData:data] : nil;
        if ([rep isKindOfClass:[NSBitmapImageRep class]]) {
            return rep;
        }
    }
    PLBitmap *bitmap = PLRenderFile(r.sourcePath, r.orientation, r.edits, PLThumbnailSide, r.width, r.height);
    if (bitmap == nil) {
        return nil;
    }
    NSData *jpeg = PLEncodeBitmap(bitmap, NO, 0.85);
    [fm createDirectoryAtPath:[r.thumbPath stringByDeletingLastPathComponent] withIntermediateDirectories:YES
                   attributes:nil error:NULL];
    [jpeg writeToFile:r.thumbPath atomically:YES];
    return PLRepFromBitmap(bitmap, NO);
}

- (void)thumbnailDone:(NSDictionary *)done
{
    PLThumbRequest *r = done[@"request"];
    NSBitmapImageRep *rep = done[@"rep"];
    if (![rep isKindOfClass:[NSBitmapImageRep class]]) {
        // Unreadable: a gray picture stands in, so it is not asked for
        // again and again
        PLBitmap *gray = [[PLBitmap alloc] initWithWidth:4 height:3];
        memset([gray pixels], 0xB0, 4 * 3 * 4);
        rep = PLRepFromBitmap(gray, NO);
    }
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize([rep pixelsWide], [rep pixelsHigh])];
    [image addRepresentation:rep];
    [_memory setObject:image forKey:r.key];
    [[NSNotificationCenter defaultCenter] postNotificationName:PLThumbnailDidLoadNotification object:self
                                                      userInfo:@{@"photoID": @(r.photoID)}];
}

- (void)forgetPhoto:(PLPhoto *)photo
{
    NSInteger revision;
    for (revision = 0; revision <= photo.editRevision; revision++) {
        [_memory removeObjectForKey:[NSString stringWithFormat:@"%lld-%ld", (long long)photo.photoID, (long)revision]];
    }
    NSString *keep = photo.trashed ? nil : [_folder thumbnailOfPhoto:photo];
    for (NSString *path in [_folder thumbnailsOfPhotoID:photo.photoID]) {
        if (![path isEqual:keep]) {
            [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
        }
    }
    [_lock lock];
    if ([_sourceKey hasPrefix:[NSString stringWithFormat:@"%lld:", (long long)photo.photoID]]) {
        _sourceKey = nil;
        _source = nil;
    }
    [_lock unlock];
}

#pragma mark - Large pictures

- (void)renderPhoto:(PLPhoto *)photo edits:(PLEdits *)edits maxSide:(NSUInteger)side
            channel:(NSString *)channel completion:(void (^)(NSImage *image))completion
{
    [self render:photo edits:edits maxSide:side channel:channel makeRep:YES
      completion:^(PLBitmap *bitmap, NSBitmapImageRep *rep) {
        NSImage *image = nil;
        if (rep) {
            image = [[NSImage alloc] initWithSize:NSMakeSize([rep pixelsWide], [rep pixelsHigh])];
            [image addRepresentation:rep];
        }
        completion(image);
    }];
}

- (void)renderBitmapOfPhoto:(PLPhoto *)photo edits:(PLEdits *)edits maxSide:(NSUInteger)side
                    channel:(NSString *)channel completion:(void (^)(PLBitmap *bitmap))completion
{
    [self render:photo edits:edits maxSide:side channel:channel makeRep:NO
      completion:^(PLBitmap *bitmap, NSBitmapImageRep *rep) {
        completion(bitmap);
    }];
}

- (void)render:(PLPhoto *)photo edits:(PLEdits *)edits maxSide:(NSUInteger)side channel:(NSString *)channel
       makeRep:(BOOL)makeRep completion:(void (^)(PLBitmap *bitmap, NSBitmapImageRep *rep))completion
{
    edits = edits ?: photo.edits;
    [_lock lock];
    NSInteger generation = [_generations[channel] integerValue] + 1;
    _generations[channel] = @(generation);
    [_lock unlock];
    NSString *path = [_folder fileOfPhoto:photo];
    NSInteger orientation = photo.orientation;
    NSInteger width = photo.width;
    NSInteger height = photo.height;
    double fraction = MIN(NSWidth(edits.crop), NSHeight(edits.crop));
    NSUInteger reduce = PLReduceFactor((NSUInteger)MAX(width, height), side, fraction);
    NSString *sourceKey = [NSString stringWithFormat:@"%lld:%@:%lu", (long long)photo.photoID, path,
                                                     (unsigned long)reduce];
    __weak PLThumbnailCache *weakSelf = self;
    [_renderQueue addOperationWithBlock:^{
        PLThumbnailCache *cache = weakSelf;
        // A newer request on the channel makes this one unneeded
        if (cache == nil || ![cache isGeneration:generation ofChannel:channel]) {
            return;
        }
        PLBitmap *source = [cache sourceForKey:sourceKey path:path orientation:orientation reduce:reduce];
        PLBitmap *out = source ? PLBitmapRender(source, edits, side) : nil;
        NSBitmapImageRep *rep = out && makeRep ? PLRepFromBitmap(out, NO) : nil;
        PLOnMainThread(^{
            if (![weakSelf isGeneration:generation ofChannel:channel]) {
                return;
            }
            completion(out, rep);
        });
    }];
}

- (BOOL)isGeneration:(NSInteger)generation ofChannel:(NSString *)channel
{
    [_lock lock];
    BOOL current = [_generations[channel] integerValue] == generation;
    [_lock unlock];
    return current;
}

- (PLBitmap *)sourceForKey:(NSString *)key path:(NSString *)path orientation:(NSInteger)orientation
                    reduce:(NSUInteger)reduce
{
    [_lock lock];
    PLBitmap *cached = [_sourceKey isEqual:key] ? _source : nil;
    [_lock unlock];
    if (cached) {
        return cached;
    }
    PLBitmap *source = PLBitmapFromFile(path, orientation, reduce);
    [_lock lock];
    _sourceKey = source ? key : nil;
    _source = source;
    [_lock unlock];
    return source;
}

- (void)cancelAll
{
    [_lock lock];
    [_pending removeAllObjects];
    [_backgroundPending removeAllObjects];
    [_backgroundKeys removeAllObjects];
    [_pendingKeys removeAllObjects];
    [_lock unlock];
    [_thumbQueue cancelAllOperations];
    [_renderQueue cancelAllOperations];
}

@end
