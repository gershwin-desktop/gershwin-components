/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PlayerToolbar.h"
#import "AppearanceMetrics.h"

NSString *const PlayerRadioToolbarIdentifier = @"PlayerRadioToolbar";
NSString *const PlayerPodcastShowsToolbarIdentifier = @"PlayerPodcastShowsToolbar";
NSString *const PlayerPodcastEpisodesToolbarIdentifier = @"PlayerPodcastEpisodesToolbar";

NSString *const PlayerToolbarRadioSearchItemIdentifier = @"PlayerToolbarRadioSearch";
NSString *const PlayerToolbarPodcastSearchItemIdentifier = @"PlayerToolbarPodcastSearch";
NSString *const PlayerToolbarSubscribeItemIdentifier = @"PlayerToolbarSubscribe";
NSString *const PlayerToolbarBackItemIdentifier = @"PlayerToolbarBack";

// A search field is never narrower than this, and otherwise takes the whole
// row the other items leave, as it did before it moved into a toolbar
static const CGFloat kSearchMinWidth = 120.0;
static const CGFloat kSearchMaxWidth = 4000.0;

@implementation PlayerToolbars

- (NSToolbar *)makeToolbar:(NSString *)identifier
{
    NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier:identifier];
    // Each control exists once and the controller keeps driving it, so no
    // customization palette may take it out of its toolbar
    [toolbar setAllowsUserCustomization:NO];
    [toolbar setAutosavesConfiguration:YES];
    // The controls name themselves (placeholder, title), as they did before
    // they moved into a toolbar: labels under them would add nothing
    [toolbar setDisplayMode:NSToolbarDisplayModeIconOnly];
    [PlayerToolbars keepSavedItemsCurrent:identifier];
    [toolbar setDelegate:self];
    return toolbar;
}

// The toolbar shows the items saved with its configuration as they are,
// even when customization is off, so a later version that changes the
// items would still show the old ones. The sets are fixed, so the saved
// list is always the current one; only whether a toolbar is shown and its
// display mode are kept from what was saved
+ (void)keepSavedItemsCurrent:(NSString *)identifier
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *key = [@"NSToolbar Config " stringByAppendingString:identifier];
    NSDictionary *saved = [defaults dictionaryForKey:key];
    NSArray *items = [PlayerToolbars defaultItemIdentifiersForToolbar:identifier];
    if (saved != nil && ![[saved objectForKey:@"items"] isEqual:items]) {
        NSMutableDictionary *current = [[saved mutableCopy] autorelease];
        [current setObject:items forKey:@"items"];
        [defaults setObject:current forKey:key];
    }
}

- (instancetype)initWithRadioSearchField:(NSTextField *)radioSearchField
                      podcastSearchField:(NSTextField *)podcastSearchField
                         subscribeButton:(NSButton *)subscribeButton
                              backButton:(NSButton *)backButton
{
    self = [super init];
    if (self) {
        _radioSearchField = [radioSearchField retain];
        _podcastSearchField = [podcastSearchField retain];
        _subscribeButton = [subscribeButton retain];
        _backButton = [backButton retain];
        _radioToolbar = [self makeToolbar:PlayerRadioToolbarIdentifier];
        _showsToolbar = [self makeToolbar:PlayerPodcastShowsToolbarIdentifier];
        _episodesToolbar = [self makeToolbar:PlayerPodcastEpisodesToolbarIdentifier];
    }
    return self;
}

- (void)invalidate
{
    // NSToolbar keeps its delegate unretained
    [_radioToolbar setDelegate:nil];
    [_showsToolbar setDelegate:nil];
    [_episodesToolbar setDelegate:nil];
}

- (void)dealloc
{
    [self invalidate];
    [_radioToolbar release];
    [_showsToolbar release];
    [_episodesToolbar release];
    [_radioSearchField release];
    [_podcastSearchField release];
    [_subscribeButton release];
    [_backButton release];
    [super dealloc];
}

