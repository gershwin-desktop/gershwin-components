/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLInfoPanel_h
#define PLInfoPanel_h

#import <AppKit/AppKit.h>

@class PLLibrary;
@class PLLibraryFolder;

/**
 * The Info panel: the chosen photo's title, rating, keywords and
 * description, which can be changed here, and what its file says (size,
 * format, the camera, when it was taken).  With several photos chosen
 * the rating and keywords given go to all of them.
 */
@interface PLInfoPanel : NSObject

- (instancetype)initWithLibrary:(PLLibrary *)library folder:(PLLibraryFolder *)folder;

/// The photos to show, PLPhoto objects; none shows an empty panel.
- (void)showPhotos:(NSArray *)photos;
/// Shows the values again (the library changed).
- (void)refresh;

- (NSPanel *)panel;
- (BOOL)isVisible;
- (void)orderFront;
- (void)close;

@end

#endif /* PLInfoPanel_h */
