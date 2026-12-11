/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLMainThread_h
#define PLMainThread_h

#import <Foundation/Foundation.h>

/// Runs BLOCK on the main thread, later, from its run loop: background
/// work hands its results to the window this way.
void PLOnMainThread(void (^block)(void));

#endif /* PLMainThread_h */
