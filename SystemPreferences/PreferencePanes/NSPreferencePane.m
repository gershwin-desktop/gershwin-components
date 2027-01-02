/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "NSPreferencePane.h"

@implementation NSPreferencePane

- (id)initWithBundle:(NSBundle *)bundle
{
  self = [super init];
  if (self == nil)
    {
      return nil;
    }
  /* Panes are told apart by identifier, so one without is unusable. */
  if ([bundle bundleIdentifier] == nil)
    {
      [self release];
      return nil;
    }
  _bundle = [bundle retain];
  _info = [[bundle infoDictionary] retain];
  return self;
}

- (void)dealloc
{
  [_mainView release];
  [_info release];
  [_bundle release];
  [super dealloc];
}

- (NSBundle *)bundle
{
  return _bundle;
}

- (NSUInteger)hash
{
  return [[_bundle bundleIdentifier] hash];
}

- (BOOL)isEqual:(id)other
{
  if (other == self)
    {
      return YES;
    }
  if (![other isKindOfClass: [NSPreferencePane class]])
    {
      return NO;
    }
  return [[_bundle bundleIdentifier]
    isEqualToString: [[other bundle] bundleIdentifier]];
}

- (NSString *)mainNibName
{
  NSString *name = [_info objectForKey: @"NSMainNibFile"];

  return [name length] ? [name stringByDeletingPathExtension] : @"Main";
}

- (NSView *)loadMainView
{
  NSString *nib;

  if (_mainView != nil)
    {
      return _mainView;
    }
  nib = [self mainNibName];
  if (nib == nil
    || ![_bundle loadNibFile: nib
           externalNameTable: [NSDictionary dictionaryWithObject: self
                                                          forKey: @"NSOwner"]
                    withZone: [self zone]])
    {
      return nil;
    }
  [self assignMainView];
  [self mainViewDidLoad];
  return _mainView;
}

- (NSView *)assignMainView
{
  if (_mainView != nil)
    {
      return _mainView;
    }
  if (_window == nil)
    {
      [NSException raise: NSInternalInconsistencyException
                  format: @"%@: the _window outlet is not connected",
                          [_bundle bundlePath]];
    }
  _mainView = [[_window contentView] retain];
  [_mainView removeFromSuperview];
  if (_firstKeyView == nil)
    {
      _firstKeyView = _mainView;
    }
  if (_initialKeyView == nil)
    {
      _initialKeyView = _mainView;
    }
  if (_lastKeyView == nil)
    {
      _lastKeyView = _mainView;
    }
  [_window release];
  _window = nil;
  return _mainView;
}

- (NSView *)mainView
{
  return _mainView;
}

- (void)setMainView:(NSView *)view
{
  [view retain];
  [_mainView release];
  _mainView = view;
}

- (void)mainViewDidLoad
{
}

- (NSView *)firstKeyView
{
  return _firstKeyView;
}

- (NSView *)initialKeyView
{
  return _initialKeyView;
}

- (NSView *)lastKeyView
{
  return _lastKeyView;
}

- (void)setFirstKeyView:(NSView *)view
{
  _firstKeyView = view;
}

- (void)setInitialKeyView:(NSView *)view
{
  _initialKeyView = view;
}

- (void)setLastKeyView:(NSView *)view
{
  _lastKeyView = view;
}

- (BOOL)autoSaveTextFields
{
  return YES;
}

- (BOOL)isSelected
{
  return [_mainView superview] != nil;
}

- (void)willSelect
{
}

- (void)didSelect
{
}

- (NSPreferencePaneUnselectReply)shouldUnselect
{
  return NSUnselectNow;
}

- (void)replyToShouldUnselect:(BOOL)shouldUnselect
{
  [[NSNotificationCenter defaultCenter]
    postNotificationName: (shouldUnselect
      ? @"NSPreferencePaneDoUnselectNotification"
      : @"NSPreferencePaneCancelUnselectNotification")
                  object: self];
}

- (void)willUnselect
{
}

- (void)didUnselect
{
}

- (void)updateHelpMenuWithArray:(NSArray *)arrayOfMenuItems
{
}

@end

@implementation NSPreferencePane (GNUstepExtensions)

- (NSString *)iconLabel
{
  return [_info objectForKey: @"NSPrefPaneIconLabel"];
}

- (NSComparisonResult)comparePane:(id)other
{
  return [[self iconLabel] compare: [other iconLabel]];
}

@end
