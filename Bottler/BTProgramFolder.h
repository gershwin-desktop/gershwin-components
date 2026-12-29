/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTProgramFile.h"

/** A library that the files of a folder ask for and nobody has. */
@interface BTMissingFile : NSObject
{
    NSString *_fileName;
    BTArchitecture _architecture;
    NSArray *_loadedBy;
    NSArray *_delayedBy;
    BOOL _isNeededByProgram;
}

@property (nonatomic, readonly) NSString *fileName;
@property (nonatomic, readonly) BTArchitecture architecture;
/** Paths, relative to the folder, that cannot load without it. */
@property (nonatomic, readonly) NSArray *loadedBy;
/** Paths that need it only once one of its functions is called. */
@property (nonatomic, readonly) NSArray *delayedBy;
/** YES when nothing asks for it at load. */
- (BOOL)isOnlyDelayed;
/**
 * YES when a program (.exe) of the folder cannot start without it, by
 * itself or through the libraries it loads.  NO for a plug-in that may
 * never be loaded.
 */
@property (nonatomic, readonly) BOOL isNeededByProgram;

@end

/** The program files of a folder and what they lack. */
@interface BTProgramFolder : NSObject
{
    NSString *_path;
    NSDictionary *_files;
    NSDictionary *_unreadable;
    NSDictionary *_pathsByName;
    NSMutableDictionary *_otherFiles;
}

/** Reads every .exe, .dll and .ocx below the folder; links are not followed. */
+ (instancetype)folderWithPath:(NSString *)path error:(NSError **)error;

@property (nonatomic, readonly) NSString *path;
/** BTProgramFile by path relative to the folder. */
@property (nonatomic, readonly) NSDictionary *files;
/** NSError by relative path, for files that are no program of today. */
@property (nonatomic, readonly) NSDictionary *unreadable;
/** Relative paths of the .exe files, sorted. */
- (NSArray *)programPaths;

/**
 * Leaves out what the folder brings along for the same architecture, what
 * the system folders of the prefix hold (nil: no prefix), what lies in the
 * search folders, api-ms-*, ext-ms-* and what this Wine has.  wineFolder is the one with x86_64-windows and
 * i386-windows inside.  Sorted by architecture, then by name; nil with an
 * error when the Wine folder cannot be read.
 */
- (NSArray *)missingFilesWithWineFolder:(NSString *)wineFolder
                                 prefix:(NSString *)prefix
                          searchFolders:(NSArray *)searchFolders
                                  error:(NSError **)error;

/** Lower-case names of the files this Wine has for programs of a kind. */
+ (NSSet *)namesInWineFolder:(NSString *)wineFolder architecture:(BTArchitecture)architecture error:(NSError **)error;

@end
