/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/*
 * What the pane accepts before it asks dscli for a change, and the dscli
 * arguments of each change. Foundation only.
 */

#ifndef UG_ACCOUNT_RULES_H
#define UG_ACCOUNT_RULES_H

#import <Foundation/Foundation.h>

@class UGDirectory;

/* Translates through the pane bundle's Localizable.strings. */
NSString *UGLocalized(NSString *key);

@interface UGAccountRules : NSObject

/* A user name suggested for a real name: lowercase ASCII letters and
   digits, accents dropped ("Jörg Müller" -> "jorgmuller"). */
+ (NSString *)userNameForRealName:(NSString *)realName;

/* nil when name can be a new account (or group), else why not. Account and
   group names share one namespace, because dscli makes a group of the same
   name for every account and would put a new account into an existing
   group of that name.
   systemHasName answers whether the system's own user or group database
   (/etc/passwd, /etc/group) already knows a name; nil skips that check. */
+ (NSString *)errorForNewUserName:(NSString *)name
                      inDirectory:(UGDirectory *)directory
                    systemHasName:(BOOL (^)(NSString *name))systemHasName;
+ (NSString *)errorForNewGroupName:(NSString *)name
                       inDirectory:(UGDirectory *)directory
                     systemHasName:(BOOL (^)(NSString *name))systemHasName;

/* nil when the two typed passwords can be set, else why not. */
+ (NSString *)errorForPassword:(NSString *)password verification:(NSString *)verification;

@end

/* dscli arguments (without the tool itself). */
@interface UGDirectoryCommands : NSObject
+ (NSArray *)addUser:(NSString *)name realName:(NSString *)realName administrator:(BOOL)admin;
+ (NSArray *)deleteUser:(NSString *)name removeHome:(BOOL)removeHome;
+ (NSArray *)setRealName:(NSString *)realName ofUser:(NSString *)name;
/* The password goes to dscli's standard input, never on the command line. */
+ (NSArray *)setPasswordOfUser:(NSString *)name;
+ (NSArray *)clearPasswordOfUser:(NSString *)name;
+ (NSArray *)addGroup:(NSString *)name;
+ (NSArray *)deleteGroup:(NSString *)name;
+ (NSArray *)addMember:(NSString *)user toGroup:(NSString *)group;
+ (NSArray *)removeMember:(NSString *)user fromGroup:(NSString *)group;
@end

#endif
