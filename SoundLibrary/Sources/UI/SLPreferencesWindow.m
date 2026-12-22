/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLPreferencesWindow.h"
#import "SLPlaybackController.h"
#import "SLLibraryStore.h"
#import "SLTagSync.h"
#import "SLConverter.h"
#import "SLPodcastCenter.h"
#import "SLLayout.h"

// The width of each tab's pane; the window is as tall as the tallest
static const CGFloat kPaneWidth = 480;
static const CGFloat kShufflePopUpWidth = 160;
static const CGFloat kConvertPopUpWidth = 140;
static const CGFloat kBitRatePopUpWidth = 110;
static const CGFloat kCrossfadeSliderWidth = 200;
// Room for the longest value the crossfade label shows
static const CGFloat kCrossfadeLabelWidth = 90;

@implementation SLPreferencesWindow
{
    SLPlaybackController *_playback;
    SLLibraryStore *_store;
    NSPanel *_panel;
    // General
    NSPopUpButton *_shufflePopUp;
    NSButton *_composerCheck;
    // Playback
    NSButton *_fadeCheck;
    NSButton *_crossfadeCheck;
    NSSlider *_crossfadeSlider;
    NSTextField *_crossfadeLabel;
    NSButton *_levelingCheck;
    // Advanced
    NSTextField *_folderField;
    NSButton *_copyCheck;
    NSButton *_organizeCheck;
    NSButton *_writeTagsCheck;
    NSButton *_podcastCheck;
    NSPopUpButton *_refreshPopUp;
    NSPopUpButton *_convertPopUp;
    NSPopUpButton *_bitRatePopUp;
}

- (instancetype)initWithPlayback:(SLPlaybackController *)playback store:(SLLibraryStore *)store
{
    self = [super init];
    if (self) {
        _playback = playback;
        _store = store;
    }
    return self;
}

#pragma mark - Building

- (NSButton *)check:(NSString *)title action:(SEL)action
{
    return SLMakeCheckbox(title, self, action);
}

- (SLFormView *)pane
{
    return [[SLFormView alloc] initWithWidth:kPaneWidth margin:METRICS_SPACE_16];
}

- (NSView *)buildGeneral
{
    SLFormView *v = [self pane];
    _shufflePopUp = SLMakePopUp(@[NSLocalizedString(@"Songs", nil), NSLocalizedString(@"Albums", nil), NSLocalizedString(@"Groupings", nil)], kShufflePopUpWidth,
                                self, @selector(shuffleModeChosen:));
    [v addLabel:NSLocalizedString(@"Shuffle by:", nil) controls:@[_shufflePopUp]];
    [v addNote:NSLocalizedString(@"Albums and groupings keep their songs together, in order.", nil)
             x:[v xOf:_shufflePopUp]];
    [v addSpace:METRICS_SPACE_20];
    _composerCheck = [self check:NSLocalizedString(@"Show Composer in the column browser", nil) action:@selector(composerToggled:)];
    [v addView:_composerCheck x:0];
    [v addSpace:METRICS_SPACE_20];
    _podcastCheck = [self check:NSLocalizedString(@"Download new podcast episodes automatically", nil)
                         action:@selector(podcastDownloadToggled:)];
    _refreshPopUp = SLMakePopUp(@[NSLocalizedString(@"Every hour", nil), NSLocalizedString(@"Every day", nil),
                                  NSLocalizedString(@"Every week", nil), NSLocalizedString(@"Manually", nil)],
                                kShufflePopUpWidth, self, @selector(refreshIntervalChosen:));
    [v addLabel:NSLocalizedString(@"Check for new episodes:", nil) controls:@[_refreshPopUp]];
    [v addSpace:METRICS_SPACE_8];
    [v addView:_podcastCheck x:0];
    [v addNote:NSLocalizedString(@"Each podcast can be set otherwise in its settings.", nil) x:METRICS_CHECKBOX_TITLE_INDENT];
    [v finish];
    return v;
}

