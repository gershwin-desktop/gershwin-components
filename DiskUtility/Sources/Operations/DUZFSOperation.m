/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUZFSOperation.h"

#import "DUErrors.h"

@implementation DUZFSOperation {
    __weak id<DUZFSManaging> _backend;
}

- (instancetype)initWithBackend:(id<DUZFSManaging>)backend
                         action:(DUZFSAction *)action
{
    NSParameterAssert(backend != nil);
    NSParameterAssert(action != nil);
    DUStorageObject *object = action.target ?: action.devices.firstObject;
    if ((self = [super initWithPrimaryObject:object]) == nil) {
        return nil;
    }
    // Weak on purpose: the backend outlives every operation that uses it.
    _backend = backend;
    _action = action;
    return self;
}

- (NSString *)displayName
{
    return [_action title];
}

- (void)execute
{
    if ([self cancelRequested]) {
        [self finishWithError:DUErrorMake(DUErrorCancelled,
                                          @"Cancelled before start")];
        return;
    }
    // Stop has to reach the tool that is running, not just mark the
    // operation.
    __weak DUZFSOperation *weakSelf = self;
    _action.cancelCheck = ^BOOL(void) {
        return weakSelf.cancelRequested;
    };
    [_backend performAction:_action
                   progress:^(double progress, NSString *message) {
                       [self setProgress:progress message:message];
                   }
                 completion:^(NSError *error) {
                     [self finishWithError:error];
                 }];
}

@end
