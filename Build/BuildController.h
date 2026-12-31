/*
 * Copyright 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BWIconLoader.h"
#import <AppKit/AppKit.h>
#import "BWLogWindowController.h"
#import "BWProgressRow.h"

@class BWProgressEstimate;

/* What Build compiles is installed system-wide through sudo into the LOCAL
   domain (/Local), which belongs to the computer's own additions, never into
   SYSTEM, which holds the desktop itself.  Passed to every install so a
   project's makefile that names another domain cannot change that. */
#define BUILD_INSTALL_DOMAIN_ARGUMENT @"GNUSTEP_INSTALLATION_DOMAIN=LOCAL"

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
    BWIconLoader *_iconLoader;
    BOOL _dependencyResolved;
    /* Pristine copy of the sources, given to the installed application. */
    NSString *_snapshotDir;
}

@property (strong) NSString *makefilePath;
/* The icon the catalog names, shown in place of what the sources hold. */
@property (copy) NSString *catalogIconURL;
@property (strong) NSMutableString *buildOutput;
@property BOOL consoleMode;
@property BOOL autoInstallLaunch;
@property BOOL keepBuildDir;
@property (strong) NSString *buildDir;
@property (strong) NSArray *extraArgs;
/* Set when the program of this existing application is to be compiled from
   the sources it carries, which sourceRoot holds. */
@property (copy) NSString *bundlePath;
@property (copy) NSString *sourceRoot;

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
