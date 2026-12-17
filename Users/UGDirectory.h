/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/*
 * The accounts and groups of Directory Services as the pane shows them,
 * built from the records of Users.plist and Groups.plist (name -> record).
 * Read only: every change goes through dscli. Foundation only.
 */

#ifndef UG_DIRECTORY_H
#define UG_DIRECTORY_H

#import <Foundation/Foundation.h>

/* The group whose members may administer the computer (dscli --admin). */
extern NSString *const UGAdminGroupName;

/* dscli refuses to delete this account. */
extern NSString *const UGBuiltInAdminName;

typedef NS_ENUM(NSInteger, UGPasswordState) {
    /* The account has a password. */
    UGPasswordSet,
    /* noPassword: the account logs in without typing a password. */
    UGPasswordNone,
    /* Neither: nobody can log in to the account. */
    UGPasswordMissing
};

@interface UGUser : NSObject
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) NSString *realName;   /* never nil */
@property (nonatomic, readonly) NSInteger uid;
@property (nonatomic, readonly) NSInteger gid;
@property (nonatomic, readonly) UGPasswordState passwordState;
/* The real name, or the user name when the account has none. */
@property (nonatomic, readonly) NSString *displayName;
@end

@interface UGGroup : NSObject
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) NSInteger gid;
@property (nonatomic, readonly) NSArray *members;     /* user names */
@end

@interface UGDirectory : NSObject

/* users and groups as stored in the plists. A user record whose password
   lives elsewhere says so with hasPassword; one with passwordHash has one
   too. Malformed records are skipped. */
+ (instancetype)directoryWithUserRecords:(NSDictionary *)users
                            groupRecords:(NSDictionary *)groups;

/* Sorted by display name, case-insensitively. */
@property (nonatomic, readonly) NSArray *users;
/* Every group, sorted by name. */
@property (nonatomic, readonly) NSArray *groups;
/* The groups people manage: neither the admin group (the administrator
   setting) nor an account's own group, which dscli makes for every
   account and removes with it. */
@property (nonatomic, readonly) NSArray *sharedGroups;

- (UGUser *)userNamed:(NSString *)name;
- (UGGroup *)groupNamed:(NSString *)name;

- (BOOL)isAdministrator:(UGUser *)user;
- (NSUInteger)administratorCount;
/* The shared groups the user is a member of, sorted by name. */
- (NSArray *)sharedGroupsOfUser:(UGUser *)user;
- (BOOL)isPrivateGroup:(UGGroup *)group;

@end

#endif
