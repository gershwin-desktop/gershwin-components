/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/* The pane's two input panels, run modally: a new account or group, and a
   new password. Both check what was typed before they close. */

#import <AppKit/AppKit.h>

@class UGDirectory;

typedef NS_ENUM(NSInteger, UGNewItemKind) {
    UGNewStandardAccount,
    UGNewAdministrator,
    UGNewGroup
};

@interface UGNewAccountPanel : NSObject <NSTextFieldDelegate>

/* systemHasName: see UGAccountRules. */
- (instancetype)initWithDirectory:(UGDirectory *)directory
                    systemHasName:(BOOL (^)(NSString *name))systemHasName;

/* YES when the user chose to create it. */
- (BOOL)runModal;

@property (nonatomic, readonly) UGNewItemKind kind;
@property (nonatomic, readonly) NSString *realName;
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) NSString *password;   /* nil: no password */

@end

@interface UGPasswordPanel : NSObject

- (instancetype)initWithAccountTitle:(NSString *)title;

/* The new password, or nil when cancelled. */
- (NSString *)runModal;

@end
