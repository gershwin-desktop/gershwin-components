/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * The first page: the disks of the computer, how full each is, and a
 * Scan button for each; the home folder; and Choose Folder... for any
 * other place.
 */

#import <AppKit/AppKit.h>

@class STDisksView;

@protocol STDisksViewDelegate <NSObject>
- (void)disksView:(STDisksView *)view scanPath:(NSString *)path title:(NSString *)title;
- (void)disksViewChooseFolder:(STDisksView *)view;
@end

@interface STDisksView : NSView

@property (nonatomic, weak) id<STDisksViewDelegate> delegate;

/// Reads the disks again and lays the page out.
- (void)reload;

/// The friendly name of a disk mounted at a path.
+ (NSString *)titleForMountPath:(NSString *)path;

@end
