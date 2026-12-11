/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLHelpWindow_h
#define PLHelpWindow_h

#import <AppKit/AppKit.h>

/**
 * PictureLibrary Help: the help text in a window of its own, read from
 * the program's resources ("# " starts a heading).
 */
@interface PLHelpWindow : NSObject
- (void)show;
@end

#endif /* PLHelpWindow_h */
