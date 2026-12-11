/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLExportPanel_h
#define PLExportPanel_h

#import <AppKit/AppKit.h>

@class PLExportOptions;

/**
 * Asks, over WINDOW, how COUNT photos are exported: JPEG or PNG, at
 * which size, named after their files or their titles.  The choices are
 * remembered.  nil when cancelled.
 */
@interface PLExportPanel : NSObject
+ (PLExportOptions *)runForCount:(NSUInteger)count over:(NSWindow *)window;
@end

#endif /* PLExportPanel_h */
