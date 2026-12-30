/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import <PreferencePanes/PreferencePanes.h>

/* One tab of a TabbedPane. The class says whether this computer can use the
   tab at all; only then is an object of it made. */
@protocol PaneTab <NSObject>

/* The tab's label, localized. */
+ (NSString *)tabTitle;

+ (BOOL)isCompatible;
/* Shown in place of the tab's content when isCompatible is NO. */
+ (NSString *)compatibilityReason;

/* The tab's content, always the same view. It is told every new size
   through setFrameSize:. */
- (NSView *)createMainView;

/* The content came into view, or went out of it: because another tab or
   another pane was chosen. Whatever keeps the content up to date, such as a
   timer, runs only in between. */
- (void)tabDidShow;
- (void)tabDidHide;

@end

/* A preference pane made of tabs. A tab this computer cannot use says why,
   and the other tabs work as usual. */
@interface TabbedPane : NSPreferencePane <NSTabViewDelegate>
{
    NSTabView *_tabView;
    id<PaneTab> _shownTab;
    BOOL _paneIsSelected;
}

/* For subclasses: the classes of the tabs, each a PaneTab, in the order the
   tabs have. */
- (NSArray *)tabClasses;

@end
