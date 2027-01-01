/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "BTCommandLine.h"
#import "BTListController.h"
#import "BTPreferencesController.h"
#import "BTTaskController.h"

/**
 * Bottler with windows: the list, and one task for every program chosen
 * there or opened from the desktop.  Several tasks may run at once.
 */
@interface BTApplication : NSObject <NSApplicationDelegate, BTListControllerDelegate, BTTaskControllerDelegate,
                                     BTPreferencesControllerDelegate>
{
    BTCommandLine *_commandLine;
    BTListController *_list;
    BTPreferencesController *_preferences;
    NSMutableArray *_tasks;
    BOOL _isListOpen;
    BOOL _isPreferencesOpen;
    BOOL _isQuitting;
}

- (id)initWithCommandLine:(BTCommandLine *)commandLine;

@end
