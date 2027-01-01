/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The file the loader reads to choose the system it starts. Its first line
   names the ISO image; the loader cannot change a file's size, so the file is
   always padded to fileSize bytes, or a choice made in its picker is not kept. */
@interface AUBootChoice : NSObject

+ (NSString *)bootFilePath;
+ (NSUInteger)fileSize;

/* Whether the ISO image at the path has an El Torito boot catalog, the
   standard way an ISO 9660 image says it boots. */
+ (BOOL)hasBootCatalogAtPath:(NSString *)path;

/* The machine the UEFI boot images of the ISO image are built for ("x86_64"
   or "aarch64"), read from their PE headers. nil when there are none, or when
   they name more than one machine. */
+ (NSString *)machineOfBootImagesAtPath:(NSString *)path;

/* The machine this system runs, in the same names as machineOfBootImagesAtPath. */
+ (NSString *)runningMachine;

/* Whether an updated image at the path can be the system of the next restart:
   an ISO image with a boot catalog, on the same volume as the boot file, for the
   machine that runs. */
+ (BOOL)offersChoiceForImageAtPath:(NSString *)path;

/* The path as seen from the top of the image's own partition, starting with a
   slash. nil when the image cannot be found. */
+ (NSString *)pathFromTopOfVolumeForPath:(NSString *)path;

/* The boot file's contents for the image: its path, then line breaks up to
   fileSize bytes. nil with the error when the path does not fit. */
+ (NSData *)fileContentsForImagePath:(NSString *)path error:(NSError **)error;

@end
