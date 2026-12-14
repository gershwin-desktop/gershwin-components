/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLPreferencesWindow.h"
#import "PLEventGrouping.h"
#import "PLLayout.h"
#import "AppearanceMetrics.h"

NSString *const PLDefaultsCopyFiles = @"PictureLibraryCopyFiles";
NSString *const PLDefaultsEventSplit = @"PictureLibraryEventSplit";
NSString *const PLDefaultsShowTitles = @"PictureLibraryShowTitles";
NSString *const PLDefaultsShowRatings = @"PictureLibraryShowRatings";
NSString *const PLDefaultsSlideSeconds = @"PictureLibrarySlideSeconds";
NSString *const PLDefaultsThumbnailSize = @"PictureLibraryThumbnailSize";
NSString *const PLDefaultsExportFolder = @"PictureLibraryExportFolder";
NSString *const PLPreferencesDidChangeNotification = @"PLPreferencesDidChangeNotification";

void PLRegisterDefaults(void)
{
    [[NSUserDefaults standardUserDefaults] registerDefaults:@{
        PLDefaultsCopyFiles: @YES,
        PLDefaultsEventSplit: @(PLEventSplitDay),
        PLDefaultsShowTitles: @YES,
        PLDefaultsShowRatings: @YES,
        PLDefaultsSlideSeconds: @3,
        PLDefaultsThumbnailSize: @(METRICS_THUMBNAIL_DEFAULT_SIDE),
    }];
}

static const CGFloat kPaneWidth = 460;
static const CGFloat kLabelWidth = 90;
static const CGFloat kPopUpWidth = 220;

/// The slideshow's choices, in seconds.
static const NSInteger kSeconds[] = {2, 3, 5, 8, 10};

@implementation PLPreferencesWindow {
    NSString *_libraryPath;
    NSPanel *_panel;
    NSButton *_copyCheck;
    NSPopUpButton *_splitPopUp;
    NSButton *_titlesCheck;
    NSButton *_ratingsCheck;
    NSPopUpButton *_secondsPopUp;
}

- (instancetype)initWithLibraryPath:(NSString *)path
{
    self = [super init];
    if (self) {
        _libraryPath = [path copy];
    }
    return self;
}

- (void)build
{
    PLFormView *v = [[PLFormView alloc] initWithWidth:kPaneWidth margin:METRICS_CONTENT_SIDE_MARGIN];
    v.y = METRICS_CONTENT_TOP_MARGIN;
    v.labelWidth = kLabelWidth;
    CGFloat controlX = kLabelWidth + METRICS_SPACE_8;

    _copyCheck = PLMakeCheckbox(NSLocalizedString(@"Copy photos into the library folder", nil), self, @selector(changed:));
    [v addLabel:NSLocalizedString(@"Importing:", nil) controls:@[_copyCheck]];
    [v addNote:NSLocalizedString(@"Otherwise the photos stay where they are, and the library refers to them there.", nil)
             x:controlX + METRICS_CHECKBOX_TITLE_INDENT];
    [v addSpace:METRICS_SPACE_12];

    _splitPopUp = PLMakePopUp(@[NSLocalizedString(@"One event per day", nil), NSLocalizedString(@"One event per week", nil),
                                NSLocalizedString(@"A new event after 8 hours", nil), NSLocalizedString(@"One event per import", nil)],
                              kPopUpWidth, self, @selector(changed:));
    [v addLabel:NSLocalizedString(@"Events:", nil) controls:@[_splitPopUp]];
    [v addNote:NSLocalizedString(@"How the photos of an import are put into events.", nil) x:controlX];
    [v addSpace:METRICS_SPACE_20];

    _titlesCheck = PLMakeCheckbox(NSLocalizedString(@"Titles under the photos", nil), self, @selector(changed:));
    [v addLabel:NSLocalizedString(@"Show:", nil) controls:@[_titlesCheck]];
    [v addSpace:METRICS_RADIO_BUTTON_LINE_SPACING - METRICS_RADIO_BUTTON_SIZE];
    _ratingsCheck = PLMakeCheckbox(NSLocalizedString(@"Ratings under the photos", nil), self, @selector(changed:));
    [v addView:_ratingsCheck x:controlX];
    [v addSpace:METRICS_SPACE_20];

    NSMutableArray *titles = [NSMutableArray array];
    for (NSUInteger i = 0; i < sizeof(kSeconds) / sizeof(kSeconds[0]); i++) {
        [titles addObject:[NSString stringWithFormat:NSLocalizedString(@"%ld seconds per photo", nil), (long)kSeconds[i]]];
    }
    _secondsPopUp = PLMakePopUp(titles, kPopUpWidth, self, @selector(changed:));
    [v addLabel:NSLocalizedString(@"Slideshow:", nil) controls:@[_secondsPopUp]];
    [v addSpace:METRICS_SPACE_20];

    NSTextField *path = PLMakeLabel(_libraryPath ?: @"", METRICS_FONT_SYSTEM_REGULAR_11);
    [path setSelectable:YES];
    [[path cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
    [path setFrameSize:NSMakeSize([v rowWidth] - controlX, METRICS_SMALL_ROW_HEIGHT)];
    [v addLabel:NSLocalizedString(@"Library:", nil) controls:@[path]];
    [v addSpace:METRICS_CONTENT_BOTTOM_MARGIN - METRICS_CONTENT_SIDE_MARGIN];
    CGFloat height = [v finish];

    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, kPaneWidth, height)
                                        styleMask:NSTitledWindowMask | NSClosableWindowMask
                                          backing:NSBackingStoreBuffered defer:NO];
    [_panel setTitle:NSLocalizedString(@"Preferences", nil)];
    [_panel setReleasedWhenClosed:NO];
    [_panel setContentView:v];
}

- (void)show
{
    if (_panel == nil) {
        [self build];
        [_panel center];
    }
    [self refresh];
    [_panel makeKeyAndOrderFront:nil];
}

- (void)refresh
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [_copyCheck setState:[d boolForKey:PLDefaultsCopyFiles] ? NSOnState : NSOffState];
    NSInteger split = [d integerForKey:PLDefaultsEventSplit];
    [_splitPopUp selectItemAtIndex:split >= 0 && split < [_splitPopUp numberOfItems] ? split : 0];
    [_titlesCheck setState:[d boolForKey:PLDefaultsShowTitles] ? NSOnState : NSOffState];
    [_ratingsCheck setState:[d boolForKey:PLDefaultsShowRatings] ? NSOnState : NSOffState];
    NSInteger seconds = [d integerForKey:PLDefaultsSlideSeconds];
    NSInteger choice = 1;
    for (NSUInteger i = 0; i < sizeof(kSeconds) / sizeof(kSeconds[0]); i++) {
        if (kSeconds[i] == seconds) {
            choice = (NSInteger)i;
        }
    }
    [_secondsPopUp selectItemAtIndex:choice];
}

- (void)changed:(id)sender
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setBool:[_copyCheck state] == NSOnState forKey:PLDefaultsCopyFiles];
    [d setInteger:[_splitPopUp indexOfSelectedItem] forKey:PLDefaultsEventSplit];
    [d setBool:[_titlesCheck state] == NSOnState forKey:PLDefaultsShowTitles];
    [d setBool:[_ratingsCheck state] == NSOnState forKey:PLDefaultsShowRatings];
    NSInteger choice = MAX(0, [_secondsPopUp indexOfSelectedItem]);
    [d setInteger:kSeconds[choice] forKey:PLDefaultsSlideSeconds];
    [[NSNotificationCenter defaultCenter] postNotificationName:PLPreferencesDidChangeNotification object:nil];
}

@end
