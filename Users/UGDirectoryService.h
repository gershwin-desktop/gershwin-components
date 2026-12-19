/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/*
 * Where the pane gets its accounts from and how it changes them: the
 * Directory Services plists are read as the user (they hold no password
 * hashes), every change runs dscli as root through sudo with SudoAskPass.
 * The lock is sudo's own credential cache: unlocking validates it, locking
 * drops it. Foundation only.
 */

#ifndef UG_DIRECTORY_SERVICE_H
#define UG_DIRECTORY_SERVICE_H

#import <Foundation/Foundation.h>

@class UGDirectory;

/* error is nil on success, else what went wrong in words for the user. */
typedef void (^UGCompletion)(NSString *error);

@interface UGDirectoryService : NSObject

/* The name the password panel gives for who asks. */
- (instancetype)initWithRequesterName:(NSString *)requester;

/* nil and *error when the plists cannot be read. */
- (UGDirectory *)readDirectory:(NSString **)error;

/* Who LoginWindow logs in by itself when the computer starts, or nil,
   for the accounts read last. */
- (NSString *)automaticLoginUser;

/* YES when /etc/passwd or /etc/group (or another source the system
   resolves) knows name. */
- (BOOL)systemHasName:(NSString *)name;

/* The names of every group the system resolves for the account,
   including those nss_gershwin adds by itself (audio, video, wheel, ...). */
- (NSArray *)systemGroupsOfUser:(NSString *)name;

/* The home folder dscli gives an account. */
- (NSString *)homeFolderOfUser:(NSString *)name;

- (void)unlock:(UGCompletion)completion;
- (void)lock;

/* Runs dscli with arguments as root; input (a password) goes to its
   standard input. Completions run on the main thread, one change at a
   time. */
- (void)runDirectoryTool:(NSArray *)arguments input:(NSString *)input completion:(UGCompletion)completion;

@end

#endif
