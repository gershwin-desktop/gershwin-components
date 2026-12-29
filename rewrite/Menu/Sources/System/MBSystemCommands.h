/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The system menu's commands (About This Computer, Force Quit, Sleep,
 * Restart, Shut Down, Log Out) and the power key, as the old Menu does
 * them (QUIRKS Q395-Q407).  Every effect on the system goes through a
 * host, so the tests run the whole flow with a stand-in and nothing is
 * ever shut down; MBSystemHost is the real one. */

/* The power actions, as the old Menu names them in its log. */
extern NSString *const MBPowerActionShutDown;
extern NSString *const MBPowerActionRestart;
extern NSString *const MBPowerActionLogOut;

@protocol MBSystemHost <NSObject>
/* What the system is: uname's name ("Linux", "FreeBSD"), files and the
   environment. */
- (NSString *)systemName;
- (BOOL)isExecutableFileAtPath:(NSString *)path;
- (BOOL)fileExistsAtPath:(NSString *)path;
- (NSString *)environmentValue:(NSString *)name;
/* The session's workspace application, which Log Out ends when no session
   supervisor runs: Workspace, or the one the session or the user picked
   (MenuWorkspaceApplication.h). */
- (NSString *)workspaceApplicationName;
/* kill(2): 0 on success, else errno.  Signal 0 asks whether pid lives. */
- (int)sendSignal:(int)signal toProcess:(pid_t)pid;
/* Starts command off the main thread's way and calls finished on the main
   thread once: YES when it ended well, or still runs after 8 s (the system
   is going down, Q405). */
- (void)runCommand:(NSArray *)command finished:(void (^)(BOOL ok))finished;
/* The programs owning windows, {"name": class, "pid": NSNumber}, on the
   main thread. */
- (void)runningApplications:(void (^)(NSArray *applications))deliver;
/* Asks each program to quit over Distributed Objects; answered gets those
   that could be asked (GNUstep programs), on the main thread (Q403). */
- (void)askToQuit:(NSArray *)applications answered:(void (^)(NSArray *asked))answered;
/* block on the main thread after delay seconds (ARCHITECTURE.md section 7). */
- (void)afterDelay:(NSTimeInterval)delay perform:(void (^)(void))block;
/* block once no menu is tracking, so a dialog never opens on top of the
   closing menu (Q395). */
- (void)whenMenusClosed:(void (^)(void))block;
/* The modal dialogs: YES for the first button. */
- (BOOL)confirmWithTitle:(NSString *)title message:(NSString *)message;
- (BOOL)askToKillWithTitle:(NSString *)title message:(NSString *)message;
- (void)reportFailure:(NSString *)text;
- (void)showAboutPanel;
- (void)showForceQuitPanel;
- (BOOL)canSleep;
- (void)sleepNow;
@end

/* The command that performs action on the system host describes, nil when
   it has none (Q400, Q401): systemctl only where systemd booted the
   machine, else poweroff and reboot; shutdown -p or -r on the BSDs; log out
   sends TERM to the session supervisor, else stops Workspace. */
NSArray *MBPowerCommand(NSString *action, id<MBSystemHost> host);

@interface MBSystemCommands : NSObject

+ (instancetype)shared;

/* The shared instance performs command (the "command" of a system menu
   item's token: about, forceQuit, sleep, restart, shutDown, logOut); NO
   for a name it does not know. */
+ (BOOL)performCommand:(NSString *)command;
- (BOOL)performCommand:(NSString *)command;

/* Set once by main.m before the first command; the tests set a stand-in. */
@property (nonatomic, strong) id<MBSystemHost> host;

/* Whether the system menu offers Sleep (asked once, Q406). */
@property (nonatomic, readonly) BOOL canSleep;

/* The hardware power key, from X or an input device, either or both
   (Q396, Q407): a short press asks whether to shut down, holding it for
   MenuPowerKeyLongPress seconds shuts down without asking. */
- (void)powerKeyPressed;
- (void)powerKeyReleased;

/* Runs the power action without asking: programs asked to quit, then the
   system command (also what the long press does). */
- (void)beginPowerAction:(NSString *)action;

/* Whether a power action runs (from its start until it was cancelled or
   failed); a second one is not started meanwhile. */
@property (nonatomic, readonly) BOOL powerActionRunning;

@end
