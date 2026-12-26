/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the first-run assistant decides, kept free of AppKit so the tests
 * can ask it without a display.
 *
 * Every system and Live ISO starts with one account, admin, that has no
 * password (noPassword in the Directory Services Users.plist) and logs in
 * by itself, and many of them run sshd from the first boot. The assistant
 * greets that account once, offers to give it a password and to turn
 * Remote Login off. */

#import <Foundation/Foundation.h>

extern NSString *const SALocalUsersPath;
extern NSString *const SADirectoryTool;
extern NSString *const SASharingHelper;

/* Given to the program by gershwin-session when it starts it at login;
 * without it the assistant opens whenever it is opened by hand. */
extern NSString *const SAStartedAtLoginArgument;
/* The program runs again as root with this argument and the request on
 * its standard input; see SARootSteps. */
extern NSString *const SAApplyArgument;

/* Keys of the request the assistant hands to its root run. */
extern NSString *const SARequestPassword;
extern NSString *const SARequestTurnOffRemoteLogin;
extern NSString *const SARequestKeyboardLayout;
extern NSString *const SARequestKeyboardVariant;
extern NSString *const SARequestTimeZone;

/* The program of that name in the search path (PATH, a colon separated
 * list), else in the usual places of the systems the desktop runs on, or
 * nil. The assistant runs sudo by its path rather than through env, so that
 * every run of sudo has the assistant as its parent and sudo asks for the
 * password only once. */
NSString *SAProgramInPath(NSString *name, NSString *searchPath);

/* Runs the program with the arguments, the input on its standard input,
 * and returns what it printed on standard output; its standard error is
 * the assistant's. status gets its exit status, or -1 when it could not
 * be started. Unlike NSTask, which puts every program in a session of its
 * own, the program stays in the assistant's session: sudo remembers a
 * password given to it per session, so the assistant's later runs of sudo
 * do not ask again. */
NSData *SARunInSession(NSString *program, NSArray *arguments, NSData *input, int *status);

/* Written once the assistant has been seen, so the session does not start
 * it again; ~/Library/Preferences/.SetupAssistantDone. gershwin-session
 * checks the same path without Foundation (SessionWelcome.c). */
NSString *SAWelcomeMarkerPath(NSString *home);

/* The account's record in the Users.plist dictionary (name -> record), or
 * nil when Directory Services does not hold the account. */
NSDictionary *SAAccountRecord(NSDictionary *users, NSString *name);
/* YES when the record says the account needs no password. */
BOOL SAAccountHasNoPassword(NSDictionary *users, NSString *name);
/* The name to call the account by on the pages: its full name, else the
 * account name. */
NSString *SAAccountDisplayName(NSDictionary *users, NSString *name);

/* Whether the session's start of the assistant shows it: only an account
 * without a password, which is the state of a new system, and only once. */
BOOL SAWelcomeNeededAtLogin(NSDictionary *users, NSString *name, BOOL markerExists);

/* Seconds after the welcome music starts at which the greeting gives way
 * to the next page, so the page turns as the music fades out; 0 when the
 * music is too short to wait for. */
NSTimeInterval SAWelcomeAdvanceDelay(NSTimeInterval musicDuration);

typedef NS_ENUM(NSInteger, SAPasswordState) {
    SAPasswordSkipped,      /* both fields empty: the step is skipped */
    SAPasswordIncomplete,   /* typed once, not yet verified */
    SAPasswordMismatch,     /* the two differ */
    SAPasswordUnusable,     /* has a line break, which dscli would cut off */
    SAPasswordReady
};
SAPasswordState SAPasswordStateFor(NSString *password, NSString *verify);

/* YES for an X keyboard layout or variant name as setxkbmap knows them;
 * the root run takes nothing else from the request. */
BOOL SAIsKeyboardName(NSString *name);

/* The time zone database every system keeps, and its list of zones with
 * the place each is named after (public domain, from the tz project). */
extern NSString *const SAZoneInfoDirectory;
extern NSString *const SAZoneTablePath;

/* YES for a zone name as the database spells them (Europe/Berlin,
 * America/Argentina/Buenos_Aires); the root run takes nothing else. */
BOOL SAIsTimeZoneName(NSString *name);

/* The zones of a zone.tab text, each a dictionary: "zone", "country" (two
 * letters), "latitude" and "longitude" (degrees, north and east positive).
 * Comments and lines that do not read are left out. */
NSArray *SAZoneTableEntries(NSString *text);

/* The English country names of an iso3166.tab text (code -> name), for
 * where the locale names no countries. */
extern NSString *const SACountryTablePath;
NSDictionary *SACountryNames(NSString *text);

/* The name a zone is shown by: its city, without the underscores. */
NSString *SAZoneCityName(NSString *zone);

/* Makes zone the computer's time zone under the root directory root ("/"
 * on the computer, another directory in the tests): etc/localtime becomes
 * a link to the zone's file, replaced in one step, and etc/timezone and
 * var/db/zoneinfo, which some systems keep beside it, get the name where
 * they exist. Returns nil, or why it could not. */
NSString *SAInstallTimeZone(NSString *zone, NSString *root);

/* The steps the root run carries out for the request on behalf of user,
 * in order: the keyboard layout first, the time zone, Remote Login next, and the password
 * last, so that the password sudo was asked for stays valid until the
 * other steps are done. Each step is a dictionary: "name" (keyboard,
 * time-zone, remote-login, password), and for a command "command"
 * (arguments) and "input" (standard input), for the keyboard "layout" and
 * "variant", for the time zone "zone".
 * Returns nil when the request holds anything it should not. */
NSArray *SARootSteps(NSDictionary *request, NSString *user);

/* The root run's report on its standard output: "begin" first, then
 * "done NAME" for each step that worked and a line saying why for each
 * that did not. */
extern NSString *const SARootBeginLine;
/* NO when the root run never started, which is what a password refused
 * or not given to sudo looks like. */
BOOL SARootRunStarted(NSString *output);
/* The reasons the root run gave for the steps that did not work. */
NSArray *SARootProblems(NSString *output);
