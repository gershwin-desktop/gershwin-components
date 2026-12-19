/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/*
 * Everything the Users pane shows, computed in one place from
 * the directory, the selection, the lock and the last result. The
 * controller renders a view state and never decides by itself whether a
 * control is enabled or what a label says. Foundation only.
 */

#ifndef UG_PANE_VIEW_STATE_H
#define UG_PANE_VIEW_STATE_H

#import <Foundation/Foundation.h>

@class UGDirectory;

typedef NS_ENUM(NSInteger, UGItemKind) {
    UGItemNone,
    UGItemUser,
    UGItemGroup,
    UGItemLoginOptions
};

/* What is selected, by name, so it survives the directory being read
   again. */
@interface UGSelection : NSObject <NSCopying>
+ (instancetype)userNamed:(NSString *)name;
+ (instancetype)groupNamed:(NSString *)name;
+ (instancetype)loginOptions;
@property (nonatomic, readonly) UGItemKind kind;
@property (nonatomic, readonly) NSString *name;
@end

/* A row of the list on the left. Headers are not selectable. */
@interface UGListRow : NSObject
@property (nonatomic, readonly) BOOL isHeader;
@property (nonatomic, readonly) UGSelection *item;     /* nil for headers */
@property (nonatomic, readonly) NSString *title;
@property (nonatomic, readonly) NSString *detail;
@end

/* A row with a checkbox: a group of the user, a member of the group. */
@interface UGCheckRow : NSObject
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) NSString *title;
@property (nonatomic, readonly) BOOL checked;
@property (nonatomic, readonly) BOOL enabled;
@end

@interface UGPaneInput : NSObject
@property (nonatomic, strong) UGDirectory *directory;  /* nil: not readable */
@property (nonatomic, copy) NSString *directoryError;  /* why not */
@property (nonatomic, copy) UGSelection *selection;
@property (nonatomic, copy) NSString *currentUserName; /* who runs the pane */
@property (nonatomic) BOOL unlocked;
@property (nonatomic) BOOL busy;                       /* a change is running */
@property (nonatomic, copy) NSString *autoLoginUserName; /* nil: off */
/* The names of every group the system puts the account in (getgrouplist);
   nil: none known. */
@property (nonatomic, copy) NSArray *(^systemGroupsOfUser)(NSString *name);
@property (nonatomic, copy) NSString *message;         /* last result */
@property (nonatomic) BOOL messageIsError;
@end

@interface UGPaneViewState : NSObject

+ (instancetype)viewStateWithInput:(UGPaneInput *)input;

/* The selection after a stale name was dropped: the current user first,
   else the first account. */
@property (nonatomic, readonly) UGSelection *selection;

@property (nonatomic, readonly) NSArray *rows;
@property (nonatomic, readonly) NSInteger selectedRow;    /* -1 = none */

@property (nonatomic, readonly) BOOL unlocked;
@property (nonatomic, readonly) NSString *lockText;
@property (nonatomic, readonly) BOOL canToggleLock;
@property (nonatomic, readonly) BOOL canAdd;
@property (nonatomic, readonly) BOOL canRemove;

@property (nonatomic, readonly) UGItemKind detailKind;

/* An account. */
@property (nonatomic, readonly) NSString *userTitle;
@property (nonatomic, readonly) NSString *userSubtitle;
@property (nonatomic, readonly) NSString *userName;
@property (nonatomic, readonly) NSString *realName;
@property (nonatomic, readonly) BOOL canEditRealName;
@property (nonatomic, readonly) NSString *passwordText;
@property (nonatomic, readonly) NSString *setPasswordTitle;
@property (nonatomic, readonly) BOOL canSetPassword;
@property (nonatomic, readonly) BOOL canClearPassword;
@property (nonatomic, readonly) BOOL isAdministrator;
@property (nonatomic, readonly) BOOL canChangeAdministrator;
/* Why the administrator setting cannot change, or nil. */
@property (nonatomic, readonly) NSString *administratorNote;
/* The shared groups, which can be changed, then read only the groups the
   system adds the account to by itself (audio, video, wheel, ...). */
@property (nonatomic, readonly) NSArray *membershipRows;

/* A group. */
@property (nonatomic, readonly) NSString *groupTitle;
@property (nonatomic, readonly) NSString *groupSubtitle;
@property (nonatomic, readonly) NSArray *memberRows;

/* Login options. */
@property (nonatomic, readonly) NSString *autoLoginText;
@property (nonatomic, readonly) NSString *noPasswordText;

@property (nonatomic, readonly) NSString *statusText;
@property (nonatomic, readonly) BOOL statusIsError;

@end

#endif
