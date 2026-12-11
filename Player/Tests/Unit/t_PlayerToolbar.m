/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PlayerToolbar.m - the toolbars of the radio and podcast screens: which
 * screen has which, the items each starts with, that every item carries the
 * controller's own control, and that the window saves its frame with the
 * toolbar in it. Toolbar items and windows need NSApp, so this test needs an
 * X display (DISPLAY). */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "PlayerToolbar.h"
#import "PlayerViews.h"
#import "GSTestPlainTheme.h"

static NSToolbarItem *itemOf(NSToolbar *toolbar, NSString *identifier)
{
  return [[toolbar delegate] toolbar:toolbar
               itemForItemIdentifier:identifier
           willBeInsertedIntoToolbar:YES];
}

/* The control of an item, which sits alone in a plain view. */
static id controlOf(NSToolbarItem *item)
{
  return [[[item view] subviews] firstObject];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  GSTestUsePlainTheme();
  [NSApplication sharedApplication];

  NSSearchField *radioSearch = [[[NSSearchField alloc] initWithFrame:NSZeroRect] autorelease];
  [[radioSearch cell] setPlaceholderString:@"Search Radio Stations"];
  [radioSearch setAction:@selector(radioSearch:)];
  NSSearchField *podcastSearch = [[[NSSearchField alloc] initWithFrame:NSZeroRect] autorelease];
  [[podcastSearch cell] setPlaceholderString:@"Search Podcasts"];
  NSButton *subscribe = [[[NSButton alloc] initWithFrame:NSZeroRect] autorelease];
  [subscribe setTitle:@"Subscribe"];
  [subscribe setAction:@selector(toggleSubscribe:)];
  NSButton *back = [[[NSButton alloc] initWithFrame:NSZeroRect] autorelease];
  [back setTitle:@"< Shows"];
  [back setAction:@selector(backToShows:)];

  PlayerToolbars *toolbars = [[PlayerToolbars alloc] initWithRadioSearchField:radioSearch
                                                           podcastSearchField:podcastSearch
                                                              subscribeButton:subscribe
                                                                   backButton:back];

  START_SET("which screen has which toolbar")
    PASS([toolbars toolbarForScreen:PlayerViewScreenLocal] == nil,
         "the local player has no toolbar");
    PASS([[[toolbars toolbarForScreen:PlayerViewScreenRadio] identifier]
            isEqualToString:PlayerRadioToolbarIdentifier],
         "the radio has its own toolbar");
    PASS([[[toolbars toolbarForScreen:PlayerViewScreenPodcastShows] identifier]
            isEqualToString:PlayerPodcastShowsToolbarIdentifier],
         "the podcast shows have their own toolbar");
    PASS([[[toolbars toolbarForScreen:PlayerViewScreenPodcastEpisodes] identifier]
            isEqualToString:PlayerPodcastEpisodesToolbarIdentifier],
         "a show's episodes have their own toolbar");
    PASS([toolbars toolbarForScreen:PlayerViewScreenRadio]
           == [toolbars toolbarForScreen:PlayerViewScreenRadio],
         "a screen gets the same toolbar every time");
  END_SET("which screen has which toolbar")

  START_SET("how the toolbars behave")
    PlayerViewScreen screens[] = { PlayerViewScreenRadio, PlayerViewScreenPodcastShows,
                                   PlayerViewScreenPodcastEpisodes };
    BOOL delegated = YES, iconsOnly = YES, fixed = YES, saved = YES;
    for (unsigned i = 0; i < sizeof(screens) / sizeof(screens[0]); i++) {
      NSToolbar *toolbar = [toolbars toolbarForScreen:screens[i]];
      delegated = delegated && [toolbar delegate] == (id)toolbars;
      iconsOnly = iconsOnly && [toolbar displayMode] == NSToolbarDisplayModeIconOnly;
      fixed = fixed && ![toolbar allowsUserCustomization];
      saved = saved && [toolbar autosavesConfiguration];
    }
    PASS(delegated, "every toolbar asks the same delegate for its items");
    PASS(iconsOnly, "every toolbar shows its controls without labels");
    PASS(fixed, "no toolbar is customized: each control exists once");
    PASS(saved, "every toolbar saves its configuration");
  END_SET("how the toolbars behave")

  START_SET("items")
    NSToolbar *radio = [toolbars toolbarForScreen:PlayerViewScreenRadio];
    NSToolbar *shows = [toolbars toolbarForScreen:PlayerViewScreenPodcastShows];
    NSToolbar *episodes = [toolbars toolbarForScreen:PlayerViewScreenPodcastEpisodes];

    PASS_EQUAL([[radio delegate] toolbarDefaultItemIdentifiers:radio],
               (@[PlayerToolbarRadioSearchItemIdentifier]),
               "the radio's toolbar is its search field");
    PASS_EQUAL([[shows delegate] toolbarDefaultItemIdentifiers:shows],
               (@[PlayerToolbarPodcastSearchItemIdentifier, PlayerToolbarSubscribeItemIdentifier]),
               "the shows' toolbar is the search field, then Subscribe at the right");
    PASS_EQUAL([[episodes delegate] toolbarDefaultItemIdentifiers:episodes],
               (@[PlayerToolbarBackItemIdentifier]),
               "the episodes' toolbar is the way back to the shows");
    PASS([PlayerToolbars defaultItemIdentifiersForToolbar:@"PlayerNoSuchToolbar"] == nil,
         "an unknown toolbar has no items");

    BOOL allAllowed = YES, allMade = YES;
    NSArray *all = @[radio, shows, episodes];
    for (NSToolbar *toolbar in all) {
      NSArray *allowed = [[toolbar delegate] toolbarAllowedItemIdentifiers:toolbar];
      for (NSString *identifier in [[toolbar delegate] toolbarDefaultItemIdentifiers:toolbar]) {
        allAllowed = allAllowed && [allowed containsObject:identifier];
        allMade = allMade && itemOf(toolbar, identifier) != nil;
      }
    }
    PASS(allAllowed, "every default item is an allowed one");
    PASS(allMade, "the delegate makes every default item");

    NSToolbarItem *item = itemOf(radio, PlayerToolbarRadioSearchItemIdentifier);
    PASS(controlOf(item) == radioSearch && [radioSearch action] == @selector(radioSearch:),
         "the radio search item is the controller's field, still searching");
    PASS([[[item view] subviews] count] == 1
         && ([radioSearch autoresizingMask] & NSViewWidthSizable),
         "alone in a plain view the toolbar leaves as it is, which passes a"
         " new width on to the field");
    PASS([[item label] isEqualToString:@"Search Radio Stations"],
         "and is labeled like the field's placeholder");
    PASS([item maxSize].width > [item minSize].width,
         "a search field grows with the window, taking the whole row");

    item = itemOf(shows, PlayerToolbarPodcastSearchItemIdentifier);
    PASS(controlOf(item) == podcastSearch, "the podcast search item is the controller's field");
    item = itemOf(shows, PlayerToolbarSubscribeItemIdentifier);
    PASS(controlOf(item) == subscribe && [subscribe action] == @selector(toggleSubscribe:),
         "the subscribe item is the controller's button, still subscribing");
    PASS(NSEqualSizes([item minSize], [item maxSize]), "and keeps its size");
    item = itemOf(episodes, PlayerToolbarBackItemIdentifier);
    PASS(controlOf(item) == back && [back action] == @selector(backToShows:),
         "the back item is the controller's button, still going back");
    PASS(itemOf(radio, @"PlayerNoSuchItem") == nil,
         "an unknown identifier gives no item");
  END_SET("items")

  START_SET("saved frame")
    PlayerWindow *window = [[PlayerWindow alloc]
        initWithContentRect:NSMakeRect(100, 100, 400, 300)
                  styleMask:NSTitledWindowMask | NSResizableWindowMask
                    backing:NSBackingStoreBuffered
                      defer:YES];
    NSRect frame = [window frame];
    [window setToolbar:[toolbars toolbarForScreen:PlayerViewScreenRadio]];
    PASS(NSHeight([window frame]) > NSHeight(frame),
         "a toolbar has a height (the window grows by it until the frame is put back)");
    [window setFrame:frame display:NO];
    NSArray *fields = [[window stringWithSavedFrame]
        componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    PASS([fields count] >= 4 && [[fields objectAtIndex:3] intValue] == (int)NSHeight(frame),
         "the saved height is the whole frame, toolbar included");
    PASS([[fields objectAtIndex:1] intValue] == (int)NSMinY(frame),
         "and so is the saved bottom");
    [window setToolbar:nil];
    [window release];
  END_SET("saved frame")

  START_SET("saved items")
    /* A configuration saved by an older version names other items; the
       toolbar would show those as they are. */
    NSUserDefaults *userDefaults = [NSUserDefaults standardUserDefaults];
    NSString *key = [@"NSToolbar Config " stringByAppendingString:PlayerPodcastShowsToolbarIdentifier];
    [userDefaults setObject:@{ @"items" : @[ PlayerToolbarSubscribeItemIdentifier ],
                               @"isVisible" : @YES, @"displayMode" : @2, @"sizeMode" : @0 }
                     forKey:key];
    PlayerToolbars *later = [[[PlayerToolbars alloc] initWithRadioSearchField:radioSearch
                                                           podcastSearchField:podcastSearch
                                                              subscribeButton:subscribe
                                                                   backButton:back] autorelease];
    PASS([[[userDefaults dictionaryForKey:key] objectForKey:@"items"]
             isEqualToArray:[PlayerToolbars defaultItemIdentifiersForToolbar:
                                               PlayerPodcastShowsToolbarIdentifier]],
         "an old saved item list is replaced by the current one");
    PASS([[[later toolbarForScreen:PlayerViewScreenPodcastShows] items] count] == 2,
         "the toolbar shows the current items");
    [userDefaults removeObjectForKey:key];
    [later invalidate];
  END_SET("saved items")

  [toolbars invalidate];
  [toolbars release];
  [arp release];
  return 0;
}
