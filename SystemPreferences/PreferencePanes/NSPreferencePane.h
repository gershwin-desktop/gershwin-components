/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <AppKit/NSNibDeclarations.h>

@class NSView;
@class NSWindow;

typedef enum {
  NSUnselectCancel,
  NSUnselectNow,
  NSUnselectLater
} NSPreferencePaneUnselectReply;

@interface NSPreferencePane : NSObject
{
  /* Names and order are part of the interface: panes read them and nib
   * files connect _window. */
  NSBundle *_bundle;
  NSDictionary *_info;
  IBOutlet NSWindow *_window;
  NSView *_mainView;
  NSView *_firstKeyView;
  NSView *_initialKeyView;
  NSView *_lastKeyView;
  void *_reserved;
}

- (id)initWithBundle:(NSBundle *)bundle;
- (NSBundle *)bundle;

- (NSView *)assignMainView;
- (NSView *)loadMainView;
- (NSString *)mainNibName;
- (NSView *)mainView;
- (void)mainViewDidLoad;
- (void)setMainView:(NSView *)view;

- (NSView *)firstKeyView;
- (NSView *)initialKeyView;
- (NSView *)lastKeyView;
- (void)setFirstKeyView:(NSView *)view;
- (void)setInitialKeyView:(NSView *)view;
- (void)setLastKeyView:(NSView *)view;

- (BOOL)autoSaveTextFields;
- (BOOL)isSelected;

- (void)didSelect;
- (void)willSelect;
- (void)didUnselect;
- (void)replyToShouldUnselect:(BOOL)shouldUnselect;
- (NSPreferencePaneUnselectReply)shouldUnselect;
- (void)willUnselect;

- (void)updateHelpMenuWithArray:(NSArray *)arrayOfMenuItems;

@end

@protocol NSPreferencePaneCompatibility <NSObject>
@optional
+ (BOOL)isCompatible;
+ (NSString *)compatibilityReason;
@end

@interface NSPreferencePane (GNUstepExtensions)
- (NSString *)iconLabel;
- (NSComparisonResult)comparePane:(id)other;
@end
