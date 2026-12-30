/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import <PaneTabs/TabbedPane.h>

/* The Modifier Keys tab: two pop-ups each for Control, Option and Command,
   saved as soon as one is changed. */
@interface ModifierKeysController : NSObject <PaneTab>
{
    NSView *_mainView;
    NSMutableDictionary *_popups;   /* default name -> NSPopUpButton */
}
@end
