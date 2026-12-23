/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/**
 * Lets one Bottler at a time change a folder they all share.  Ends with the
 * object or with the process, so nothing is ever left locked.
 */
@interface BTFolderLock : NSObject
{
    int _file;
}

/**
 * Waits for its turn, and asks now and then whether to go on; keepWaiting
 * may be nil.  The folder is made when it is missing.
 */
+ (instancetype)lockForFolder:(NSString *)folder
                  keepWaiting:(BOOL (^)(void))keepWaiting
                        error:(NSError **)error;

/** Lets the next one in, at once instead of when the object goes. */
- (void)unlock;

@end
