/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The key under which a loaded record carries its hash. */
extern NSString *const DSPasswordHashKey;
/*
 * Kept in Users.plist by every save, true when the account has a hash, so
 * programs running as the user can tell without reading the hashes.
 */
extern NSString *const DSHasPasswordKey;

/*
 * Users.plist and the password hashes, read and written as one database.
 * Every process that resolves a name reads Users.plist, so it stays
 * world-readable and holds no hashes; they live in Passwords.plist next to
 * it, readable by root only (the passwd and master.passwd split), as a
 * dict of username to hash. nss_gershwin reads the same two files.
 */
@interface DSUserStore : NSObject

/*
 * `split` NO keeps the hashes inside Users.plist: NextBSD's own NSS module
 * (nss_directory_services) reads them from there.
 */
+ (instancetype)storeWithDirectory:(NSString *)directory
                    splitPasswords:(BOOL)split;

@property (nonatomic, readonly, copy) NSString *usersPath;
@property (nonatomic, readonly, copy) NSString *passwordsPath;

/*
 * The records by username, mutable all the way down. With `passwords`,
 * each record has its hash under DSPasswordHashKey: the one in
 * Passwords.plist, or one still left inside Users.plist by an older dscli,
 * which the next save moves out. A missing Users.plist is an empty
 * database; a file that exists but cannot be read or parsed is an error,
 * since saving over it would lose every account.
 */
- (NSMutableDictionary *)loadUsersWithPasswords:(BOOL)passwords
                                          error:(NSError **)error;

/*
 * Write both files, each replaced atomically with its mode set before it
 * becomes visible: Passwords.plist 0600 first, then Users.plist 0644
 * without hashes, with DSHasPasswordKey set from them.
 */
- (BOOL)saveUsers:(NSDictionary *)users error:(NSError **)error;

@end
