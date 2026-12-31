/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "AUUpdateController.h"

/* The application: takes files, runs their updates, and quits after the
   last one. */
@interface AUApplication : NSObject <AUUpdateControllerDelegate>

/* Files given on the command line. */
@property (nonatomic, copy) NSArray *initialFiles;

- (void)updateFiles:(NSArray *)paths;

@end
