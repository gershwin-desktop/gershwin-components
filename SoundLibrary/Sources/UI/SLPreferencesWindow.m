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

static const CGFloat kWidth = 480;
static const CGFloat kTabHeight = 340;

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

- (NSTextField *)label:(NSString *)text frame:(NSRect)frame
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:frame];
    [label setStringValue:text];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setBordered:NO];
    [label setDrawsBackground:NO];
    return label;
}

- (NSTextField *)note:(NSString *)text frame:(NSRect)frame
{
    NSTextField *note = [self label:text frame:frame];
    [note setFont:[NSFont systemFontOfSize:10]];
    [note setTextColor:[NSColor darkGrayColor]];
    return note;
}

- (NSButton *)check:(NSString *)title frame:(NSRect)frame action:(SEL)action
{
    NSButton *check = [[NSButton alloc] initWithFrame:frame];
    [check setButtonType:NSSwitchButton];
    [check setTitle:title];
    [check setTarget:self];
    [check setAction:action];
    return check;
}

- (NSButton *)button:(NSString *)title frame:(NSRect)frame action:(SEL)action
{
    NSButton *button = [[NSButton alloc] initWithFrame:frame];
    [button setTitle:title];
    [button setBezelStyle:NSRoundedBezelStyle];
    [button setTarget:self];
    [button setAction:action];
    return button;
}

- (NSView *)buildGeneral
{
    NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kWidth - 20, kTabHeight)];
    CGFloat y = kTabHeight - 50;
    [v addSubview:[self label:@"Shuffle by:" frame:NSMakeRect(16, y + 3, 120, 18)]];
    _shufflePopUp = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(140, y, 160, 24) pullsDown:NO];
    [_shufflePopUp addItemsWithTitles:@[@"Songs", @"Albums", @"Groupings"]];
    [_shufflePopUp setTarget:self];
    [_shufflePopUp setAction:@selector(shuffleModeChosen:)];
    [v addSubview:_shufflePopUp];
    y -= 24;
    [v addSubview:[self note:@"Albums and groupings keep their songs together, in order."
                       frame:NSMakeRect(140, y, 320, 16)]];
    y -= 40;
    _composerCheck = [self check:@"Show Composer in the column browser"
                           frame:NSMakeRect(16, y, 400, 22) action:@selector(composerToggled:)];
    [v addSubview:_composerCheck];
    y -= 40;
    _podcastCheck = [self check:@"Download new podcast episodes automatically"
                          frame:NSMakeRect(16, y, 400, 22) action:@selector(podcastDownloadToggled:)];
    [v addSubview:_podcastCheck];
    y -= 20;
    [v addSubview:[self note:@"Podcasts are checked for new episodes every hour."
                       frame:NSMakeRect(36, y, 420, 16)]];
    return v;
}

- (NSView *)buildPlayback
{
    NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kWidth - 20, kTabHeight)];
    CGFloat y = kTabHeight - 50;
    _fadeCheck = [self check:@"Fade in and out when pausing, stopping and switching"
                       frame:NSMakeRect(16, y, 440, 22) action:@selector(fadeToggled:)];
    [v addSubview:_fadeCheck];
    y -= 20;
    [v addSubview:[self note:@"Also when quitting while something plays, and for radio and podcasts."
                       frame:NSMakeRect(36, y, 420, 16)]];
    y -= 44;
    _crossfadeCheck = [self check:@"Crossfade songs:" frame:NSMakeRect(16, y, 140, 22)
                           action:@selector(crossfadeToggled:)];
    [v addSubview:_crossfadeCheck];
    _crossfadeSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(160, y, 200, 22)];
    [_crossfadeSlider setMinValue:1];
    [_crossfadeSlider setMaxValue:12];
    // What crossfading starts with when switched on
    [_crossfadeSlider setDoubleValue:6];
    [_crossfadeSlider setContinuous:YES];
    [_crossfadeSlider setTarget:self];
    [_crossfadeSlider setAction:@selector(crossfadeMoved:)];
    [v addSubview:_crossfadeSlider];
    _crossfadeLabel = [self label:@"" frame:NSMakeRect(368, y + 2, 90, 18)];
    [v addSubview:_crossfadeLabel];
    y -= 22;
    [v addSubview:[self note:@"1 second                                       12 seconds"
                       frame:NSMakeRect(160, y, 220, 16)]];
    y -= 44;
    _levelingCheck = [self check:@"Level loudness" frame:NSMakeRect(16, y, 300, 22)
                          action:@selector(levelingToggled:)];
    [v addSubview:_levelingCheck];
    y -= 20;
    [v addSubview:[self note:@"Plays every song at the same loudness. Songs are measured once, in the background."
                       frame:NSMakeRect(36, y, 420, 16)]];
    y -= 44;
    [v addSubview:[self button:@"Equalizer..." frame:NSMakeRect(16, y, 120, 28)
                        action:@selector(showEqualizer:)]];
    return v;
}

