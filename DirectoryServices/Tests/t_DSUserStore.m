/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The users database dscli writes: hashes only in the root-only
 * Passwords.plist, both files' modes, moving hashes out of an older
 * Users.plist, and refusing to load what cannot be read. Runs in a
 * scratch directory, never on the real database. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "DSUserStore.h"

#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

static mode_t ModeOf(NSString *path)
{
    struct stat st;
    if (stat([path fileSystemRepresentation], &st) == -1) {
        return (mode_t)-1;
    }
    return st.st_mode & 07777;
}

static NSDictionary *Read(NSString *path)
{
    return [NSDictionary dictionaryWithContentsOfFile:path];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    char tmpl[] = "/tmp/t_DSUserStore.XXXXXX";
    if (mkdtemp(tmpl) == NULL) {
        return 2;
    }
    NSString *dir = [NSString stringWithUTF8String:tmpl];
    /* The modes must not depend on who runs dscli. */
    umask(0);

    START_SET("DSUserStore")

    DSUserStore *store = [DSUserStore storeWithDirectory:dir splitPasswords:YES];
    NSError *error = nil;
    NSMutableDictionary *users = [store loadUsersWithPasswords:YES error:&error];
    PASS(users != nil && [users count] == 0, "a missing Users.plist is an empty database");

    users[@"jane"] = [NSMutableDictionary dictionaryWithDictionary:
        @{@"username": @"jane", @"uid": @1001, @"passwordHash": @"$6$s$jane"}];
    users[@"admin"] = [NSMutableDictionary dictionaryWithDictionary:
        @{@"username": @"admin", @"uid": @5000, @"noPassword": @YES}];
    PASS([store saveUsers:users error:&error], "the database is saved");

    NSDictionary *public = Read([store usersPath]);
    PASS(public[@"jane"] != nil && public[@"jane"][@"passwordHash"] == nil,
         "Users.plist holds no hash");
    PASS_EQUAL(public[@"jane"][@"uid"], @1001, "Users.plist keeps the record");
    PASS_EQUAL(public[@"jane"][DSHasPasswordKey], @YES,
               "Users.plist says that jane has a password");
    PASS(public[@"admin"][DSHasPasswordKey] == nil,
         "Users.plist says nothing of a password admin does not have");
    PASS_EQUAL(Read([store passwordsPath]), (@{@"jane": @"$6$s$jane"}),
               "Passwords.plist holds the hash, only for accounts that have one");
    PASS(ModeOf([store passwordsPath]) == 0600, "Passwords.plist is 0600");
    PASS(ModeOf([store usersPath]) == 0644, "Users.plist is 0644");

    users = [store loadUsersWithPasswords:YES error:&error];
    PASS_EQUAL(users[@"jane"][@"passwordHash"], @"$6$s$jane",
               "loading merges the hash back into the record");
    users = [store loadUsersWithPasswords:NO error:&error];
    PASS(users[@"jane"] != nil && users[@"jane"][@"passwordHash"] == nil,
         "without passwords the records carry no hash");

    /* Clearing the hash clears the mark too. */
    users = [store loadUsersWithPasswords:YES error:&error];
    [users[@"jane"] removeObjectForKey:DSPasswordHashKey];
    [store saveUsers:users error:&error];
    PASS(Read([store usersPath])[@"jane"][DSHasPasswordKey] == nil,
         "a cleared password clears hasPassword");
    PASS_EQUAL(Read([store passwordsPath]), @{}, "and its hash is gone");

    /* An older dscli left a hash in a world-readable Users.plist. */
    NSDictionary *legacy = @{@"bob": @{@"username": @"bob", @"uid": @1002,
                                       @"passwordHash": @"$6$s$bob"}};
    [legacy writeToFile:[store usersPath] atomically:YES];
    chmod([[store usersPath] fileSystemRepresentation], 0666);
    users = [store loadUsersWithPasswords:YES error:&error];
    PASS_EQUAL(users[@"bob"][@"passwordHash"], @"$6$s$bob",
               "a hash left in Users.plist is still known");
    PASS([store saveUsers:users error:&error], "saving migrates it");
    PASS(Read([store usersPath])[@"bob"][@"passwordHash"] == nil,
         "after migration Users.plist holds no hash");
    PASS_EQUAL(Read([store passwordsPath]), (@{@"bob": @"$6$s$bob"}),
               "after migration the hash is in Passwords.plist, jane's is gone");
    PASS(ModeOf([store usersPath]) == 0644, "migration resets the mode of Users.plist");

    /* Passwords.plist wins over a stale hash in Users.plist. */
    [@{@"bob": @{@"uid": @1002, @"passwordHash": @"$6$old$bob"}}
        writeToFile:[store usersPath] atomically:YES];
    users = [store loadUsersWithPasswords:YES error:&error];
    PASS_EQUAL(users[@"bob"][@"passwordHash"], @"$6$s$bob",
               "Passwords.plist wins over Users.plist");

    /* What cannot be read is an error, never an empty database. */
    [@"<plist><dict><key>x</key>" writeToFile:[store usersPath] atomically:YES
                                     encoding:NSUTF8StringEncoding error:NULL];
    error = nil;
    PASS([store loadUsersWithPasswords:NO error:&error] == nil && error != nil,
         "an unparsable Users.plist is an error");
    [legacy writeToFile:[store usersPath] atomically:YES];
    if (geteuid() != 0) {
        chmod([[store passwordsPath] fileSystemRepresentation], 0);
        error = nil;
        PASS([store loadUsersWithPasswords:YES error:&error] == nil && error != nil,
             "an unreadable Passwords.plist is an error when hashes are wanted");
        PASS([store loadUsersWithPasswords:NO error:&error] != nil,
             "listing needs no hashes");
        chmod([[store passwordsPath] fileSystemRepresentation], 0600);
    }

    /* NextBSD: its own NSS module reads the hashes from Users.plist. */
    NSString *nextDir = [dir stringByAppendingPathComponent:@"nextbsd"];
    [[NSFileManager defaultManager] createDirectoryAtPath:nextDir
                              withIntermediateDirectories:NO
                                               attributes:nil
                                                    error:NULL];
    DSUserStore *unsplit = [DSUserStore storeWithDirectory:nextDir splitPasswords:NO];
    NSDictionary *nextUsers = @{@"jane": @{@"uid": @1001, @"passwordHash": @"$6$s$jane"}};
    PASS([unsplit saveUsers:nextUsers error:&error], "an unsplit database is saved");
    PASS_EQUAL(Read([unsplit usersPath])[@"jane"][@"passwordHash"], @"$6$s$jane",
               "unsplit, the hash stays in Users.plist");
    PASS(![[NSFileManager defaultManager] fileExistsAtPath:[unsplit passwordsPath]],
         "unsplit, no Passwords.plist is written");

    END_SET("DSUserStore")

    [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
    [pool release];
    return 0;
}