- (NSView *)buildPlayback
{
    SLFormView *v = [self pane];
    _fadeCheck = [self check:NSLocalizedString(@"Fade in and out when pausing, stopping and switching", nil)
                      action:@selector(fadeToggled:)];
    [v addView:_fadeCheck x:0];
    [v addNote:NSLocalizedString(@"Also when quitting while something plays, and for radio and podcasts.", nil)
             x:METRICS_CHECKBOX_TITLE_INDENT];
    [v addSpace:METRICS_SPACE_20];

    _crossfadeCheck = [self check:NSLocalizedString(@"Crossfade songs:", nil) action:@selector(crossfadeToggled:)];
    _crossfadeSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(0, 0, kCrossfadeSliderWidth,
                                                                  METRICS_SLIDER_HEIGHT)];
    [_crossfadeSlider setMinValue:1];
    [_crossfadeSlider setMaxValue:12];
    // What crossfading starts with when switched on
    [_crossfadeSlider setDoubleValue:6];
    [_crossfadeSlider setContinuous:YES];
    [_crossfadeSlider setTarget:self];
    [_crossfadeSlider setAction:@selector(crossfadeMoved:)];
    _crossfadeLabel = SLMakeLabel(@"", nil);
    [_crossfadeLabel setFrameSize:NSMakeSize(kCrossfadeLabelWidth, NSHeight([_crossfadeLabel frame]))];
    // The checkbox is the row's label: the slider and its value follow it
    CGFloat top = v.y;
    [v addView:_crossfadeCheck x:0];
    CGFloat sliderX = NSWidth([_crossfadeCheck frame]) + METRICS_SPACE_8;
    v.y = top;
    [v addView:_crossfadeSlider x:sliderX];
    v.y = top;
    [v addView:_crossfadeLabel x:sliderX + kCrossfadeSliderWidth + METRICS_SPACE_8];
    v.y = top + METRICS_SLIDER_HEIGHT;
    NSTextField *shortest = SLMakeLabel(NSLocalizedString(@"1 second", nil), METRICS_FONT_LABEL_10);
    NSTextField *longest = SLMakeLabel(NSLocalizedString(@"12 seconds", nil), METRICS_FONT_LABEL_10);
    [v addView:shortest x:sliderX];
    v.y -= NSHeight([shortest frame]);
    [v addView:longest x:sliderX + kCrossfadeSliderWidth - NSWidth([longest frame])];
    [v addSpace:METRICS_SPACE_20];

    _levelingCheck = [self check:NSLocalizedString(@"Level loudness", nil) action:@selector(levelingToggled:)];
    [v addView:_levelingCheck x:0];
    [v addNote:NSLocalizedString(@"Plays every song at the same loudness. Songs are measured once, in the background.", nil)
             x:METRICS_CHECKBOX_TITLE_INDENT];
    [v addSpace:METRICS_SPACE_20];
    [v addView:SLMakePushButton(NSLocalizedString(@"Equalizer...", nil), self, @selector(showEqualizer:)) x:0];
    [v finish];
    return v;
}

