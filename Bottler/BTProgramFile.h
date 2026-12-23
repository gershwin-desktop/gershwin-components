/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#include <stdint.h>

extern NSString * const BTProgramFileErrorDomain;

typedef NS_ENUM(NSInteger, BTProgramFileError) {
    BTProgramFileErrorCannotRead = 1,
    /** Not a Windows or DOS program at all. */
    BTProgramFileErrorNotAProgram,
    /** A program for DOS or 16-bit Windows. */
    BTProgramFileErrorSixteenBit,
    /** A Windows program whose headers point outside the file. */
    BTProgramFileErrorDamaged
};

typedef NS_ENUM(NSInteger, BTArchitecture) {
    BTArchitectureUnknown = 0,
    BTArchitectureX86,
    BTArchitectureX86_64,
    BTArchitectureARM64
};

typedef NS_ENUM(NSInteger, BTProgramKind) {
    BTProgramKindOther = 0,
    BTProgramKindWindowed,
    BTProgramKindConsole,
    BTProgramKindLibrary,
    BTProgramKindDriver
};

/** "x86", "x86_64", "arm64" or "unknown". */
NSString *BTArchitectureName(BTArchitecture architecture);

/** Finds the picture that an entry of an icon's directory names. */
typedef BOOL (^BTIconPictureFinder)(const uint8_t *entry, const uint8_t **bytes, uint32_t *size);
/**
 * The largest readable picture of one icon as PNG, or nil.  The directory
 * lists its pictures, in a program (entries of 14 bytes) as in an .ico file
 * (16 bytes).
 */
NSData *BTLargestIconPNG(const uint8_t *directory, uint64_t length, uint32_t entrySize, BTIconPictureFinder find);

/**
 * What the headers of a Windows program file (.exe, .dll, .ocx) say.
 *
 * The file is mapped while it is read and never loaded as a whole.  Nothing
 * in it is trusted: a damaged table ends that table and sets isDamaged, it
 * never raises or allocates by a size the file claims.
 */
@interface BTProgramFile : NSObject
{
    NSString *_path;
    NSData *_data;
    BTArchitecture _architecture;
    BTProgramKind _kind;
    NSArray *_importedNames;
    NSArray *_delayedNames;
    NSDictionary *_versionStrings;
    NSString *_numericFileVersion;
    NSString *_executionLevel;
    NSString *_runtimeVersion;
    BOOL _isDotNet;
    BOOL _isILOnly;
    BOOL _requires32Bit;
    BOOL _prefers32Bit;
    BOOL _isDamaged;
}

+ (instancetype)programFileWithPath:(NSString *)path error:(NSError **)error;
+ (instancetype)programFileWithData:(NSData *)data error:(NSError **)error;

@property (nonatomic, readonly) NSString *path;
@property (nonatomic, readonly) BTArchitecture architecture;
@property (nonatomic, readonly) BTProgramKind kind;

/**
 * Lower-case names with extension, each once, in the order of the file; for a
 * program in Visual Basic also the controls it names, which it cannot start
 * without either.
 */
@property (nonatomic, readonly) NSArray *importedNames;
/** The same for libraries loaded only when one of their functions is called. */
@property (nonatomic, readonly) NSArray *delayedNames;

@property (nonatomic, readonly) BOOL isDotNet;
/** NO for a .NET file that carries machine code of its own. */
@property (nonatomic, readonly) BOOL isILOnly;
@property (nonatomic, readonly) BOOL requires32Bit;
@property (nonatomic, readonly) BOOL prefers32Bit;
/** Runtime version of a .NET file, such as "v4.0.30319". */
@property (nonatomic, readonly) NSString *runtimeVersion;

/** All strings of the version resource by their key. */
@property (nonatomic, readonly) NSDictionary *versionStrings;
@property (nonatomic, readonly) NSString *productName;
@property (nonatomic, readonly) NSString *fileDescription;
@property (nonatomic, readonly) NSString *companyName;
@property (nonatomic, readonly) NSString *productVersion;
@property (nonatomic, readonly) NSString *fileVersion;
/** "a.b.c.d" of the fixed part of the version resource. */
@property (nonatomic, readonly) NSString *numericFileVersion;

/** "asInvoker", "highestAvailable", "requireAdministrator" or nil. */
@property (nonatomic, readonly) NSString *executionLevel;

/** YES when a table was cut short because it points outside the file. */
@property (nonatomic, readonly) BOOL isDamaged;

/**
 * The largest readable picture of the first icon as PNG, or nil.  Read on
 * each call, because most callers never need it.
 */
- (NSData *)iconPNGData;
/** The same for any icon: its place, or below zero its resource number. */
- (NSData *)iconPNGDataAtIndex:(int)index;

@end
