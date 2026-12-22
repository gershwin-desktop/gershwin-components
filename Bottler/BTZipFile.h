/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

extern NSString * const BTZipFileErrorDomain;

typedef NS_ENUM(NSInteger, BTZipFileError) {
    BTZipFileErrorCannotRead = 1,
    /** Damaged, encrypted or packed in a way this class does not know. */
    BTZipFileErrorFormat,
    BTZipFileErrorCannotWrite
};

/**
 * A zip file from anywhere: nothing in it is trusted.  Names that would
 * leave the folder it is unpacked into are an error, checksums are compared,
 * and no file gets longer than the directory says.
 */
@interface BTZipFile : NSObject
{
    int _file;
    long long _fileSize;
    NSArray *_entries;
}

/** Reads the directory only. */
+ (instancetype)zipFileWithPath:(NSString *)path error:(NSError **)error;
/** YES when the file begins like a zip with something in it. */
+ (BOOL)isZipFileAtPath:(NSString *)path;

/** The names of the files, with "/" between folders; folders are left out. */
- (NSArray *)names;
/** Bytes of all files when they are unpacked. */
- (long long)unpackedSize;

/** Unpacks one file; what is at path stays when it fails. */
- (BOOL)extractName:(NSString *)name toPath:(NSString *)path error:(NSError **)error;
/** Unpacks all into a folder, which has to be new. */
- (BOOL)extractToFolder:(NSString *)folder error:(NSError **)error;

@end
