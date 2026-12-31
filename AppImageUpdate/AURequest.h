/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* What to update, worked out from the file the user chose: an AppImage, a
   .zsync file, or a file a .zsync file beside it describes. */
@interface AURequest : NSObject

/* The file the user chose. */
@property (nonatomic, readonly) NSString *path;
/* The file that is updated: the one there now, or the one the .zsync file
   names. */
@property (nonatomic, readonly) NSString *targetPath;
/* The folder the new file goes into. */
@property (nonatomic, readonly) NSString *directory;
/* The file there now whose data is reused; nil when there is none yet. */
@property (nonatomic, readonly) NSString *seedPath;
/* The control file beside the file; nil when the AppImage says where the
   control file is. */
@property (nonatomic, readonly) NSString *zsyncPath;
/* The update information of the AppImage, nil when zsyncPath is used. */
@property (nonatomic, readonly) NSString *updateInformation;

/* The extensions the open panel offers. It compares them exactly, so both
   spellings in use are listed. */
+ (NSArray *)chosenFileTypes;

+ (instancetype)requestForPath:(NSString *)path error:(NSError **)error;

/* The name shown for a file. */
+ (NSString *)displayNameOfFile:(NSString *)path;

/* Whether the user is offered to open or show the updated file; an ISO image
   is written to a disk or booted, not opened. */
+ (BOOL)offersToOpenFile:(NSString *)path;

/* The name shown for the request. */
- (NSString *)displayName;

@end
