/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The bundled zsync2-update program. Every call waits for it, so call from a
   background thread; -cancel may come from any thread. */
@interface AUHelper : NSObject

- (instancetype)initWithPath:(NSString *)path;

@property (nonatomic, readonly) NSString *path;

/* The body of a document on the web. */
- (NSData *)fetchURLString:(NSString *)urlString error:(NSError **)error;

/* Lower-case hexadecimal digest; ranges are NSValues with NSRanges that are
   read as zeros. */
- (NSString *)sha1OfFile:(NSString *)path error:(NSError **)error;
- (NSString *)sha256OfFile:(NSString *)path zeroing:(NSArray *)ranges error:(NSError **)error;

/* Builds the new file in the directory from the control file, the data at
   url and the seed (nil for none). Answers the path of the new file. stage
   is told as "reading", "downloading" and "verifying" are reached. */
- (NSString *)updateWithControlFile:(NSString *)zsyncPath
                          URLString:(NSString *)url
                          directory:(NSString *)directory
                               seed:(NSString *)seed
                              stage:(void (^)(NSString *stage))stage
                           progress:(void (^)(double fraction, long long length))progress
                                log:(void (^)(NSString *line))log
                              error:(NSError **)error;

/* Ends a running program; calls made after this fail at once. */
- (void)cancel;
- (BOOL)isCanceled;

@end
