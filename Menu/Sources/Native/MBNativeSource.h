/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "GNUStepMenuIPC.h"
#include <sys/types.h>

@class MBDOThread;
@class MBMenuNode;
@class MBNativeSource;

/* The names of the native protocol, shared with GershwinBehaviors.bundle
   and the toolkit modules (Q131). */
extern NSString *const MBNativeServerName;
extern NSString *const MBNativeClientPrefix;

typedef NS_ENUM(NSInteger, MBNativeEventKind) {
    /* A program's menus for a window, or (window 0) for the program. */
    MBNativeEventMenu,
    /* Enabled and check states pushed as a tree of the menus' shape. */
    MBNativeEventStates,
    /* The answer to a validation: [title, enabled, state] triples. */
    MBNativeEventFlatStates,
    MBNativeEventUnregister,
    /* The program is gone: every registration of the client goes. */
    MBNativeEventClientGone,
    /* The program chose an item by its key equivalent: the title of the
       menu it is in blinks (Q227). */
    MBNativeEventBlink
};

/* One thing a program told Menu, or that Menu found out about it; made on
   the DO thread, handed to the main thread, never changed. */
@interface MBNativeEvent : NSObject
@property (nonatomic, readonly) MBNativeEventKind kind;
/* 0: the program's own menus (a windowless program, Q103). */
@property (nonatomic, readonly) unsigned long window;
@property (nonatomic, readonly, copy) NSString *client;
/* The program, from the client name; 0 when it does not say. */
@property (nonatomic, readonly) pid_t pid;
/* Menu: the program's menus as one root (its title is the program's name
   for its main menu); States: the tree of states. */
@property (nonatomic, readonly, strong) MBMenuNode *menu;
@property (nonatomic, readonly, copy) NSArray *triples;
/* Blink: the title of the menu. */
@property (nonatomic, readonly, copy) NSString *title;
/* The menus come from a toolkit module, which reads the program's whole
   menu bar (the inspector's source "toolkitModule"). */
@property (nonatomic, readonly) BOOL toolkit;
+ (instancetype)eventWithKind:(MBNativeEventKind)kind window:(unsigned long)window
                       client:(NSString *)client;
@end

@protocol MBNativeSourceDelegate <NSObject>
/* On the main thread, in the order the events happened. */
- (void)nativeSource:(MBNativeSource *)source didReceive:(MBNativeEvent *)event;
@end

/* The native source (ARCHITECTURE.md section 4): GNUstep programs through
 * the theme's menu client and GTK and Qt programs through the toolkit
 * modules push their menus over Distributed Objects (GNUStepMenuIPC.h,
 * unchanged).  The server methods run on the DO thread: pushes are
 * gated per window and program (MenuPushGate, Q108), turned into model
 * values there, so no proxy reaches the main thread (Q109), and posted to
 * the delegate.  Requests to programs are queued on the DO thread with its
 * timeout (Q113, Q119, Q122); the main thread waits only at a press on the
 * bar, for at most 0.3 s (-menuBarPressedForWindow:client:). */
@interface MBNativeSource : NSObject <GSGNUstepMenuServer>

/* name: the server name (MBNativeServerName; the tests use their own);
   prefix: the client names are "<prefix>.<pid>". */
- (instancetype)initWithThread:(MBDOThread *)thread serverName:(NSString *)name
                  clientPrefix:(NSString *)prefix;

@property (nonatomic, weak) id<MBNativeSourceDelegate> delegate;
/* The main run loop modes events are delivered in (default: the default
   mode). */
@property (nonatomic, copy) NSArray *runLoopModes;
/* A program whose pushes are ignored and which is never asked: Menu's own
   process, which loads the theme's menu client as every GNUstep program
   does (default getpid()). */
@property (atomic, assign) pid_t ignoredPID;

/* Registers the server name; registered runs on the main thread each time
   it is (again) registered. */
- (void)startWithRegistered:(void (^)(void))registered;

/* The client name of a program. */
- (NSString *)clientForPID:(pid_t)pid;

/* Asks the program to push its menus for window (one request when a
   window without menus comes forward; the one fallback of pushed menus,
   DECISIONS.md candidate 1). */
- (void)requestMenuForWindow:(unsigned long)window pid:(pid_t)pid;

/* Tells client to run the item (its token names window and path); a
   dropped activation is logged (Q124). */
- (void)activate:(MBMenuNode *)item client:(NSString *)client;

/* The user pressed the bar while window's menus (0: the program's) are
   shown: asked for as below, and given 0.3 s to answer, so the menu that
   opens now shows what the program has just filled in (Q117).  A program
   that did not answer is not waited for again until it does. */
- (void)menuBarPressedForWindow:(unsigned long)window client:(NSString *)client;

/* The bar's menu began tracking while window's menus (0: the program's)
   are shown: the client hears of the press (Q120), is asked for fresh
   states (Q222) and for the submenus it fills when used (Q117), unless
   the press that began it did so already; the answers come as events. */
- (void)menuBarBeganTrackingForWindow:(unsigned long)window client:(NSString *)client;

@end

/* A program's menu data (the protocol's property list: "title", "items",
   each item "title", "isSeparator", "keyEquivalent",
   "keyEquivalentModifierMask", "enabled", "state", "submenu",
   "shortcutViaMenu", and the image keys) as one root node.  Leaves carry
   the token {"native": YES, "window": n, "path": [i, j, ...]}, their place
   in the program's own menu; anything malformed is left out (Q426). */
MBMenuNode *MBNativeMenuFromData(NSDictionary *data, unsigned long window);

/* The pid at the end of a client name, 0 when there is none. */
pid_t MBNativePIDOfClient(NSString *client);
