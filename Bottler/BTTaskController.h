/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "BWLogWindowController.h"
#import "BTLog.h"
#import "BWProgressPanel.h"
#import "BTQuestionPanel.h"
#import "BTTask.h"
#import "BTTaskProgress.h"

@class BTPendingAnswer;
@class BTTaskController;

@protocol BTTaskControllerDelegate <NSObject>
/**
 * Everything has been said and answered and the windows are closed.  path is
 * the new application, nil when there is none; launch says that it is to be
 * started now.  Comes once, from a run loop pass of its own, so the
 * controller may be released here.
 */
- (void)taskController:(BTTaskController *)controller didFinishWithPath:(NSString *)path launch:(BOOL)launch;
@end

/**
 * One task with its windows: progress, questions, result and errors.  Runs
 * the task on a thread of its own; use it on the main thread.  Keeps itself
 * alive from start until the delegate was told.
 */
@interface BTTaskController : NSObject <BTTaskDelegate, BTQuestionPanelDelegate, BWProgressRowDelegate>
{
    BTTask *_task;
    id<BTTaskControllerDelegate> _delegate;
    BOOL _launchesWhenReady;
    BOOL _installsMissing;

    /* Used on the thread of the task alone. */
    BTTaskProgress *_progress;

    /* Everything else on the main thread alone. */
    NSInteger _state;
    BOOL _isStopping;
    BOOL _launches;
    NSString *_applicationPath;
    NSImage *_icon;
    BTTaskPicture *_picture;
    BWProgressPanel *_progressPanel;
    BWLogWindowController *_logController;
    NSString *_logPath;
    BTLogTail *_logTail;
    NSTimer *_logTimer;
    BTQuestionPanel *_questionPanel;
    BTPendingAnswer *_pendingAnswer;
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
/**
 * Stops the task or, when that has ended, closes the window with its result.
 * In any state the delegate hears of it later, with launch NO, when nothing
 * is left behind.
 */
- (void)cancel;
/** Window > Progress; nothing happens once the task has ended. */
- (void)showProgress;
/** Window > Installation Log. */
- (void)showLog;

/** The windows, nil while there are none. */
- (BWProgressPanel *)progressPanel;
- (BTQuestionPanel *)questionPanel;
- (NSWindow *)logWindow;

@end
