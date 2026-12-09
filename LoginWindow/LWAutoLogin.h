/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import <Foundation/Foundation.h>

/* Automatic login without a configured autoLoginUser, the same rule on every
 * OS and every Live ISO: exactly one account exists in the local directory
 * (DirectoryServices Users.plist), it is named "admin" and has noPassword
 * set, and the machine is not a directory client. Setting a password or
 * adding a second account turns it off by itself, so automatic login never
 * bypasses a credential. It is the rule NextBSD's autologin-user applies.
 *
 * It answers "who is at the machine when it starts", not "who is at it
 * after they logged out", so it fires once per boot (LWAutoLoginMarkerPath). */

/* The account the rule logs in, or nil. users is the Users.plist dictionary
 * (name -> record). */
NSString *LWRuleAutoLoginUser(NSDictionary *users);

/* "admin" when that account exists with noPassword, else nil. Nothing else
 * tells a newcomer that the name to type is "admin" (nextbsd/nextbsd#858). */
NSString *LWRulePrefillUser(NSDictionary *users);

/* YES when an fstab line mounts /Network, i.e. the machine was joined to a
 * directory server: its accounts then come from the server and the local
 * Users.plist is not what the system resolves. Checked on fstab rather than
 * the mount, so a server that is down does not make it look standalone. */
BOOL LWFstabJoinsDirectory(NSString *fstab);

/* Identifies the running boot: Linux boot_id, kern.boot_id where the BSD
 * kernel has one; empty where the OS has neither and clears /var/run at boot
 * instead (OpenBSD rc does). */
NSString *LWBootIdentity(void);

/* YES when markerPath records bootIdentity, i.e. this boot already logged
 * somebody in automatically. */
BOOL LWAutoLoginDoneThisBoot(NSString *markerPath, NSString *bootIdentity);

/* Records bootIdentity in markerPath. Returns NO when it cannot be written:
 * the caller must then not log in, or every LoginWindow restart would. */
BOOL LWRecordAutoLogin(NSString *markerPath, NSString *bootIdentity);

/* System paths. */
extern NSString *const LWLocalUsersPath;
extern NSString *const LWAutoLoginMarkerPath;

/* The rule applied to the live system: Users.plist, /etc/fstab and the
 * once-per-boot marker. nil when nobody is to be logged in. */
NSString *LWSystemRuleAutoLoginUser(void);

/* LWRulePrefillUser applied to the live Users.plist. */
NSString *LWSystemPrefillUser(void);
