/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentViews.h"

NSTextField *TorrentLabel(NSString *text, NSRect frame)
{
  NSTextField *label = [[NSTextField alloc] initWithFrame: frame];
  [label setStringValue: text];
  [label setEditable: NO];
  [label setSelectable: NO];
  [label setBezeled: NO];
  [label setDrawsBackground: NO];
  return label;
}

NSTextField *TorrentField(NSRect frame)
{
  NSTextField *field = [[NSTextField alloc] initWithFrame: frame];
  /* A long path scrolls instead of wrapping out of sight. */
  [[field cell] setScrollable: YES];
  return field;
}

NSButton *TorrentCheckBox(NSString *title, NSRect frame)
{
  NSButton *button = [[NSButton alloc] initWithFrame: frame];
  [button setButtonType: NSSwitchButton];
  [button setTitle: title];
  return button;
}

NSButton *TorrentRadioButton(NSString *title, NSRect frame)
{
  NSButton *button = [[NSButton alloc] initWithFrame: frame];
  [button setButtonType: NSRadioButton];
  [button setTitle: title];
  return button;
}

NSButton *TorrentPushButton(NSString *title, NSRect frame, id target, SEL action)
{
  NSButton *button = [[NSButton alloc] initWithFrame: frame];
  [button setBezelStyle: NSRoundedBezelStyle];
  [button setTitle: title];
  [button setTarget: target];
  [button setAction: action];
  return button;
}

NSPopUpButton *TorrentPopUp(NSRect frame, NSArray<NSString *> *titles)
{
  NSPopUpButton *popup = [[NSPopUpButton alloc] initWithFrame: frame pullsDown: NO];
  [popup addItemsWithTitles: titles];
  return popup;
}

NSString *TorrentChooseFolder(NSString *path)
{
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  [panel setCanChooseFiles: NO];
  [panel setCanChooseDirectories: YES];
  [panel setCanCreateDirectories: YES];
  [panel setAllowsMultipleSelection: NO];
  if (path.length > 0)
    {
      [panel setDirectoryURL: [NSURL fileURLWithPath: path]];
    }
  if ([panel runModal] != NSModalResponseOK)
    {
      return nil;
    }
  return [[[panel URLs] firstObject] path];
}

@interface TorrentDialogTarget : NSObject
- (void)accept: (id)sender;
- (void)cancel: (id)sender;
@end

@implementation TorrentDialogTarget

- (void)accept: (id)sender
{
  [NSApp stopModalWithCode: NSModalResponseOK];
}

- (void)cancel: (id)sender
{
  [NSApp stopModalWithCode: NSModalResponseCancel];
}

@end

BOOL TorrentRunDialog(NSString *title, NSView *content, NSString *acceptTitle)
{
  NSSize size = [content frame].size;
  NSWindow *window = [[NSWindow alloc]
    /* The content views keep 16 points at their sides; with 8 more outside,
     * and 9 above, the margins are those of the desktop's windows. */
    initWithContentRect: NSMakeRect(0, 0, size.width + 16, size.height + 61)
              styleMask: NSWindowStyleMaskTitled
                backing: NSBackingStoreBuffered
                  defer: NO];
  TorrentDialogTarget *target = [[TorrentDialogTarget alloc] init];

  [window setTitle: title];
  [window setReleasedWhenClosed: NO];
  [content setFrameOrigin: NSMakePoint(8, 52)];
  [[window contentView] addSubview: content];
  NSButton *accept = TorrentPushButton(acceptTitle, NSMakeRect(size.width - 108, 20, 100, 20),
                                       target, @selector(accept:));
  [accept setKeyEquivalent: @"\r"];
  NSButton *cancel = TorrentPushButton(@"Cancel", NSMakeRect(size.width - 220, 20, 100, 20),
                                       target, @selector(cancel:));
  [cancel setKeyEquivalent: @"\033"];
  [[window contentView] addSubview: accept];
  [[window contentView] addSubview: cancel];
  [window center];
  /* The modal loop alone leaves the window unpainted until something in it
   * changes. */
  [window makeKeyAndOrderFront: nil];
  [window display];

  NSInteger response = [NSApp runModalForWindow: window];
  [window orderOut: nil];
  return response == NSModalResponseOK;
}
