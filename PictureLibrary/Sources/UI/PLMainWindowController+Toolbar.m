/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <objc/runtime.h>
#import "PLMainWindowController+Private.h"
#import "PLGlyphs.h"
#import "AppearanceMetrics.h"

static NSString *const kToolbarIdentifier = @"PictureLibraryMainToolbar";
static NSString *const kImportItem = @"PictureLibraryImport";
static NSString *const kRotateItem = @"PictureLibraryRotate";
static NSString *const kEditItem = @"PictureLibraryEdit";
static NSString *const kInfoItem = @"PictureLibraryInfo";
static NSString *const kSlideshowItem = @"PictureLibrarySlideshow";
static NSString *const kExportItem = @"PictureLibraryExport";
static NSString *const kSearchItem = @"PictureLibrarySearch";

static char kToolbarDelegateKey;
static char kSegmentActionsKey;

/// Toolbar controls are as high as a text field.
static const CGFloat kControlHeight = METRICS_TEXT_INPUT_FIELD_HEIGHT;
static const CGFloat kGlyphSide = 16.0;

@implementation PLMainWindowController (Toolbar)

/// Each segment sends its own action (names in ACTIONS).
- (NSSegmentedControl *)segmentsWithGlyphs:(NSArray *)glyphs tips:(NSArray *)tips actions:(NSArray *)actions
{
    NSSegmentedControl *c = [[NSSegmentedControl alloc] initWithFrame:
                             NSMakeRect(0, 0, METRICS_TOOLBAR_SEGMENT_WIDTH * [glyphs count], kControlHeight)];
    [c setSegmentCount:[glyphs count]];
    for (NSUInteger i = 0; i < [glyphs count]; i++) {
        [c setImage:[PLGlyphs imageNamed:glyphs[i] size:kGlyphSide color:nil] forSegment:i];
        [c setWidth:METRICS_TOOLBAR_SEGMENT_WIDTH forSegment:i];
        [[c cell] setToolTip:tips[i] forSegment:i];
    }
    [[c cell] setTrackingMode:NSSegmentSwitchTrackingMomentary];
    [c setTarget:self];
    [c setAction:@selector(segmentClicked:)];
    objc_setAssociatedObject(c, &kSegmentActionsKey, actions, OBJC_ASSOCIATION_RETAIN);
    // Fitted to the segments, so each picture is in the middle of its own
    [c sizeToFit];
    [c setFrameSize:NSMakeSize(NSWidth([c frame]), kControlHeight)];
    return c;
}

- (void)buildToolbarControls
{
    self.importControl = [self segmentsWithGlyphs:@[@"import"] tips:@[NSLocalizedString(@"Import photos", nil)]
                                           actions:@[@"importPhotos:"]];
    self.rotateControl = [self segmentsWithGlyphs:@[@"rotateLeft", @"rotateRight"]
                                             tips:@[NSLocalizedString(@"Rotate left", nil), NSLocalizedString(@"Rotate right", nil)]
                                           actions:@[@"rotateLeft:", @"rotateRight:"]];
    self.editControl = [self segmentsWithGlyphs:@[@"edit"] tips:@[NSLocalizedString(@"Edit the photo", nil)]
                                         actions:@[@"editPhoto:"]];
    self.infoControl = [self segmentsWithGlyphs:@[@"info"] tips:@[NSLocalizedString(@"Show or hide the Info panel", nil)]
                                         actions:@[@"toggleInfo:"]];
    self.slideshowControl = [self segmentsWithGlyphs:@[@"slideshow"] tips:@[NSLocalizedString(@"Play a slideshow", nil)]
                                              actions:@[@"startSlideshow:"]];
    self.exportControl = [self segmentsWithGlyphs:@[@"export"] tips:@[NSLocalizedString(@"Export the photos", nil)]
                                           actions:@[@"exportPhotos:"]];
    self.searchField = [[NSSearchField alloc] initWithFrame:NSMakeRect(0, 0, METRICS_TOOLBAR_SEARCH_WIDTH,
                                                                       kControlHeight)];
    [self.searchField setTarget:self];
    [self.searchField setAction:@selector(searchChanged:)];
    [self.searchField setDelegate:self];
}

- (void)segmentClicked:(NSSegmentedControl *)sender
{
    // The gui library leaves a momentary segment selected after the
    // click, so it would stay lit as if it were a switch
    NSInteger i = [sender selectedSegment];
    if (i < 0) {
        return;
    }
    [sender setSelected:NO forSegment:i];
    NSArray *actions = objc_getAssociatedObject(sender, &kSegmentActionsKey);
    if ((NSUInteger)i < [actions count]) {
        [NSApp sendAction:NSSelectorFromString(actions[i]) to:self from:sender];
    }
}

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
    [toolbar setDelegate:(id)self];
    // The toolbar keeps its delegate unretained but may outlive the
    // window in the gui library's list of toolbars; it keeps this object,
    // so it never asks a delegate that is gone
    objc_setAssociatedObject(toolbar, &kToolbarDelegateKey, self, OBJC_ASSOCIATION_RETAIN);
    return toolbar;
}

- (NSToolbarItem *)toolbarItem:(NSString *)identifier label:(NSString *)label view:(NSView *)view
{
    NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:identifier];
    NSSize size = [view frame].size;
    // The toolbar sizes a control to fit each time it lays out, and drops
    // it when that makes it taller than the bar; a plain holder keeps the
    // control at its own size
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

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSString *)identifier
 willBeInsertedIntoToolbar:(BOOL)flag
{
    if ([identifier isEqual:kImportItem]) {
        return [self toolbarItem:identifier label:NSLocalizedString(@"Import", nil) view:self.importControl];
    }
    if ([identifier isEqual:kRotateItem]) {
        return [self toolbarItem:identifier label:NSLocalizedString(@"Rotate", nil) view:self.rotateControl];
    }
    if ([identifier isEqual:kEditItem]) {
        return [self toolbarItem:identifier label:NSLocalizedString(@"Edit", nil) view:self.editControl];
    }
    if ([identifier isEqual:kInfoItem]) {
        return [self toolbarItem:identifier label:NSLocalizedString(@"Info", nil) view:self.infoControl];
    }
    if ([identifier isEqual:kSlideshowItem]) {
        return [self toolbarItem:identifier label:NSLocalizedString(@"Slideshow", nil) view:self.slideshowControl];
    }
    if ([identifier isEqual:kExportItem]) {
        return [self toolbarItem:identifier label:NSLocalizedString(@"Export", nil) view:self.exportControl];
    }
    if ([identifier isEqual:kSearchItem]) {
        return [self toolbarItem:identifier label:NSLocalizedString(@"Search", nil) view:self.searchField];
    }
    return nil;
}

- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar
{
    // The flexible space is the only item that changes width: the
    // toolbar hands out spare width in one pass
    return @[kImportItem, kRotateItem, kEditItem, kInfoItem, kSlideshowItem, kExportItem,
             NSToolbarFlexibleSpaceItemIdentifier, kSearchItem];
}

- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar
{
    return [self toolbarDefaultItemIdentifiers:toolbar];
}

@end
