/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */
#import <PreferencePanes/PreferencePanes.h>

@class NSButton, NSColorWell, NSPopUpButton, NSTextField;

@interface DesktopBackgroundPreferences : NSPreferencePane
{
  NSColorWell *colorWell;
  NSButton *useImageCheck;
  NSTextField *imageField;
  NSPopUpButton *stylePopUp;
}

@end
