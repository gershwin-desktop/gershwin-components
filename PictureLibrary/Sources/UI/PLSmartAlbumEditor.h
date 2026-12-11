/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLSmartAlbumEditor_h
#define PLSmartAlbumEditor_h

#import <AppKit/AppKit.h>

@class PLSmartRules;

/**
 * A modal window for a smart album's name and rules, over WINDOW.
 * NAME comes in with the album's name and goes out with the one given;
 * RULES may be nil for a new album.  KEYWORDS are offered as values.
 * Returns the rules, or nil when cancelled.
 */
@interface PLSmartAlbumEditor : NSObject
+ (PLSmartRules *)runWithName:(NSString **)name rules:(PLSmartRules *)rules title:(NSString *)title
                     keywords:(NSArray *)keywords over:(NSWindow *)window;
@end

#endif /* PLSmartAlbumEditor_h */
