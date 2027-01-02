/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <PreferencePanes/PreferencePanes.h>

@class NSImageView, NSPopUpButton;

@interface InternetModule : NSPreferencePane
{
  NSPopUpButton *browserPopUp;
  NSImageView *iconView;
}

@end
