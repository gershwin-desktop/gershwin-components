/*
 * Copyright 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "BWProgressRow.h"

@class BWProgressEstimate;

@class BWLogWindowController;

@interface BWLogWindowController : NSWindowController
- (void)appendLog:(NSString *)text;
@end

@interface BuildController : NSObject <NSWindowDelegate, BWProgressRowDelegate>
{
    NSWindow *_window;
    BWProgressRow *_row;
    BWProgressEstimate *_estimate;

    NSTask *buildTask;
    NSPipe *outputPipe;
    NSString *makefilePath;
    NSTask *installTask;
    NSPipe *installPipe;
    BOOL installShouldLaunch;
    BWLogWindowController *_logController;
    NSMutableArray *_projectFileCounts;
    NSMutableArray *_projectCompiledCounts;
    NSInteger _currentProjectIndex;
    NSString *_objDir;
    BOOL _dependencyResolved;
}

@property (strong) NSString *makefilePath;
@property (strong) NSMutableString *buildOutput;
@property BOOL consoleMode;
@property BOOL autoInstallLaunch;
@property BOOL keepBuildDir;
@property (strong) NSString *buildDir;
@property (strong) NSArray *extraArgs;

@property (readonly) BWLogWindowController *logController;

dispatch_queue_t buildQueue(void);

+ (void)setupMainMenu;

- (void)showWindow;
- (void)showProgressWindow;
- (void)hideProgressWindow;
- (void)reloadIcon;
- (void)startBuild;
- (void)showLog:(id)sender;
- (void)showProgress:(id)sender;
- (void)quitCleanly;
+ (void)scheduleQuit;

@end
