/*
 * Copyright 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class CatalogEntry;

@interface BuildApplication : NSApplication <NSApplicationDelegate>
{
    NSString *makefilePath;
    NSString *catalogBuildName;
    NSString *buildPlistPath;
    NSString *buildBundlePath;
    id _currentController;
}

@property (retain) NSString *makefilePath;
@property (retain) NSArray *extraArgs;
@property (retain) NSString *catalogBuildName;
/* A placeholder's Install.plist that says what to build. */
@property (retain) NSString *buildPlistPath;
@property (retain) NSString *buildBundlePath;
@property BOOL autoInstallLaunch;
@property BOOL keepBuildDir;
@property (retain) id currentController;

- (void)startBuildWorkflow;

@end