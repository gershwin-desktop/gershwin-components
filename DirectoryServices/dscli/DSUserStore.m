/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DSUserStore.h"

#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

NSString *const DSPasswordHashKey = @"passwordHash";
NSString *const DSHasPasswordKey = @"hasPassword";

static BOOL DSHasHash(NSDictionary *user)
{
    id hash = user[DSPasswordHashKey];
    return [hash isKindOfClass:[NSString class]] && [hash length] > 0;
}

/* The record with DSHasPasswordKey matching its hash. */
static NSMutableDictionary *DSMarkedRecord(NSDictionary *record)
{
    NSMutableDictionary *user = [NSMutableDictionary dictionaryWithDictionary:record];
    if (DSHasHash(user)) {
        user[DSHasPasswordKey] = @YES;
    } else {
        [user removeObjectForKey:DSHasPasswordKey];
    }
    return user;
}

static NSString *const DSPasswordsFileName = @"Passwords.plist";

static BOOL DSFail(NSError **error, int code, NSString *format, ...)
{
    if (error) {
        va_list ap;
        va_start(ap, format);
        NSString *text = [[NSString alloc] initWithFormat:format arguments:ap];
        va_end(ap);
        *error = [NSError errorWithDomain:NSPOSIXErrorDomain
                                     code:code
                                 userInfo:@{NSLocalizedDescriptionKey: text}];
    }
    return NO;
}

/*
 * The new file gets its mode while it is still a private temporary, so a
 * hash is never readable for an instant, whatever the umask, and readers
 * see either the old or the new file (nss_gershwin notices the new inode).
 */
static BOOL DSReplaceFile(NSString *path, NSData *data, mode_t mode,
                          NSError **error)
{
    NSString *tmpl = [[path stringByDeletingLastPathComponent]
        stringByAppendingPathComponent:
            [NSString stringWithFormat:@".%@.XXXXXX", [path lastPathComponent]]];
    char *tmp = strdup([tmpl fileSystemRepresentation]);
    if (tmp == NULL) {
        return DSFail(error, ENOMEM, @"Out of memory");
    }
    int fd = mkstemp(tmp);
    if (fd == -1) {
        int e = errno;
        free(tmp);
        return DSFail(error, e, @"Cannot create a file next to %@: %s",
                      path, strerror(e));
    }

    const char *bytes = [data bytes];
    size_t left = [data length];
    int e = 0;
    if (fchmod(fd, mode) == -1) {
        e = errno;
    }
    while (e == 0 && left > 0) {
        ssize_t n = write(fd, bytes, left);
        if (n == -1 && errno == EINTR) {
            continue;
        }
        if (n <= 0) {
            e = (n == -1) ? errno : EIO;
            break;
        }
        bytes += n;
        left -= (size_t)n;
    }
    if (e == 0 && fsync(fd) == -1) {
        e = errno;
    }
    if (close(fd) == -1 && e == 0) {
        e = errno;
    }
    if (e == 0 && rename(tmp, [path fileSystemRepresentation]) == -1) {
        e = errno;
    }
    if (e != 0) {
        (void)unlink(tmp);
        free(tmp);
        return DSFail(error, e, @"Cannot write %@: %s", path, strerror(e));
    }
    free(tmp);
    return YES;
}

/* nil and *error when the file exists but does not hold a dictionary. */
static NSDictionary *DSReadDictionary(NSString *path, BOOL *missing,
                                      NSError **error)
{
    *missing = NO;
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (data == nil) {
        if (access([path fileSystemRepresentation], F_OK) == -1 &&
            errno == ENOENT) {
            *missing = YES;
            return @{};
        }
        int e = errno;
        DSFail(error, e, @"Cannot read %@: %s", path, strerror(e));
        return nil;
    }
    id plist = [NSPropertyListSerialization
        propertyListWithData:data
                     options:NSPropertyListImmutable
                      format:NULL
                       error:NULL];
    if (![plist isKindOfClass:[NSDictionary class]]) {
        DSFail(error, EINVAL, @"%@ is not a property list dictionary", path);
        return nil;
    }
    return plist;
}

static NSData *DSSerialize(NSDictionary *dict, NSString *path, NSError **error)
{
    NSError *problem = nil;
    NSData *data = [NSPropertyListSerialization
        dataWithPropertyList:dict
                      format:NSPropertyListXMLFormat_v1_0
                     options:0
                       error:&problem];
    if (data == nil) {
        DSFail(error, EINVAL, @"Cannot serialize %@: %@", path,
               [problem localizedDescription]);
    }
    return data;
}

@implementation DSUserStore
{
    BOOL _split;
}

@synthesize usersPath = _usersPath;
@synthesize passwordsPath = _passwordsPath;

+ (instancetype)storeWithDirectory:(NSString *)directory
                    splitPasswords:(BOOL)split
{
    DSUserStore *store = [[self alloc] init];
    store->_usersPath = [[directory stringByAppendingPathComponent:@"Users.plist"] copy];
    store->_passwordsPath = [[directory stringByAppendingPathComponent:DSPasswordsFileName] copy];
    store->_split = split;
#if !__has_feature(objc_arc)
    [store autorelease];
#endif
    return store;
}

#if !__has_feature(objc_arc)
- (void)dealloc
{
    [_usersPath release];
    [_passwordsPath release];
    [super dealloc];
}
#endif

- (NSMutableDictionary *)loadUsersWithPasswords:(BOOL)passwords
                                          error:(NSError **)error
{
    BOOL missing;
    NSDictionary *stored = DSReadDictionary(_usersPath, &missing, error);
    if (stored == nil) {
        return nil;
    }
    NSDictionary *hashes = @{};
    if (passwords && _split) {
        hashes = DSReadDictionary(_passwordsPath, &missing, error);
        if (hashes == nil) {
            return nil;
        }
    }

    NSMutableDictionary *users = [NSMutableDictionary dictionary];
    for (NSString *name in stored) {
        id record = stored[name];
        if (![record isKindOfClass:[NSDictionary class]]) {
            continue;
        }
        NSMutableDictionary *user = [NSMutableDictionary dictionaryWithDictionary:record];
        id hash = hashes[name];
        if ([hash isKindOfClass:[NSString class]] && [hash length] > 0) {
            user[DSPasswordHashKey] = hash;
        } else if (!passwords) {
            [user removeObjectForKey:DSPasswordHashKey];
        }
        users[name] = user;
    }
    return users;
}

- (BOOL)saveUsers:(NSDictionary *)users error:(NSError **)error
{
    NSMutableDictionary *public = [NSMutableDictionary dictionary];
    NSMutableDictionary *hashes = [NSMutableDictionary dictionary];
    for (NSString *name in users) {
        NSMutableDictionary *user = DSMarkedRecord(users[name]);
        if (_split) {
            if (DSHasHash(user)) {
                hashes[name] = user[DSPasswordHashKey];
            }
            [user removeObjectForKey:DSPasswordHashKey];
        }
        public[name] = user;
    }
    if (!_split) {
        NSData *data = DSSerialize(public, _usersPath, error);
        return data != nil && DSReplaceFile(_usersPath, data, 0644, error);
    }

    /* Hashes first: a failure in between leaves them in the old Users.plist
     * at worst, never lost. */
    NSData *hashData = DSSerialize(hashes, _passwordsPath, error);
    if (hashData == nil || !DSReplaceFile(_passwordsPath, hashData, 0600, error)) {
        return NO;
    }
    NSData *userData = DSSerialize(public, _usersPath, error);
    return userData != nil && DSReplaceFile(_usersPath, userData, 0644, error);
}

@end
