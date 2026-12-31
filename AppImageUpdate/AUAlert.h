/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The icon the desktop shows for the file, at the size given. */
NSImage *AUFileIcon(NSString *path, int size);

/* Runs an alert with the icon of the file it is about; the answer is
   NSAlertFirstButtonReturn and so on. */
NSInteger AURunAlert(NSString *title, NSString *text, NSString *path, NSArray *buttons);
