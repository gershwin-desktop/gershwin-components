/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The main window's toolbar: the items it starts with, and that each of
   them carries the control the window controller handed over, so the back
   arrow and the search field keep their actions, tooltips and names. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "AGToolbar.h"
#import "GSTestPlainTheme.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  GSTestUsePlainTheme();
  [NSApplication sharedApplication];

  NSButton *back = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 24, 24)];
  [back setTitle:@"Back"];
  [back setToolTip:@"Back"];
  [back setAction:@selector(goBack:)];
  NSTextField *search = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 240, 22)];
  [search setAction:@selector(searchChanged:)];

  AGToolbar *controller = [[AGToolbar alloc] initWithBackButton:back searchField:search];
  NSToolbar *toolbar = [controller toolbar];
  id<NSToolbarDelegate> delegate = (id<NSToolbarDelegate>)controller;

  PASS(toolbar != nil, "the controller makes a toolbar");
  PASS([[toolbar identifier] isEqualToString:AGToolbarIdentifier],
       "the toolbar has the stable identifier its configuration is saved under");
  PASS([toolbar delegate] == delegate, "the controller is the toolbar's delegate");
  PASS([toolbar displayMode] == NSToolbarDisplayModeIconOnly,
       "the toolbar shows the controls without labels, as the old bar did");
  PASS([toolbar autosavesConfiguration], "whether the toolbar is shown is remembered");
  PASS(![toolbar allowsUserCustomization],
       "the controls exist once, so the toolbar is not customized");

  NSArray *defaults = [delegate toolbarDefaultItemIdentifiers:toolbar];
  NSArray *expected = @[ AGToolbarBackItemIdentifier, NSToolbarFlexibleSpaceItemIdentifier,
                         AGToolbarSearchItemIdentifier ];
  PASS([defaults isEqualToArray:expected],
       "back arrow at the left, search field at the right, space between them");
  PASS([defaults isEqualToArray:[AGToolbar defaultItemIdentifiers]],
       "the delegate answers with the class's own list");

  NSArray *allowed = [delegate toolbarAllowedItemIdentifiers:toolbar];
  BOOL allAllowed = YES;
  for (NSString *identifier in defaults)
    if (![allowed containsObject:identifier])
      allAllowed = NO;
  PASS(allAllowed, "every default item is an allowed one");

  NSToolbarItem *backItem = [delegate toolbar:toolbar
                        itemForItemIdentifier:AGToolbarBackItemIdentifier
                    willBeInsertedIntoToolbar:YES];
  PASS(backItem != nil && [[[backItem view] subviews] firstObject] == back,
       "the back item carries the window controller's button, in a plain"
       " view the toolbar does not resize");
  PASS(NSEqualSizes([[backItem view] frame].size, [back frame].size),
       "the plain view is as big as the button");
  PASS([[backItem label] isEqualToString:@"Back"]
       && [[backItem toolTip] isEqualToString:@"Back"],
       "the back item is labeled and has a tooltip");
  PASS([back action] == @selector(goBack:),
       "the button still goes back");

  NSToolbarItem *searchItem = [delegate toolbar:toolbar
                          itemForItemIdentifier:AGToolbarSearchItemIdentifier
                      willBeInsertedIntoToolbar:YES];
  PASS(searchItem != nil && [[[searchItem view] subviews] firstObject] == search,
       "the search item carries the window controller's field");
  PASS([[searchItem label] isEqualToString:@"Search"],
       "the search item is labeled");
  PASS(NSEqualSizes([searchItem minSize], NSMakeSize(240, 22))
       && NSEqualSizes([searchItem maxSize], NSMakeSize(240, 22)),
       "the field keeps its width, so the flexible space puts it at the right edge");

  PASS([delegate toolbar:toolbar itemForItemIdentifier:@"AGToolbarNoSuchItem"
       willBeInsertedIntoToolbar:YES] == nil,
       "an unknown identifier gives no item");

  /* A configuration saved by an older version names other items; the
     toolbar would show those as they are. */
  NSUserDefaults *userDefaults = [NSUserDefaults standardUserDefaults];
  NSString *key = [@"NSToolbar Config " stringByAppendingString:AGToolbarIdentifier];
  [userDefaults setObject:@{ @"items" : @[ AGToolbarSearchItemIdentifier ],
                             @"isVisible" : @NO, @"displayMode" : @2, @"sizeMode" : @0 }
                   forKey:key];
  AGToolbar *later = [[AGToolbar alloc] initWithBackButton:back searchField:search];
  NSDictionary *saved = [userDefaults dictionaryForKey:key];
  PASS([saved[@"items"] isEqualToArray:[AGToolbar defaultItemIdentifiers]],
       "an old saved item list is replaced by the current one");
  PASS([saved[@"isVisible"] isEqual:@NO],
       "whether the user hid the toolbar is kept");
  PASS([[[later toolbar] items] count] == 3,
       "the toolbar shows the current items");
  [userDefaults removeObjectForKey:key];
  [later release];

  [arp release];
  return 0;
}
