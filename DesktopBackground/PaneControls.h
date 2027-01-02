/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
/* Controls shared by the panes that are built in code. Functions, not a
 * class: every pane is a bundle of its own in the same process, and the same
 * class linked into two of them would clash in the runtime. */
#import <AppKit/AppKit.h>
#import "AppearanceMetrics.h"

static const CGFloat PaneWidth = 640.0;
static const CGFloat PaneTextHeight = 17.0;

static inline NSTextField *PaneLabel(NSString *text, NSTextAlignment alignment)
{
  NSTextField *label = [[NSTextField alloc] initWithFrame: NSZeroRect];

  [label setStringValue: text];
  [label setBezeled: NO];
  [label setBordered: NO];
  [label setEditable: NO];
  [label setSelectable: NO];
  [label setDrawsBackground: NO];
  [label setAlignment: alignment];
  [label setFont: METRICS_FONT_SYSTEM_REGULAR_13];
  return [label autorelease];
}

static inline NSButton *PaneCheckbox(NSString *title, id target, SEL action)
{
  NSButton *button = [[NSButton alloc] initWithFrame: NSZeroRect];

  [button setButtonType: NSSwitchButton];
  [button setTitle: title];
  [button setTarget: target];
  [button setAction: action];
  return [button autorelease];
}

static inline NSButton *PanePushButton(NSString *title, id target, SEL action)
{
  NSButton *button = [[NSButton alloc] initWithFrame: NSZeroRect];

  [button setButtonType: NSMomentaryPushInButton];
  [button setBezelStyle: NSRoundedBezelStyle];
  [button setTitle: title];
  [button setTarget: target];
  [button setAction: action];
  return [button autorelease];
}

static inline NSPopUpButton *PanePopUp(NSArray *titles, id target, SEL action)
{
  NSPopUpButton *popUp = [[NSPopUpButton alloc] initWithFrame: NSZeroRect
                                                    pullsDown: NO];

  [popUp addItemsWithTitles: titles];
  [popUp setTarget: target];
  [popUp setAction: action];
  return [popUp autorelease];
}
