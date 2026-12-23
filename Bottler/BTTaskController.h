/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "BTTask.h"

@class BTTaskController;

@protocol BTTaskControllerDelegate <NSObject>
/**
 * Everything has been said and answered and the windows are closed.  path is
 * the new application, nil when there is none; launch says that it is to be
 * started now.
 */
- (void)taskController:(BTTaskController *)controller didFinishWithPath:(NSString *)path launch:(BOOL)launch;
@end

/**
 * One task with its windows: progress, questions, result and errors.  Runs
 * the task on a thread of its own; use it on the main thread.
 */
@interface BTTaskController : NSObject <BTTaskDelegate>
{
    BTTask *_task;
    id<BTTaskControllerDelegate> _delegate;
    BOOL _launchesWhenReady;
    BOOL _installsMissing;
}

- (id)initWithTask:(BTTask *)task;

@property (nonatomic, readonly) BTTask *task;
/** Not retained. */
@property (nonatomic, assign) id<BTTaskControllerDelegate> delegate;
/** Starts the new application without asking whether to. */
@property (nonatomic, assign) BOOL launchesWhenReady;
/** Installs required parts without asking. */
@property (nonatomic, assign) BOOL installsMissing;

- (void)start;
/** Stops the task; the delegate hears of it when nothing is left behind. */
- (void)cancel;
/** Window > Progress and Window > Installation Log. */
- (void)showProgress;
- (void)showLog;

@end
