/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUOperation.h"

#import "DUZFSAction.h"

// Runs one DUZFSAction through the operation manager, so ZFS commands get
// the same progress strip, Stop button and history as everything else.
@interface DUZFSOperation : DUOperation
@property (nonatomic, strong, readonly) DUZFSAction *action;
- (instancetype)initWithBackend:(id<DUZFSManaging>)backend
                         action:(DUZFSAction *)action;
@end
