/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BWIconLoader.h"
#import "BWCachedDownload.h"

@implementation BWIconLoader {
    NSString *_directory;
    NSMutableDictionary *_images;
    NSMutableSet *_requested;
    NSOperationQueue *_queue;
}

- (instancetype)initWithCacheDirectory:(NSString *)directory
{
    if ((self = [super init])) {
        _directory = [directory copy];
        _images = [NSMutableDictionary new];
        _requested = [NSMutableSet new];
        _queue = [NSOperationQueue new];
        /* A list shows a screenful at once; more only crowds the server. */
        [_queue setMaxConcurrentOperationCount:4];
        [[NSFileManager defaultManager] createDirectoryAtPath:_directory
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:NULL];
    }
    return self;
}

- (void)dealloc
{
    [_didLoad release];
    [_directory release];
    [_images release];
    [_requested release];
    [_queue release];
    [super dealloc];
}

/* Addresses hold characters and lengths a file name cannot, hence a checksum
   of the address (FNV-1a, 64 bit; -hash may differ between versions). */
- (NSString *)cachePathForURLString:(NSString *)urlString
{
    unsigned long long sum = 14695981039346656037ULL;
    for (const char *byte = [urlString UTF8String]; *byte != '\0'; byte++) {
        sum = (sum ^ (unsigned char)*byte) * 1099511628211ULL;
    }
    return [_directory stringByAppendingPathComponent:
        [NSString stringWithFormat:@"%016llx", sum]];
}

- (void)loadFileForURLString:(NSString *)urlString
{
    NSData *data = [NSData dataWithContentsOfFile:[self cachePathForURLString:urlString]];
    if (data == nil) {
        return;
    }
    NSImage *image = [[NSImage alloc] initWithData:data];
    if (image != nil) {
        [_images setObject:image forKey:urlString];
        [image release];
    }
}

- (void)downloadDidStore:(NSString *)urlString
{
    [self loadFileForURLString:urlString];
    if (_didLoad) {
        _didLoad();
    }
}

- (NSImage *)iconForURLString:(NSString *)urlString
{
    if ([urlString length] == 0) {
        return nil;
    }
    if (![_requested containsObject:urlString]) {
        [_requested addObject:urlString];
        [self loadFileForURLString:urlString];
        NSString *cachePath = [self cachePathForURLString:urlString];
        [_queue addOperationWithBlock:^{
            NSString *error = nil;
            BWDownloadResult result = [BWCachedDownload
                downloadURLString:urlString
                      toCachePath:cachePath
                        validator:^BOOL(NSString *path) {
                return [[NSBitmapImageRep imageRepsWithData:
                            [NSData dataWithContentsOfFile:path]] count] > 0;
            }
                     errorMessage:&error];
            if (result == BWDownloadStored) {
                [self performSelectorOnMainThread:@selector(downloadDidStore:)
                                       withObject:urlString
                                    waitUntilDone:NO];
            } else if (result == BWDownloadFailed) {
                NSLog(@"Icon %@: %@", urlString, error);
            }
        }];
    }
    return [_images objectForKey:urlString];
}

@end
