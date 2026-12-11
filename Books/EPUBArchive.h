/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/**
 * An EPUB's ZIP container, read in memory: nothing is unpacked to disk and
 * no outside program is needed.  Each file is inflated (zlib) the first
 * time it is asked for.
 *
 * The rest of the reader works with paths.  An archive therefore lives
 * under a root path that is never created on disk, and
 * EPUBContentData() answers a path below any open archive's root from
 * that archive, and any other path from the disk.
 */
@interface EPUBArchive : NSObject

/// Reads the container's directory; nil, with an error, when it is not a
/// ZIP file, or holds a name that would leave the container.
+ (instancetype)archiveWithData:(NSData *)data error:(NSError **)error;

/// The paths of the files, relative to the container ("META-INF/container.xml").
@property (nonatomic, readonly) NSArray<NSString *> *paths;

/// A file's contents, or nil when the container has no such file or it
/// cannot be inflated.
- (NSData *)dataForPath:(NSString *)relativePath;

/// Whether the container has the file, without inflating it.
- (BOOL)hasPath:(NSString *)relativePath;

/// Makes the archive answer EPUBContentData() below root until it is
/// unregistered or deallocated.
- (void)registerAtRoot:(NSString *)root;
- (void)unregister;
@property (nonatomic, readonly, copy) NSString *root;

@end

/// The contents of a file of an open EPUB (a path below a registered
/// archive's root), or else of a file on disk.
NSData *EPUBContentData(NSString *path);

/// Whether EPUBContentData() would find the file, without reading it.
BOOL EPUBContentExists(NSString *path);
