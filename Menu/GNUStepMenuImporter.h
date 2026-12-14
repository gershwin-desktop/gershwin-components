/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "MenuProtocolManager.h"
#import "GNUStepMenuIPC.h"

@class AppMenuWidget;

@interface GNUStepMenuImporter : NSObject <MenuProtocolHandler, GSGNUstepMenuServer>

@property (nonatomic, weak) AppMenuWidget *appMenuWidget;

// Synchronously fetch fresh enabled/state data from the client and apply it
// to the stored NSMenu for windowId.  Called from AppMenuWidget.menuNeedsUpdate:
// right before a submenu is shown, guaranteeing up-to-date item states.
// Returns YES when the NSMenu was successfully refreshed.
- (void)reregisterShortcutsForMenu:(NSMenu *)menu windowId:(unsigned long)windowId;
- (BOOL)menuIsAuthoritativeForWindow:(unsigned long)windowId;
- (BOOL)refreshMenuStateForWindow:(unsigned long)windowId;

// Returns YES when the window's enabled/checkmark states are known to be
// current (pulled or pushed within the TTL), so the click path can skip the
// synchronous pull.  Windows we do not track report YES.
- (BOOL)menuStatesAreFreshForWindow:(unsigned long)windowId withinTTL:(NSTimeInterval)ttl;

// Tell the client of the window (windowId 0: of the windowless app pid) that
// the menu bar was pressed.  Never blocks; see menuBarDidBeginTracking.
- (void)noteMenuBarTrackingForWindow:(unsigned long)windowId pid:(pid_t)pid;

// The authoritative current menu client name for a window (from the last
// accepted menu push).  Menu item actions use this instead of the possibly
// stale client name embedded in a menu item left over from a previous app
// instance that reused the X window ID.
+ (NSString *)currentClientNameForWindow:(unsigned long)windowId;

// Number of windows that currently have a cached menu tree.  Used by the CPU
// profiler to detect unbounded growth from windows that closed without
// unregistering.  Must stay bounded thanks to reconcileMenusWithLiveWindows.
+ (NSUInteger)cachedMenuCount;

/* Gives an item the icon and state images its application sent. */
+ (void)applyImagesFromItemData:(NSDictionary *)itemData toItem:(NSMenuItem *)menuItem;

/* Application-level (windowless-app) menu support.  These back the menu bar
   for the frontmost app when no window owns a window-level menu. */
- (BOOL)hasApplicationMenuForPID:(pid_t)pid;
- (NSMenu *)getApplicationMenuForPID:(pid_t)pid;
// Synchronously pull fresh enabled/state values for the app menu from the
// client.  Returns YES on success; returns YES immediately when the states
// were refreshed within the TTL (avoids a blocking DO round-trip).
- (BOOL)refreshApplicationMenuStateForPID:(pid_t)pid;
// The processes that have an application-level menu (NSNumbers).
- (NSArray *)applicationMenuPIDs;
// Ask a client (by name) to re-push its application-level menu.  Only uses
// cached connections so the main thread never blocks on a DO name lookup.
- (void)requestApplicationMenuUpdateForClient:(NSString *)clientName;

@end
