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

// RAID tab: makes a pool of disks, or shows and changes those of a pool.
@interface DURAIDViewController : NSObject
@property (nonatomic, strong, readonly) NSView *view;
- (instancetype)initWithStorageManager:(DUStorageManager *)manager
                               logView:(DUOperationLogView *)logView
    NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
- (void)refreshForObject:(DUStorageObject *)object
            capabilities:(DUStorageCapabilities *)capabilities;
- (void)setControlsEnabled:(BOOL)enabled;
@end
