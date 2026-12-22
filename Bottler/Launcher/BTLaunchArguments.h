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
 * the desktop's own applications is left out.
 */
NSArray *BTLaunchArguments(NSArray *arguments, BTPrefix *prefix);
