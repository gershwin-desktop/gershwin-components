/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "GSAssistantFramework.h"

/* The page that collects the account: the creation step reads the details
 * from it and, when the name is refused, sends the user back to it. */
@protocol GSAccountDetails <NSObject>
- (NSString *)username;
- (NSString *)fullName;
- (NSString *)password;
@end

/* Creates a local administrator account with dscli, the Directory
 * Services tool that login, sudo and id read users from.  Runs through
 * sudo -A when the assistant is not root. */
@interface GSUserAccounts : NSObject

/* YES when the Directory Services tool is installed. */
+ (BOOL)isAvailable;

/* The command line that runs dscli with these arguments, through sudo
 * unless asRoot. */
+ (NSArray<NSString *> *)commandWithArguments:(NSArray<NSString *> *)arguments asRoot:(BOOL)asRoot;

/* nil on success, otherwise what went wrong.  created says whether the
 * account record exists afterwards, i.e. whether trying again with the
 * same name would be refused. */
+ (NSString *)createAdministratorNamed:(NSString *)name
                              fullName:(NSString *)fullName
                              password:(NSString *)password
                               created:(BOOL *)created;

/* The command line that makes these languages, most preferred first, the
 * ones the user's applications appear in.  Runs as that user, so the
 * defaults land in their home and belong to them. */
+ (NSArray<NSString *> *)commandSettingLanguages:(NSArray<NSString *> *)languages
                                         forUser:(NSString *)name;

/* nil on success, otherwise what the command wrote to stderr. */
+ (NSString *)runCommand:(NSArray<NSString *> *)command input:(NSString *)input;

@end

/* A progress page that creates the account when it is shown and goes on
 * by itself when that worked.  A refused name leads back to the details
 * page; any other failure ends on an error page. */
@interface GSAccountCreationStep : GSProgressStep

- (instancetype)initWithAccountDetails:(id<GSAccountDetails>)details;

/* Saved once the account exists; nil leaves the system's choice.  The
 * layout goes through KeyboardManager for the whole computer, the
 * languages into the new account's defaults. */
@property (nonatomic, copy) NSString *keyboardLayout;
@property (nonatomic, copy) NSString *keyboardVariant;
@property (nonatomic, copy) NSArray<NSString *> *languages;

@end
