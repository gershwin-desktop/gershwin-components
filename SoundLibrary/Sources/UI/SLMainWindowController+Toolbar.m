/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLMainWindowController+Private.h"
#import "SLGlyphs.h"
#import "SLStatusDisplay.h"
#import "AppearanceMetrics.h"

static NSString *const kToolbarIdentifier = @"SoundLibraryMainToolbar";
static NSString *const kTransportItem = @"SoundLibraryTransport";
static NSString *const kVolumeItem = @"SoundLibraryVolume";
static NSString *const kDisplayItem = @"SoundLibraryDisplay";
static NSString *const kViewModeItem = @"SoundLibraryViewMode";
static NSString *const kSearchItem = @"SoundLibrarySearch";

// The status display is the only item that changes width: the toolbar
// hands out spare width in one pass, so when two items reach their
// widest the width the second one could not take stays unused
static const CGFloat kDisplayMinWidth = 200.0;
static const CGFloat kDisplayMaxWidth = 520.0;
static const CGFloat kSearchWidth = 150.0;
static const CGFloat kVolumeIconSize = METRICS_BEVEL_ICON_SIDE;

@implementation SLMainWindowController (Toolbar)

- (NSToolbar *)makeToolbar
{
    NSString *configKey = [@"NSToolbar Config " stringByAppendingString:kToolbarIdentifier];
    NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier:kToolbarIdentifier];
    // The items show the window's own controls, which a palette of copies
    // could not, so the set is fixed; whether it is shown is remembered
    [toolbar setAllowsUserCustomization:NO];
    [toolbar setAutosavesConfiguration:YES];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSDictionary *saved = [defaults dictionaryForKey:configKey];
    if (saved == nil) {
        [toolbar setDisplayMode:NSToolbarDisplayModeIconOnly];
    } else {
        // The toolbar would show the items saved with it, which a later
        // version may no longer have; the set is fixed, so it is always
        // the current one
        NSArray *items = [self toolbarDefaultItemIdentifiers:toolbar];
        if (![saved[@"items"] isEqual:items]) {
            NSMutableDictionary *current = [saved mutableCopy];
            current[@"items"] = items;
            [defaults setObject:current forKey:configKey];
        }
    }
    [toolbar setDelegate:self];
    return toolbar;
}

- (NSToolbarItem *)toolbarItem:(NSString *)identifier label:(NSString *)label view:(NSView *)view
{
    // Shown as icons only, an item is as wide as its view; GSToolbarView
    // shares the flexible space out by the items' minimum sizes
    NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:identifier];
    NSSize size = [view frame].size;
    // The toolbar sizes a control to fit each time it lays out, and drops
    // it when that makes it taller than the bar (as showing a hidden
    // toolbar did); a plain holder keeps the control at its own size
    NSView *holder = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)];
    [holder setAutoresizesSubviews:YES];
    [view setFrameOrigin:NSZeroPoint];
    [view setAutoresizingMask:NSViewWidthSizable];
    [holder addSubview:view];
    [item setLabel:label];
    [item setPaletteLabel:label];
    [item setView:holder];
    [item setMinSize:size];
    [item setMaxSize:size];
    return item;
}

// The toolbar puts space of its own between items; the transport
// buttons share one item, so they can go METRICS_SPACE_8 apart
- (NSView *)transportView
{
    NSArray *buttons = @[self.previousButton, self.playButton, self.nextButton];
    CGFloat width = 0;
    CGFloat height = 0;
    for (NSButton *button in buttons) {
        width += NSWidth([button frame]);
        height = MAX(height, NSHeight([button frame]));
    }
    width += ([buttons count] - 1) * METRICS_SPACE_8;
    NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, width, height)];
    CGFloat x = 0;
    for (NSButton *button in buttons) {
        [button setFrameOrigin:NSMakePoint(x, floor((height - NSHeight([button frame])) / 2))];
        [view addSubview:button];
        x = NSMaxX([button frame]) + METRICS_SPACE_8;
    }
    return view;
}

- (NSView *)volumeView
{
    CGFloat sliderWidth = NSWidth([self.volumeSlider frame]);
    CGFloat sliderHeight = NSHeight([self.volumeSlider frame]);
    CGFloat width = 2 * (kVolumeIconSize + METRICS_SPACE_8) + sliderWidth;
    NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, width, sliderHeight)];
    CGFloat iconY = floor((sliderHeight - kVolumeIconSize) / 2);
    NSImageView *low = [[NSImageView alloc] initWithFrame:NSMakeRect(0, iconY, kVolumeIconSize, kVolumeIconSize)];
    [low setImage:[SLGlyphs imageNamed:@"volumeLow" size:kVolumeIconSize color:nil]];
    [view addSubview:low];
    [self.volumeSlider setFrameOrigin:NSMakePoint(kVolumeIconSize + METRICS_SPACE_8, 0)];
    [view addSubview:self.volumeSlider];
    NSImageView *high = [[NSImageView alloc] initWithFrame:NSMakeRect(width - kVolumeIconSize, iconY,
                                                                      kVolumeIconSize, kVolumeIconSize)];
    [high setImage:[SLGlyphs imageNamed:@"volumeHigh" size:kVolumeIconSize color:nil]];
    [view addSubview:high];
    return view;
}

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSString *)identifier
 willBeInsertedIntoToolbar:(BOOL)flag
{
    if ([identifier isEqual:kTransportItem]) {
        return [self toolbarItem:identifier label:NSLocalizedString(@"Controls", nil) view:[self transportView]];
    }
    if ([identifier isEqual:kVolumeItem]) {
        return [self toolbarItem:identifier label:NSLocalizedString(@"Volume", nil) view:[self volumeView]];
    }
    if ([identifier isEqual:kViewModeItem]) {
        return [self toolbarItem:identifier label:NSLocalizedString(@"View", nil) view:self.viewModeControl];
    }
    if ([identifier isEqual:kDisplayItem]) {
        NSToolbarItem *item = [self toolbarItem:identifier label:NSLocalizedString(@"Now Playing", nil) view:self.display];
        // The one item that gives way when the window narrows
        [item setMinSize:NSMakeSize(kDisplayMinWidth, NSHeight([self.display frame]))];
        [item setMaxSize:NSMakeSize(kDisplayMaxWidth, NSHeight([self.display frame]))];
        return item;
    }
    if ([identifier isEqual:kSearchItem]) {
        // The holder takes the field's width, which the toolbar keeps
        [self.searchField setFrameSize:NSMakeSize(kSearchWidth, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
        NSToolbarItem *item = [self toolbarItem:identifier label:NSLocalizedString(@"Search", nil) view:self.searchField];
        [item setMinSize:NSMakeSize(kSearchWidth, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
        [item setMaxSize:NSMakeSize(kSearchWidth, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
        return item;
    }
    return nil;
}

- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar
{
    // The display between flexible spaces stays in the middle
    return @[kTransportItem, kVolumeItem, NSToolbarFlexibleSpaceItemIdentifier,
             kDisplayItem, NSToolbarFlexibleSpaceItemIdentifier, kViewModeItem, kSearchItem];
}

- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar
{
    return [self toolbarDefaultItemIdentifiers:toolbar];
}

@end
