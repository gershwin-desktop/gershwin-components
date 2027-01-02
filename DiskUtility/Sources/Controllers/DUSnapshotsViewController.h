/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class DUOperationLogView;
@class DUStorageCapabilities;
@class DUStorageManager;
@class DUStorageObject;

// Snapshots tab of one ZFS volume.
@interface DUSnapshotsViewController : NSObject
@property (nonatomic, strong, readonly) NSView *view;
- (instancetype)initWithStorageManager:(DUStorageManager *)manager
                               logView:(DUOperationLogView *)logView
    NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
- (void)refreshForObject:(DUStorageObject *)object
            capabilities:(DUStorageCapabilities *)capabilities;
- (void)setControlsEnabled:(BOOL)enabled;
// Asks for a name and takes a snapshot of the shown volume.
- (void)takeSnapshot:(id)sender;
@end