- (NSView *)buildAdvanced
{
    NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kWidth - 20, kTabHeight)];
    CGFloat y = kTabHeight - 40;
    [v addSubview:[self label:@"Music folder location:" frame:NSMakeRect(16, y, 300, 18)]];
    y -= 28;
    _folderField = [self label:@"" frame:NSMakeRect(16, y, kWidth - 60, 20)];
    [_folderField setBordered:YES];
    [_folderField setDrawsBackground:YES];
    [_folderField setBackgroundColor:[NSColor whiteColor]];
    [[_folderField cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
    [v addSubview:_folderField];
    y -= 36;
    [v addSubview:[self button:@"Change..." frame:NSMakeRect(kWidth - 244, y, 96, 28)
                        action:@selector(changeFolder:)]];
    [v addSubview:[self button:@"Reset" frame:NSMakeRect(kWidth - 144, y, 96, 28)
                        action:@selector(resetFolder:)]];
    y -= 44;
    _copyCheck = [self check:@"Copy files to the music folder when adding to the library"
                       frame:NSMakeRect(16, y, 440, 22) action:@selector(copyToggled:)];
    [v addSubview:_copyCheck];
    y -= 30;
    _organizeCheck = [self check:@"Keep the music folder organized"
                           frame:NSMakeRect(16, y, 440, 22) action:@selector(organizeToggled:)];
    [v addSubview:_organizeCheck];
    y -= 20;
    [v addSubview:[self note:@"Files in it are named after their songs and kept in artist and album folders."
                       frame:NSMakeRect(36, y, 420, 16)]];
    y -= 34;
    _writeTagsCheck = [self check:@"Write changes to song information into the files"
                            frame:NSMakeRect(16, y, 440, 22) action:@selector(writeTagsToggled:)];
    [v addSubview:_writeTagsCheck];
    y -= 20;
    [v addSubview:[self note:@"Other programs then see the same names. MP3, AAC, FLAC, Vorbis and Opus files."
                       frame:NSMakeRect(36, y, 420, 16)]];
    y -= 40;
    [v addSubview:[self label:@"Convert songs to:" frame:NSMakeRect(16, y + 3, 120, 18)]];
    _convertPopUp = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(140, y, 140, 24) pullsDown:NO];
    for (NSNumber *format in [SLConverter availableFormats]) {
        [_convertPopUp addItemWithTitle:[SLConverter nameOfFormat:(SLAudioFormat)[format integerValue]]];
        [[_convertPopUp lastItem] setTag:[format integerValue]];
    }
    [_convertPopUp setTarget:self];
    [_convertPopUp setAction:@selector(convertFormatChosen:)];
    [v addSubview:_convertPopUp];
    _bitRatePopUp = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(290, y, 110, 24) pullsDown:NO];
    for (NSNumber *kbps in [SLConverter bitRates]) {
        [_bitRatePopUp addItemWithTitle:[NSString stringWithFormat:@"%@ kbps", kbps]];
        [[_bitRatePopUp lastItem] setTag:[kbps integerValue]];
    }
    [_bitRatePopUp setTarget:self];
    [_bitRatePopUp setAction:@selector(convertFormatChosen:)];
    [v addSubview:_bitRatePopUp];
    return v;
}

- (void)build
{
    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, kWidth, kTabHeight + 50)
                                        styleMask:NSTitledWindowMask | NSClosableWindowMask
                                          backing:NSBackingStoreBuffered defer:NO];
    [_panel setTitle:@"Preferences"];
    [_panel setReleasedWhenClosed:NO];
    NSTabView *tabs = [[NSTabView alloc] initWithFrame:NSMakeRect(4, 8, kWidth - 8, kTabHeight + 34)];
    NSArray *pages = @[@[@"General", [self buildGeneral]], @[@"Playback", [self buildPlayback]],
                       @[@"Advanced", [self buildAdvanced]]];
    for (NSArray *page in pages) {
        NSTabViewItem *item = [[NSTabViewItem alloc] initWithIdentifier:page[0]];
        [item setLabel:page[0]];
        [item setView:page[1]];
        [tabs addTabViewItem:item];
    }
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
    SLAudioFormat format = [SLConverter preferredFormat];
    [_convertPopUp selectItemWithTag:format];
    [_bitRatePopUp selectItemWithTag:[SLConverter preferredBitRate]];
    // Lossless formats keep every bit, so they take no bit rate
    [_bitRatePopUp setEnabled:[SLConverter formatIsLossy:format]];
}

- (void)showCrossfade
{
    NSInteger seconds = lround([_crossfadeSlider doubleValue]);
    [_crossfadeLabel setStringValue:[NSString stringWithFormat:seconds == 1 ? @"%ld second" : @"%ld seconds",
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
    [open setTitle:@"Music Folder Location"];
    [open setPrompt:@"Choose"];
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
