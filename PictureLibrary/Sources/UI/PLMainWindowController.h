/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLMainWindowController_h
#define PLMainWindowController_h

#import <AppKit/AppKit.h>

@class PLLibrary;
@class PLLibraryFolder;
@class PLThumbnailCache;

/**
 * The library window: the sources at the left, the photos (or events, or
 * one photo large) at the right, the toolbar above and a bar below.  It
 * answers the menu commands while it is the main window.
 */
@interface PLMainWindowController : NSObject <NSWindowDelegate>

- (instancetype)initWithLibrary:(PLLibrary *)library folder:(PLLibraryFolder *)folder
                     thumbnails:(PLThumbnailCache *)thumbnails;

- (NSWindow *)window;
- (void)showWindow;

/// Imports the pictures at PATHS (files and folders) as the preferences
/// say.  NO while another import runs.
- (BOOL)importPaths:(NSArray *)paths;
- (BOOL)isImporting;
- (void)cancelImport;

/// The preferences changed: captions, ratings and the like are shown again.
- (void)preferencesDidChange;

@end

#endif /* PLMainWindowController_h */