- (NSView *)buildAdvanced
{
    SLFormView *v = [self pane];
    [v addView:SLMakeLabel(NSLocalizedString(@"Music folder location:", nil), nil) x:0];
    [v addSpace:METRICS_SPACE_8];
    _folderField = SLMakeLabel(@"", nil);
    [_folderField setFrameSize:NSMakeSize([v rowWidth], METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    [_folderField setBordered:YES];
    [_folderField setDrawsBackground:YES];
    [_folderField setBackgroundColor:[NSColor whiteColor]];
    [[_folderField cell] setWraps:NO];
    [[_folderField cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
    [v addView:_folderField x:0];
    [v addSpace:METRICS_BUTTON_VERT_INTERSPACE];
    // Reset is the alternate to Change..., so it goes to its left
    NSButton *reset = SLMakePushButton(NSLocalizedString(@"Reset", nil), self, @selector(resetFolder:));
    NSButton *change = SLMakePushButton(NSLocalizedString(@"Change...", nil), self, @selector(changeFolder:));
    CGFloat top = v.y;
    [v addView:change x:[v rowWidth] - NSWidth([change frame])];
    v.y = top;
    [v addView:reset x:[v xOf:change] - METRICS_BUTTON_HORIZ_INTERSPACE - NSWidth([reset frame])];
    [v addSpace:METRICS_SPACE_20];

    _copyCheck = [self check:NSLocalizedString(@"Copy files to the music folder when adding to the library", nil)
                      action:@selector(copyToggled:)];
    [v addView:_copyCheck x:0];
    [v addSpace:METRICS_RADIO_BUTTON_LINE_SPACING - METRICS_RADIO_BUTTON_SIZE];
    _organizeCheck = [self check:NSLocalizedString(@"Keep the music folder organized", nil) action:@selector(organizeToggled:)];
    [v addView:_organizeCheck x:0];
    [v addNote:NSLocalizedString(@"Files in it are named after their songs and kept in artist and album folders.", nil)
             x:METRICS_CHECKBOX_TITLE_INDENT];
    [v addSpace:METRICS_SPACE_20];
    _writeTagsCheck = [self check:NSLocalizedString(@"Write changes to song information into the files", nil)
                           action:@selector(writeTagsToggled:)];
    [v addView:_writeTagsCheck x:0];
    [v addNote:NSLocalizedString(@"Other programs then see the same names. MP3, AAC, FLAC, Vorbis and Opus files.", nil)
             x:METRICS_CHECKBOX_TITLE_INDENT];
    [v addSpace:METRICS_SPACE_20];

    _convertPopUp = SLMakePopUp(@[], kConvertPopUpWidth, self, @selector(convertFormatChosen:));
    for (NSNumber *format in [SLConverter availableFormats]) {
        [_convertPopUp addItemWithTitle:[SLConverter nameOfFormat:(SLAudioFormat)[format integerValue]]];
        [[_convertPopUp lastItem] setTag:[format integerValue]];
    }
    _bitRatePopUp = SLMakePopUp(@[], kBitRatePopUpWidth, self, @selector(convertFormatChosen:));
    for (NSNumber *kbps in [SLConverter bitRates]) {
        [_bitRatePopUp addItemWithTitle:[NSString stringWithFormat:NSLocalizedString(@"%@ kbps", nil), kbps]];
        [[_bitRatePopUp lastItem] setTag:[kbps integerValue]];
    }
    [v addLabel:NSLocalizedString(@"Convert songs to:", nil) controls:@[_convertPopUp, _bitRatePopUp]];
    [v finish];
    return v;
}

- (void)build
{
    NSArray *panes = @[[self buildGeneral], [self buildPlayback], [self buildAdvanced]];
    // Every pane as tall as the tallest, so their rows start at the top
    CGFloat height = 0;
    for (NSView *pane in panes) {
        height = MAX(height, NSHeight([pane frame]));
    }
    for (NSView *pane in panes) {
        [pane setFrameSize:NSMakeSize(kPaneWidth, height)];
    }
    NSTabView *tabs = SLMakeTabView(@[NSLocalizedString(@"General", nil), NSLocalizedString(@"Playback", nil), NSLocalizedString(@"Advanced", nil)], panes);
    NSSize size = NSMakeSize(NSWidth([tabs frame]) + 2 * METRICS_CONTENT_SIDE_MARGIN,
                             METRICS_SPACE_12 + NSHeight([tabs frame]) + METRICS_CONTENT_BOTTOM_MARGIN);
    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, size.width, size.height)
                                        styleMask:NSTitledWindowMask | NSClosableWindowMask
                                          backing:NSBackingStoreBuffered defer:NO];
    [_panel setTitle:NSLocalizedString(@"Preferences", nil)];
    [_panel setReleasedWhenClosed:NO];
    // The tabs METRICS_SPACE_12 below the top edge, the pane inset by the margins
    [tabs setFrameOrigin:NSMakePoint(METRICS_CONTENT_SIDE_MARGIN, METRICS_CONTENT_BOTTOM_MARGIN)];
    [[_panel contentView] addSubview:tabs];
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
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [_shufflePopUp selectItemAtIndex:[_playback shuffleMode]];
    [_composerCheck setState:[defaults boolForKey:@"SoundLibraryBrowserShowsComposer"] ? NSOnState : NSOffState];
    [_fadeCheck setState:[_playback fadesEnabled] ? NSOnState : NSOffState];
    NSTimeInterval crossfade = [_playback crossfade];
    [_crossfadeCheck setState:crossfade > 0 ? NSOnState : NSOffState];
    [_crossfadeSlider setEnabled:crossfade > 0];
    if (crossfade > 0) {
        [_crossfadeSlider setDoubleValue:crossfade];
    }
    [self showCrossfade];
    [_levelingCheck setState:[_playback levelsLoudness] ? NSOnState : NSOffState];
    [_folderField setStringValue:[_store musicFolderPath]];
    [_copyCheck setState:[defaults boolForKey:@"SoundLibraryCopyFilesToFolder"] ? NSOnState : NSOffState];
    [_organizeCheck setState:[defaults boolForKey:@"SoundLibraryKeepOrganized"] ? NSOnState : NSOffState];
    [_writeTagsCheck setState:SLWritesTagsIntoFiles() ? NSOnState : NSOffState];
    [_podcastCheck setState:[SLPodcastCenter downloadsAutomatically] ? NSOnState : NSOffState];
    [_refreshPopUp selectItemAtIndex:[self refreshIndexOf:[SLPodcastCenter refreshInterval]]];
    SLAudioFormat format = [SLConverter preferredFormat];
    [_convertPopUp selectItemWithTag:format];
    [_bitRatePopUp selectItemWithTag:[SLConverter preferredBitRate]];
    // Lossless formats keep every bit, so they take no bit rate
    [_bitRatePopUp setEnabled:[SLConverter formatIsLossy:format]];
}

- (void)showCrossfade
{
    NSInteger seconds = lround([_crossfadeSlider doubleValue]);
    [_crossfadeLabel setStringValue:[NSString stringWithFormat:seconds == 1 ? NSLocalizedString(@"%ld second", nil) : NSLocalizedString(@"%ld seconds", nil),
                                                               (long)seconds]];
    [_crossfadeLabel setTextColor:[_crossfadeSlider isEnabled] ? [NSColor blackColor] : [NSColor grayColor]];
}

#pragma mark - Actions

- (void)shuffleModeChosen:(id)sender
{
    [_playback setShuffleMode:(SLShuffleMode)[_shufflePopUp indexOfSelectedItem]];
}

- (void)composerToggled:(id)sender
{
    // The window keeps the setting and lays out its browser
    [NSApp sendAction:@selector(toggleBrowserComposer:) to:nil from:self];
    [self refresh];
}

- (void)fadeToggled:(id)sender
{
    [_playback setFadesEnabled:[_fadeCheck state] == NSOnState];
}

- (void)crossfadeToggled:(id)sender
{
    BOOL on = [_crossfadeCheck state] == NSOnState;
    [_playback setCrossfade:on ? round([_crossfadeSlider doubleValue]) : 0];
    [self refresh];
}

- (void)crossfadeMoved:(id)sender
{
    [_crossfadeSlider setDoubleValue:round([_crossfadeSlider doubleValue])];
    [_playback setCrossfade:[_crossfadeSlider doubleValue]];
    [self showCrossfade];
}

- (void)levelingToggled:(id)sender
{
    // The application starts or stops measuring
    [NSApp sendAction:@selector(toggleLeveling:) to:nil from:self];
    [self refresh];
}

- (void)showEqualizer:(id)sender
{
    [NSApp sendAction:@selector(showEqualizer:) to:nil from:self];
}

- (void)changeFolder:(id)sender
{
    NSOpenPanel *open = [NSOpenPanel openPanel];
    [open setCanChooseDirectories:YES];
    [open setCanChooseFiles:NO];
    [open setCanCreateDirectories:YES];
    [open setTitle:NSLocalizedString(@"Music Folder Location", nil)];
    [open setPrompt:NSLocalizedString(@"Choose", nil)];
    if ([open runModalForDirectory:[_store musicFolderPath] file:nil types:nil] != NSOKButton) {
        return;
    }
    [_store setMusicFolderPath:[[open filenames] firstObject]];
    [self folderSettingsChanged];
}

- (void)resetFolder:(id)sender
{
    [_store setMusicFolderPath:nil];
    [self folderSettingsChanged];
}

- (void)copyToggled:(id)sender
{
    [[NSUserDefaults standardUserDefaults] setBool:[_copyCheck state] == NSOnState
                                            forKey:@"SoundLibraryCopyFilesToFolder"];
    [self folderSettingsChanged];
}

- (void)organizeToggled:(id)sender
{
    [[NSUserDefaults standardUserDefaults] setBool:[_organizeCheck state] == NSOnState
                                            forKey:@"SoundLibraryKeepOrganized"];
    [self folderSettingsChanged];
}

- (void)convertFormatChosen:(id)sender
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setInteger:[[_convertPopUp selectedItem] tag] forKey:@"SoundLibraryConvertFormat"];
    [defaults setInteger:[[_bitRatePopUp selectedItem] tag] forKey:@"SoundLibraryConvertBitRate"];
    [_bitRatePopUp setEnabled:[SLConverter formatIsLossy:[SLConverter preferredFormat]]];
}

// The menu lists the intervals from the shortest, Manually last
- (NSInteger)refreshIndexOf:(PodcastRefreshInterval)interval
{
    return interval == PodcastRefreshManually ? 3 : (NSInteger)interval - 1;
}

- (void)refreshIntervalChosen:(id)sender
{
    NSInteger i = [_refreshPopUp indexOfSelectedItem];
    [SLPodcastCenter setRefreshInterval:i == 3 ? PodcastRefreshManually : (PodcastRefreshInterval)(i + 1)];
}

- (void)podcastDownloadToggled:(id)sender
{
    [[NSUserDefaults standardUserDefaults] setBool:[_podcastCheck state] == NSOnState
                                            forKey:@"SoundLibraryPodcastAutoDownload"];
}

- (void)writeTagsToggled:(id)sender
{
    [[NSUserDefaults standardUserDefaults] setBool:[_writeTagsCheck state] == NSOnState
                                            forKey:@"SoundLibraryWriteTags"];
}

- (void)folderSettingsChanged
{
    if (_folderChanged) {
        _folderChanged();
    }
    [self refresh];
}

@end
