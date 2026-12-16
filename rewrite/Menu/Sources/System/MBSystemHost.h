/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "MBSystemCommands.h"

@class MBXThread;
@class MBDOThread;

/* The real system behind MBSystemCommands: AppKit's alerts, NSTask, kill(2)
 * and the panels; the programs owning windows come from the X thread and
 * are asked to quit on the Distributed Objects thread, so the main thread
 * never waits (ARCHITECTURE.md section 2). */
@interface MBSystemHost : NSObject <MBSystemHost>

/* Set once the threads run; until then no program is found or asked, and
   the host can already answer canSleep for the system menu. */
@property (nonatomic, strong) MBXThread *xThread;
@property (nonatomic, strong) MBDOThread *doThread;

@end
