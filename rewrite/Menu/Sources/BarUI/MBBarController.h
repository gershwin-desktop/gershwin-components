/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The distributed notification the Display pane posts after it stored a
   new GSScaleFactor; the bar lays itself out again on it instead of polling
   the defaults (Q084). */
extern NSString *const MBScaleFactorDidChangeNotification;

/* Owns the bar window: places it on the primary monitor at the theme's
   height and the toolkit's scale, reserves its strip with a strut, slides
   it in at start and follows screen and scale changes. */
@interface MBBarController : NSObject

@property (nonatomic, readonly) NSWindow *window;
@property (nonatomic, readonly) NSView *barView;

/* Creates the window above the screen and starts the slide-in. */
- (void)showBar;

/* Reads the screen layout from the X server and places the bar again. */
- (void)layoutBar;

/* Shows these menus (MBMenuNode values) as the bar's titles, in a fresh
   menu view whose menu has title; chosen items send action to target. */
- (void)showMenus:(NSArray *)nodes title:(NSString *)title target:(id)target action:(SEL)action;

/* The shown menus' states as in nodes (the shape of the shown values). */
- (void)patchMenus:(NSArray *)nodes;

/* Whether a dropdown of the bar is open. */
- (BOOL)menuIsOpen;

/* Closes the dropdown the bar opened, when tracking ended (the toolkit
   leaves a bar's first panel up under the default interface style, Q220),
   and takes the highlight off the titles. */
- (void)closeDropdown;

/* Highlights the title for a moment, unless a menu is open or a title is
   highlighted (Q227). */
- (void)blinkTitle:(NSString *)title;

/* The menu the titles show now. */
@property (nonatomic, readonly) NSMenu *shownMenu;

@end
