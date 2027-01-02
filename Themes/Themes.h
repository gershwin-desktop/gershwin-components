/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <PreferencePanes/PreferencePanes.h>

@class NSButton, NSImageView, NSMatrix, NSTextField;

@interface Themes : NSPreferencePane
{
  NSArray *themes;
  NSMatrix *grid;
  NSImageView *previewView;
  NSTextField *nameField;
  NSTextField *authorsField;
  NSTextField *versionField;
  NSTextField *licenseField;
  NSTextField *detailsField;
  NSButton *applyButton;
  NSButton *saveButton;
}

@end
