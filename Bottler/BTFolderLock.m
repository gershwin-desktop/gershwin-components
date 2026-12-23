/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTFolderLock.h"

#include <errno.h>
#include <fcntl.h>
#include <sys/file.h>
#include <unistd.h>

@implementation BTFolderLock

+ (instancetype)lockForFolder:(NSString *)folder
                  keepWaiting:(BOOL (^)(void))keepWaiting
                        error:(NSError **)error
{
    if (![[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES
                                                    attributes:nil error:error]) {
        return nil;
    }
    BTFolderLock *lock = [[[self alloc] init] autorelease];
    const char *path = [[folder stringByAppendingPathComponent:@".lock"] fileSystemRepresentation];
    /* Programs started meanwhile must not hold it any longer than this one. */
    lock->_file = open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0600);
    while (lock->_file >= 0) {
        if (flock(lock->_file, LOCK_EX | LOCK_NB) == 0) {
            return lock;
        }
        if (errno != EWOULDBLOCK && errno != EINTR) {
            break;
        }
        if (keepWaiting != nil && !keepWaiting()) {
            errno = ECANCELED;
            break;
        }
        [NSThread sleepForTimeInterval:0.1];
    }
    if (error != NULL) {
        *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno
                                 userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithUTF8String:strerror(errno)]}];
    }
    return nil;
}

- (id)init
{
    self = [super init];
    if (self != nil) {
        _file = -1;
    }
    return self;
}

- (void)unlock
{
    if (_file >= 0) {
        close(_file);
        _file = -1;
    }
}

- (void)dealloc
{
    [self unlock];
    [super dealloc];
}

@end
