/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import <PreferencePanes/PreferencePanes.h>

/* One installed pane bundle: what is known without using it, and its object
 * once it has been used. */
@interface SPPane : NSObject
{
  NSBundle *_bundle;
  NSString *_disabledReason;
  NSPreferencePane *_instance;
}

/* All panes in the libraries, sorted by label. */
+ (NSArray *)installedPanes;

- (NSString *)identifier;
- (NSString *)label;
- (NSString *)category;
- (NSImage *)icon;
- (NSString *)path;
/* Why the pane cannot be used on this system, nil if it can. */
- (NSString *)disabledReason;
/* Made on first use; nil if the bundle fails to make one. */
- (NSPreferencePane *)instance;
- (BOOL)matchesTarget:(NSString *)target;

@end
