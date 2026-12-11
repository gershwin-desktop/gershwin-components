/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AGToolbar.h"

NSString *const AGToolbarIdentifier = @"AGMainWindowToolbar";
NSString *const AGToolbarBackItemIdentifier = @"AGToolbarBack";
NSString *const AGToolbarSearchItemIdentifier = @"AGToolbarSearch";

@implementation AGToolbar
{
  NSButton *_backButton;
  NSTextField *_searchField;
}

- (instancetype)initWithBackButton:(NSButton *)backButton searchField:(NSTextField *)searchField
{
  self = [super init];
  if (self != nil)
    {
      _backButton = backButton;
      _searchField = searchField;
      _toolbar = [[NSToolbar alloc] initWithIdentifier:AGToolbarIdentifier];
      /* Each control exists once and the window controller holds on to
         it, so the items cannot be handed out a second time to a
         customization palette; there are only two of them anyway. */
      [_toolbar setAllowsUserCustomization:NO];
      /* Remembers whether the user hid the toolbar. */
      [_toolbar setAutosavesConfiguration:YES];
      /* The controls speak for themselves, as they did before they moved
         into a toolbar: a label under the arrow or the field adds nothing. */
      [_toolbar setDisplayMode:NSToolbarDisplayModeIconOnly];
      [AGToolbar keepSavedItemsCurrent];
      [_toolbar setDelegate:self];
    }
  return self;
}

/* The toolbar shows the items saved with its configuration as they are,
   even when customization is off, so a later version that changes the
   items would still show the old ones. The set is fixed, so the saved
   list is always the current one; only whether the toolbar is shown and
   its display mode are the user's. */
+ (void)keepSavedItemsCurrent
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSString *key = [@"NSToolbar Config " stringByAppendingString:AGToolbarIdentifier];
  NSDictionary *saved = [defaults dictionaryForKey:key];
  NSArray *items = [AGToolbar defaultItemIdentifiers];
  if (saved != nil && ![saved[@"items"] isEqual:items])
    {
      NSMutableDictionary *current = [saved mutableCopy];
      current[@"items"] = items;
      [defaults setObject:current forKey:key];
    }
}

+ (NSArray<NSString *> *)defaultItemIdentifiers
{
  return @[ AGToolbarBackItemIdentifier, NSToolbarFlexibleSpaceItemIdentifier,
            AGToolbarSearchItemIdentifier ];
}

- (NSToolbarItem *)itemWithIdentifier:(NSString *)identifier
                                label:(NSString *)label
                                 view:(NSView *)view
{
  NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:identifier];
  NSSize size = [view frame].size;
  [item setLabel:label];
  [item setPaletteLabel:label];
  [item setToolTip:label];
  /* The toolbar sizes a control it holds directly to fit each time it
     lays out, and drops it when that makes it taller than the bar, as
     showing a hidden toolbar does; a plain view of the control's size is
     left as it is. */
  NSView *holder = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)];
  [view setFrameOrigin:NSZeroPoint];
  [holder addSubview:view];
  [item setView:holder];
  /* Fixed sizes: the flexible space between the two takes what the window
     gives, which keeps the field at the right edge as the window grows. */
  [item setMinSize:size];
  [item setMaxSize:size];
  return item;
}

#pragma mark - NSToolbarDelegate

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar
        itemForItemIdentifier:(NSString *)identifier
    willBeInsertedIntoToolbar:(BOOL)flag
{
  (void)toolbar; (void)flag;
  if ([identifier isEqualToString:AGToolbarBackItemIdentifier])
    return [self itemWithIdentifier:identifier
                              label:NSLocalizedString(@"Back", @"")
                               view:_backButton];
  if ([identifier isEqualToString:AGToolbarSearchItemIdentifier])
    return [self itemWithIdentifier:identifier
                              label:NSLocalizedString(@"Search", @"")
                               view:_searchField];
  return nil;
}

- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar
{
  (void)toolbar;
  return [AGToolbar defaultItemIdentifiers];
}

- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar
{
  (void)toolbar;
  return [AGToolbar defaultItemIdentifiers];
}

@end
