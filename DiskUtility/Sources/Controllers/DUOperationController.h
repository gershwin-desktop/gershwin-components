/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class DUStorageManager;
@class DUOperationLogView;
@class DUStorageObject;
@class DUStorageCapabilities;

// Identifiers of the tabs of the operation area.
extern NSString *const DUTabFirstAid;
extern NSString *const DUTabErase;
extern NSString *const DUTabPartition;
extern NSString *const DUTabVolumes;
extern NSString *const DUTabSnapshots;
extern NSString *const DUTabRAID;
extern NSString *const DUTabRestore;

// Coordinates the tabbed operation area (SPEC section 8). Which tabs exist
// follows the kind of the selection (pools and their volumes have their own),
// which are usable follows its capabilities. The controller owns the shared
// operation log and never runs operations itself.
@interface DUOperationController : NSObject

@property (nonatomic, strong, readonly) NSTabView *tabView;
@property (nonatomic, strong, readonly) DUOperationLogView *logView;

- (instancetype)initWithStorageManager:(DUStorageManager *)manager
    NS_DESIGNATED_INITIALIZER;

// Re-evaluates tab and control availability for a new selection. A nil
// object disables every tab.
- (void)refreshForObject:(DUStorageObject *)object
             capabilities:(DUStorageCapabilities *)capabilities;

// Selects a tab if the current selection has it and it is usable.
- (void)selectTabWithIdentifier:(NSString *)identifier;

// The visible first aid / erase / restore panes, so the window controller
// can fan out selection changes without knowing the tab layout.
- (id)firstAidPane;
- (id)erasePane;
- (id)restorePane;
// nil until a ZFS object was selected.
- (id)snapshotsPane;

// Selects the Restore tab and preloads its source from an image file
// (Images > Scan Image for Restore).
- (void)showRestorePaneWithSource:(DUStorageObject *)object;

// Global busy state: disables action controls in all panes while any
// storage operation is running.
- (void)setControlsEnabled:(BOOL)enabled;

@end
