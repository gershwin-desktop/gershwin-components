/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */
#import <PreferencePanes/PreferencePanes.h>

@class NSButton, NSPopUpButton;

@interface DockPreferences : NSPreferencePane
{
  NSButton *showCheck;
  NSPopUpButton *positionPopUp;
  NSPopUpButton *stylePopUp;
  NSButton *magnificationCheck;
}

@end
