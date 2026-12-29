/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/**
 * The folder of a program that needs no installer, when other program files
 * lie beside it: many such programs come as a folder and do not work without
 * the rest of it.
 */
@interface BTProgramNeighbors : NSObject
{
    NSString *_folder;
    NSUInteger _fileCount;
    long long _size;
}

/**
 * nil when nothing speaks for the folder: the file is an installer, only
 * documents or installers lie beside it, or the folder holds the home folder
 * of the person.
 */
+ (instancetype)neighborsOfProgramAtPath:(NSString *)path;
+ (instancetype)neighborsOfProgramAtPath:(NSString *)path home:(NSString *)home;

@property (nonatomic, readonly) NSString *folder;
/** All files of the folder, with the program and with those in folders inside. */
@property (nonatomic, readonly) NSUInteger fileCount;
/** Bytes. */
@property (nonatomic, readonly) long long size;

@end
