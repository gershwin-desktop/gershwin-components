/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTPrefix.h"

/**
 * What the desktop starts an application with, turned into what a Windows
 * program understands: files become Windows paths, and what is meant for
 * the desktop's own applications is left out.  openArguments is what the
 * application says under BTOpenArgumentsKey, or nil.
 */
NSArray *BTLaunchArguments(NSArray *arguments, NSDictionary *openArguments, BTPrefix *prefix);

/**
 * What makes a program with a Qt menu bar use a menu of Windows, which can
 * be shown in the desktop's menu bar; empty for any other program.
 */
NSArray *BTNativeMenuArguments(NSString *programPath);