- (NSToolbar *)toolbarForScreen:(PlayerViewScreen)screen
{
    switch (screen) {
    case PlayerViewScreenRadio:
        return _radioToolbar;
    case PlayerViewScreenPodcastShows:
        return _showsToolbar;
    case PlayerViewScreenPodcastEpisodes:
        return _episodesToolbar;
    case PlayerViewScreenLocal:
    case PlayerViewScreenAudiobooks:
    case PlayerViewScreenAudiobookChapters:
        break;
    }
    return nil;
}

+ (NSArray *)defaultItemIdentifiersForToolbar:(NSString *)toolbarIdentifier
{
    if ([toolbarIdentifier isEqualToString:PlayerRadioToolbarIdentifier]) {
        return @[PlayerToolbarRadioSearchItemIdentifier];
    }
    if ([toolbarIdentifier isEqualToString:PlayerPodcastShowsToolbarIdentifier]) {
        return @[PlayerToolbarPodcastSearchItemIdentifier, PlayerToolbarSubscribeItemIdentifier];
    }
    if ([toolbarIdentifier isEqualToString:PlayerPodcastEpisodesToolbarIdentifier]) {
        return @[PlayerToolbarBackItemIdentifier];
    }
    return nil;
}

- (NSToolbarItem *)itemWithIdentifier:(NSString *)identifier
                                label:(NSString *)label
                                 view:(NSView *)view
                              minSize:(NSSize)minSize
                              maxSize:(NSSize)maxSize
{
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier:identifier] autorelease];
    [view setFrameSize:minSize];
    [item setLabel:label];
    [item setPaletteLabel:label];
    // The control's own tooltip, if any: setting the view hands the item's
    // tooltip to it, which would otherwise clear it
    [item setToolTip:[view toolTip]];
    // The toolbar sizes a control it holds directly to fit each time it
    // lays out, and drops it when that makes it taller than the bar; a
    // plain view is left as it is, and passes a new width on to the control
    NSView *holder = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, minSize.width,
                                                               minSize.height)] autorelease];
    [view setFrameOrigin:NSZeroPoint];
    [view setAutoresizingMask:NSViewWidthSizable];
    [holder setAutoresizesSubviews:YES];
    [holder addSubview:view];
    [item setView:holder];
    [item setMinSize:minSize];
    [item setMaxSize:maxSize];
    return item;
}

- (NSToolbarItem *)searchItem:(NSString *)identifier field:(NSTextField *)field
{
    NSString *label = [[field cell] placeholderString];
    return [self itemWithIdentifier:identifier
                              label:label ?: NSLocalizedString(@"Search", @"")
                               view:field
                            minSize:NSMakeSize(kSearchMinWidth, METRICS_TEXT_INPUT_FIELD_HEIGHT)
                            maxSize:NSMakeSize(kSearchMaxWidth, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
}

- (NSToolbarItem *)buttonItem:(NSString *)identifier
                        label:(NSString *)label
                       button:(NSButton *)button
{
    NSSize size = NSMakeSize(METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT);
    return [self itemWithIdentifier:identifier label:label view:button
                            minSize:size maxSize:size];
}

#pragma mark - NSToolbarDelegate

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar
        itemForItemIdentifier:(NSString *)identifier
    willBeInsertedIntoToolbar:(BOOL)flag
{
    if ([identifier isEqualToString:PlayerToolbarRadioSearchItemIdentifier]) {
        return [self searchItem:identifier field:_radioSearchField];
    }
    if ([identifier isEqualToString:PlayerToolbarPodcastSearchItemIdentifier]) {
        return [self searchItem:identifier field:_podcastSearchField];
    }
    if ([identifier isEqualToString:PlayerToolbarSubscribeItemIdentifier]) {
        // Labeled by its action, whichever of Subscribe and Unsubscribe the
        // button says for the chosen show
        return [self buttonItem:identifier label:NSLocalizedString(@"Subscribe", @"") button:_subscribeButton];
    }
    if ([identifier isEqualToString:PlayerToolbarBackItemIdentifier]) {
        return [self buttonItem:identifier label:NSLocalizedString(@"Shows", @"") button:_backButton];
    }
    return nil;
}

- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar
{
    return [PlayerToolbars defaultItemIdentifiersForToolbar:[toolbar identifier]];
}

- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar
{
    return [PlayerToolbars defaultItemIdentifiersForToolbar:[toolbar identifier]];
}

@end
