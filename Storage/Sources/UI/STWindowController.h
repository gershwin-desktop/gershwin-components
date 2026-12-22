/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Storage's one window: the disks page, and the results of a scan with
 * the list of the shown folder, its treemap and the sidebar.
 */

#import <AppKit/AppKit.h>

@interface STWindowController : NSObject

@property (nonatomic, readonly) NSWindow *window;

- (void)showWindow;

/// Scans a folder and shows the results; "title" names it in the window.
- (void)scanPath:(NSString *)path title:(NSString *)title;

// Menu actions
- (void)showDisks:(id)sender;
- (void)scanHomeFolder:(id)sender;
- (void)chooseFolder:(id)sender;
- (void)showInWorkspace:(id)sender;
- (void)moveToTrash:(id)sender;
- (void)rescan:(id)sender;
- (void)stopScan:(id)sender;
- (void)enclosingFolder:(id)sender;
- (void)openSelection:(id)sender;

@end
