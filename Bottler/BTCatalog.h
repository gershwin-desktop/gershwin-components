/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/*
 * How the winget server is organized (seen on 2026-12-22):
 *
 * https://cdn.winget.microsoft.com/cache/source2.msix is a zip that holds
 * Public/index.db, an SQLite database, version 2.x of the format.  It has one
 * row for each program with its newest version, but neither addresses nor the
 * type of installer.
 *
 * packages.hash is the SHA-256 of
 *   cache/packages/<id>/<first 8 digits of the hash>/versionData.mszyml
 * a compressed YAML file with all versions of the program, newest first, and
 * for each the path below cache/ and the SHA-256 of its merged manifest.
 *
 * So index, version list, manifest and installer are chained by checksums,
 * and two small files lead from the index to the installer.  The same
 * manifests lie on GitHub (BTManifest builds those addresses), but as three
 * or more files, without checksums, and only for as long as the version in a
 * cached index is still there.  Prefer the chain.
 */

extern NSString * const BTCatalogErrorDomain;

typedef enum
{
    BTCatalogErrorCannotRead = 1,
    /** Not in a form this class knows. */
    BTCatalogErrorFormat,
    /** Data does not have the checksum it should have. */
    BTCatalogErrorChecksum
} BTCatalogErrorCode;

/** One version of a program and where its manifest is. */
@interface BTCatalogVersion : NSObject
{
    NSString *_version;
    NSURL *_manifestURL;
    NSString *_manifestSHA256;
}

@property (nonatomic, readonly) NSString *version;
/** The merged manifest, for BTManifest's manifestWithData:error:. */
@property (nonatomic, readonly) NSURL *manifestURL;
/** Lower-case hexadecimal digits. */
@property (nonatomic, readonly) NSString *manifestSHA256;
/** Whether data is the manifest that is meant. */
- (BOOL)checkManifest:(NSData *)data error:(NSError **)error;

@end

@interface BTCatalogEntry : NSObject
{
    NSString *_identifier;
    NSString *_name;
    NSString *_version;
    NSString *_moniker;
    NSArray *_tags;
    NSString *_versionListSHA256;
}

@property (nonatomic, readonly) NSString *identifier;
@property (nonatomic, readonly) NSString *name;
/** The newest one. */
@property (nonatomic, readonly) NSString *version;
/** A short name, or nil. */
@property (nonatomic, readonly) NSString *moniker;
/** Lower case, sorted; often empty. */
@property (nonatomic, readonly) NSArray *tags;
/** A driver or runtime, going by the tags. */
- (BOOL)isComponent;

@property (nonatomic, readonly) NSString *versionListSHA256;
/** The compressed list of all versions. */
- (NSURL *)versionListURL;
/** Reads what versionListURL gave: BTCatalogVersion objects, newest first. */
- (NSArray *)versionsWithData:(NSData *)data error:(NSError **)error;

@end

/** The programs winget knows. */
@interface BTCatalog : NSObject
{
    NSArray *_entries;
    NSArray *_programs;
    NSDictionary *_byIdentifier;
}

/** Takes the database out of a downloaded source2.msix and writes it to path. */
+ (BOOL)extractIndexFromPackage:(NSString *)package toPath:(NSString *)path error:(NSError **)error;
/** Reads the whole database into memory and closes it. */
+ (instancetype)catalogWithIndexPath:(NSString *)path error:(NSError **)error;

/** All, sorted by name. */
@property (nonatomic, readonly) NSArray *entries;
/** Those that are not components: what a list shows. */
@property (nonatomic, readonly) NSArray *programs;
/** Case does not matter; components are found too, others depend on them. */
- (BTCatalogEntry *)entryWithIdentifier:(NSString *)identifier;

@end
