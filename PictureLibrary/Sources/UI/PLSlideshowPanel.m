/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLSlideshowPanel.h"
#import "PLSlideshowSettings.h"
#import "PLSoundtrackLibrary.h"
#import "PLFormat.h"
#import "PLSlideshowTiming.h"
#import "PLLayout.h"
#import "AppearanceMetrics.h"

static const CGFloat kWidth = 500;
static const CGFloat kLabelWidth = 100;
static const CGFloat kPopUpWidth = 180;
static const CGFloat kSmallPopUpWidth = 120;

/// The choices offered, in seconds; the Preferences offer the same.
static const double kSeconds[] = {2, 3, 5, 8, 10};
static const double kTransitionSeconds[] = {0.5, 1, 1.5, 2, 3};

/// The song list's size and its columns' widths.
static const CGFloat kPickerWidth = 600;
static const CGFloat kPickerTableHeight = 320;
static const CGFloat kCheckColumnWidth = 24;
static const CGFloat kNameColumnWidth = 190;
static const CGFloat kArtistColumnWidth = 155;

static NSString *const kChosenSongsItem = @"songs";

static NSString *lengthText(double seconds)
{
    NSInteger minutes = (NSInteger)llround(seconds / 60);
    if (minutes < 1) {
        return NSLocalizedString(@"less than a minute", nil);
    }
    if (minutes < 60) {
        return minutes == 1 ? NSLocalizedString(@"1 minute", nil) : [NSString stringWithFormat:NSLocalizedString(@"%ld minutes", nil), (long)minutes];
    }
    return [NSString stringWithFormat:NSLocalizedString(@"%ld h %02ld min", nil), (long)(minutes / 60), (long)(minutes % 60)];
}

static NSString *songsText(NSArray *songs)
{
    NSUInteger count = [songs count];
    NSString *n = count == 1 ? NSLocalizedString(@"1 song", nil) : [NSString stringWithFormat:NSLocalizedString(@"%lu songs", nil), (unsigned long)count];
    double length = PLSoundtrackLength(songs);
    return length > 0 ? [NSString stringWithFormat:@"%@, %@", n, lengthText(length)] : n;
}

#pragma mark - Choosing songs

/**
 * The library's songs by artist and album, each with a box to tick: the
 * songs ticked are the music, in that order.
 */
@interface PLSongPicker : NSObject <NSTableViewDataSource>
@end

@implementation PLSongPicker {
    NSArray *_songs;
    NSMutableSet *_chosen;
}

- (NSArray *)chooseFrom:(NSArray *)songs chosen:(NSArray *)chosenIDs over:(NSWindow *)window
{
    _songs = songs;
    _chosen = [NSMutableSet setWithArray:chosenIDs ?: @[]];
    CGFloat side = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat strip = METRICS_BUTTON_HEIGHT + METRICS_CONTENT_BOTTOM_MARGIN + METRICS_SPACE_12;
    CGFloat height = METRICS_CONTENT_TOP_MARGIN + kPickerTableHeight + strip;
    NSView *content = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kPickerWidth, height)];

    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(side, strip, kPickerWidth - 2 * side,
                                                                          kPickerTableHeight)];
    [scroll setHasVerticalScroller:YES];
    [scroll setBorderType:NSBezelBorder];
    NSTableView *table = [[NSTableView alloc] initWithFrame:[[scroll contentView] bounds]];
    NSTableColumn *check = [[NSTableColumn alloc] initWithIdentifier:@"play"];
    NSButtonCell *box = [[NSButtonCell alloc] init];
    [box setButtonType:NSSwitchButton];
    [box setTitle:@""];
    [check setDataCell:box];
    [check setWidth:kCheckColumnWidth];
    [[check headerCell] setStringValue:@""];
    [table addTableColumn:check];
    NSArray *columns = @[@[@"name", NSLocalizedString(@"Name", nil), @(kNameColumnWidth)], @[@"artist", NSLocalizedString(@"Artist", nil), @(kArtistColumnWidth)],
                         @[@"album", NSLocalizedString(@"Album", nil), @(kArtistColumnWidth)]];
    for (NSArray *c in columns) {
        NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:c[0]];
        [[column headerCell] setStringValue:c[1]];
        [column setWidth:[c[2] doubleValue]];
        [column setEditable:NO];
        [table addTableColumn:column];
    }
    [table setDataSource:self];
    [table setUsesAlternatingRowBackgroundColors:YES];
    [scroll setDocumentView:table];
    [content addSubview:scroll];

    NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, kPickerWidth, height)
                                                styleMask:NSTitledWindowMask backing:NSBackingStoreBuffered
                                                    defer:NO];
    [panel setTitle:NSLocalizedString(@"Choose Songs", nil)];
    [panel setContentView:content];
    NSButton *cancel = PLMakePushButton(NSLocalizedString(@"Cancel", nil), self, @selector(end:));
    [cancel setTag:NSModalResponseCancel];
    [cancel setKeyEquivalent:@"\e"];
    NSButton *ok = PLMakePushButton(NSLocalizedString(@"Choose", nil), self, @selector(end:));
    [ok setTag:NSModalResponseOK];
    [ok setKeyEquivalent:@"\r"];
    [content addSubview:cancel];
    [content addSubview:ok];
    PLPlaceButtonsAtLowerRight(@[cancel, ok], kPickerWidth);
    NSRect parent = [window frame];
    [panel setFrameOrigin:NSMakePoint(NSMidX(parent) - kPickerWidth / 2, NSMaxY(parent) - NSHeight([panel frame]))];
    NSInteger answer = [NSApp runModalForWindow:panel];
    [panel orderOut:nil];
    if (answer != NSModalResponseOK) {
        return nil;
    }
    NSMutableArray *ids = [NSMutableArray array];
    for (PLSoundtrackSong *song in _songs) {
        if ([_chosen containsObject:@(song.trackID)]) {
            [ids addObject:@(song.trackID)];
        }
    }
    return ids;
}

- (void)end:(id)sender
{
    [NSApp stopModalWithCode:[sender tag]];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
    return (NSInteger)[_songs count];
}

- (id)tableView:(NSTableView *)table objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    PLSoundtrackSong *song = _songs[(NSUInteger)row];
    NSString *identifier = [column identifier];
    if ([identifier isEqual:@"play"]) {
        return @([_chosen containsObject:@(song.trackID)]);
    }
    return [song valueForKey:identifier];
}

- (void)tableView:(NSTableView *)table setObjectValue:(id)value forTableColumn:(NSTableColumn *)column
              row:(NSInteger)row
{
    if (![[column identifier] isEqual:@"play"]) {
        return;
    }
    NSNumber *trackID = @(((PLSoundtrackSong *)_songs[(NSUInteger)row]).trackID);
    if ([value boolValue]) {
        [_chosen addObject:trackID];
    } else {
        [_chosen removeObject:trackID];
    }
}

@end

#pragma mark - The panel

static NSInteger indexOfClosest(const double *values, NSUInteger count, double value)
{
    NSInteger best = 0;
    for (NSUInteger i = 1; i < count; i++) {
        if (fabs(values[i] - value) < fabs(values[best] - value)) {
            best = (NSInteger)i;
        }
    }
    return best;
}

static NSString *secondsTitle(double seconds)
{
    if (seconds == 1) {
        return NSLocalizedString(@"1 second", nil);
    }
    return [NSString stringWithFormat:NSLocalizedString(@"%g seconds", nil), seconds];
}

@implementation PLSlideshowPanel {
    PLSlideshowSettings *_settings;
    NSPanel *_panel;
    NSPopUpButton *_secondsPopUp;
    NSPopUpButton *_transitionPopUp;
    NSPopUpButton *_transitionSecondsPopUp;
    NSButton *_panZoomCheck;
    NSPopUpButton *_amountPopUp;
    NSButton *_shuffleCheck;
    NSButton *_repeatCheck;
    PLSoundtrackLibrary *_library;
    NSPopUpButton *_musicPopUp;
    NSButton *_chooseButton;
    NSTextField *_musicNote;
    NSButton *_fitCheck;
}

+ (PLSlideshowSettings *)runForCount:(NSUInteger)count over:(NSWindow *)window songs:(NSArray **)songs
{
    PLSlideshowPanel *panel = [[PLSlideshowPanel alloc] init];
    PLSlideshowSettings *settings = [panel runForCount:count over:window];
    if (songs) {
        *songs = settings ? [panel songs] : @[];
    }
    return settings;
}

- (PLSlideshowSettings *)runForCount:(NSUInteger)count over:(NSWindow *)window
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    _settings = [PLSlideshowSettings settingsFromDefaults:d];
    NSError *error = nil;
    _library = [PLSoundtrackLibrary libraryAtPath:[PLSoundtrackLibrary defaultPath] error:&error];
    if (_library == nil) {
        NSDebugLLog(@"PictureLibrary", @"No soundtrack: %@", [error localizedDescription]);
    }
    [self buildForCount:count];
    [self refresh];
    NSRect parent = window ? [window frame] : [[NSScreen mainScreen] visibleFrame];
    [_panel setFrameOrigin:NSMakePoint(NSMidX(parent) - kWidth / 2,
                                       NSMaxY(parent) - METRICS_ICON_SIDE - NSHeight([_panel frame]))];
    NSInteger answer = [NSApp runModalForWindow:_panel];
    [_panel orderOut:nil];
    if (answer != NSModalResponseOK) {
        return nil;
    }
    [self take];
    [_settings saveToDefaults:d];
    return _settings;
}

- (void)buildForCount:(NSUInteger)count
{
    PLFormView *v = [[PLFormView alloc] initWithWidth:kWidth margin:METRICS_CONTENT_SIDE_MARGIN];
    v.y = METRICS_CONTENT_TOP_MARGIN;
    v.labelWidth = kLabelWidth;
    CGFloat controlX = kLabelWidth + METRICS_SPACE_8;
    NSTextField *heading = PLMakeLabel([NSString stringWithFormat:NSLocalizedString(@"Play a slideshow of %@", nil), PLPhotoCount(count)],
                                       METRICS_FONT_SYSTEM_BOLD_13);
    [v addView:heading x:0];
    [v addSpace:METRICS_SPACE_16];

    NSMutableArray *titles = [NSMutableArray array];
    for (NSUInteger i = 0; i < sizeof(kSeconds) / sizeof(kSeconds[0]); i++) {
        [titles addObject:[NSString stringWithFormat:NSLocalizedString(@"%@ per photo", nil), secondsTitle(kSeconds[i])]];
    }
    _secondsPopUp = PLMakePopUp(titles, kPopUpWidth, self, @selector(changed:));
    [v addLabel:NSLocalizedString(@"Show each:", nil) controls:@[_secondsPopUp]];
    [v addSpace:METRICS_SPACE_8];

    _transitionPopUp = PLMakePopUp(@[NSLocalizedString(@"Dissolve", nil), NSLocalizedString(@"Fade through black", nil)], kPopUpWidth, self, @selector(changed:));
    titles = [NSMutableArray array];
    for (NSUInteger i = 0; i < sizeof(kTransitionSeconds) / sizeof(kTransitionSeconds[0]); i++) {
        [titles addObject:secondsTitle(kTransitionSeconds[i])];
    }
    _transitionSecondsPopUp = PLMakePopUp(titles, kSmallPopUpWidth, self, @selector(changed:));
    [v addLabel:NSLocalizedString(@"Transition:", nil) controls:@[_transitionPopUp, _transitionSecondsPopUp]];
    [v addSpace:METRICS_SPACE_16];

    _panZoomCheck = PLMakeCheckbox(NSLocalizedString(@"Pan and zoom", nil), self, @selector(changed:));
    _amountPopUp = PLMakePopUp(@[NSLocalizedString(@"Subtle", nil), NSLocalizedString(@"Medium", nil), NSLocalizedString(@"Strong", nil)], kSmallPopUpWidth, self, @selector(changed:));
    [v addLabel:NSLocalizedString(@"Motion:", nil) controls:@[_panZoomCheck, _amountPopUp]];
    [v addNote:NSLocalizedString(@"Each photo slowly pans and zooms (the Ken Burns effect).", nil) x:controlX];
    [v addSpace:METRICS_SPACE_16];

    _shuffleCheck = PLMakeCheckbox(NSLocalizedString(@"Shuffle photos", nil), self, @selector(changed:));
    [v addLabel:NSLocalizedString(@"Order:", nil) controls:@[_shuffleCheck]];
    [v addSpace:METRICS_RADIO_BUTTON_LINE_SPACING - METRICS_RADIO_BUTTON_SIZE];
    _repeatCheck = PLMakeCheckbox(NSLocalizedString(@"Repeat", nil), self, @selector(changed:));
    [v addView:_repeatCheck x:controlX];
    [v addSpace:METRICS_SPACE_16];

    _musicPopUp = PLMakePopUp(@[NSLocalizedString(@"None", nil)], kPopUpWidth, self, @selector(changed:));
    [[_musicPopUp itemAtIndex:0] setRepresentedObject:[NSNull null]];
    for (PLSoundtrackPlaylist *p in [_library playlists]) {
        [_musicPopUp addItemWithTitle:@""];
        [[_musicPopUp lastItem] setTitle:p.name];
        [[_musicPopUp lastItem] setRepresentedObject:p];
    }
    if ([[_library songs] count] > 0) {
        [[_musicPopUp menu] addItem:[NSMenuItem separatorItem]];
        [_musicPopUp addItemWithTitle:NSLocalizedString(@"Chosen songs", nil)];
        [[_musicPopUp lastItem] setRepresentedObject:kChosenSongsItem];
    }
    _chooseButton = PLMakePushButton(NSLocalizedString(@"Choose Songs...", nil), self, @selector(chooseSongs:));
    [v addLabel:NSLocalizedString(@"Music:", nil) controls:@[_musicPopUp, _chooseButton]];
    // One line high; -refresh says what the music is
    _musicNote = [v addNote:NSLocalizedString(@"No music", nil) x:controlX];
    [v addSpace:METRICS_SPACE_8];
    _fitCheck = PLMakeCheckbox(NSLocalizedString(@"Fit slideshow to music", nil), self, @selector(changed:));
    [v addView:_fitCheck x:controlX];
    [v addNote:[NSString stringWithFormat:NSLocalizedString(@"The photos are spread over the songs, %g to %g seconds each.", nil),
                                          PLSlideFitMinimumSeconds, PLSlideFitMaximumSeconds]
             x:controlX + METRICS_CHECKBOX_TITLE_INDENT];
    [v addSpace:METRICS_SPACE_20 + METRICS_BUTTON_HEIGHT + METRICS_CONTENT_BOTTOM_MARGIN
               - METRICS_CONTENT_SIDE_MARGIN];
    CGFloat height = [v finish];

    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, kWidth, height) styleMask:NSTitledWindowMask
                                          backing:NSBackingStoreBuffered defer:NO];
    [_panel setTitle:NSLocalizedString(@"Slideshow", nil)];
    [_panel setContentView:v];
    NSButton *cancel = PLMakePushButton(NSLocalizedString(@"Cancel", nil), self, @selector(end:));
    [cancel setTag:NSModalResponseCancel];
    [cancel setKeyEquivalent:@"\e"];
    NSButton *play = PLMakePushButton(NSLocalizedString(@"Play", nil), self, @selector(end:));
    [play setTag:NSModalResponseOK];
    [play setKeyEquivalent:@"\r"];
    // The form is flipped; the buttons go in a plain view along its bottom
    CGFloat strip = METRICS_BUTTON_HEIGHT + METRICS_CONTENT_BOTTOM_MARGIN + METRICS_SPACE_8;
    NSView *buttons = [[NSView alloc] initWithFrame:NSMakeRect(0, height - strip, kWidth, strip)];
    [buttons addSubview:cancel];
    [buttons addSubview:play];
    PLPlaceButtonsAtLowerRight(@[cancel, play], kWidth);
    [v addSubview:buttons];
}

- (void)refresh
{
    [_secondsPopUp selectItemAtIndex:indexOfClosest(kSeconds, sizeof(kSeconds) / sizeof(kSeconds[0]),
                                                    _settings.secondsPerPhoto)];
    [_transitionPopUp selectItemAtIndex:_settings.transition == PLSlideTransitionFadeThroughBlack ? 1 : 0];
    [_transitionSecondsPopUp selectItemAtIndex:indexOfClosest(kTransitionSeconds,
                                                              sizeof(kTransitionSeconds) / sizeof(kTransitionSeconds[0]),
                                                              _settings.transitionSeconds)];
    [_panZoomCheck setState:_settings.panAndZoom ? NSOnState : NSOffState];
    [_amountPopUp selectItemAtIndex:_settings.panZoomAmount];
    [_amountPopUp setEnabled:_settings.panAndZoom];
    [_shuffleCheck setState:_settings.shuffle ? NSOnState : NSOffState];
    [_repeatCheck setState:_settings.repeat ? NSOnState : NSOffState];

    NSInteger music = 0;
    for (NSInteger i = 0; i < [_musicPopUp numberOfItems]; i++) {
        id item = [[_musicPopUp itemAtIndex:i] representedObject];
        BOOL playlist = _settings.soundtrack == PLSoundtrackKindPlaylist && [item isKindOfClass:[PLSoundtrackPlaylist class]]
                        && [((PLSoundtrackPlaylist *)item).persistentID isEqual:_settings.playlistID];
        BOOL songs = _settings.soundtrack == PLSoundtrackKindSongs && [item isEqual:kChosenSongsItem];
        if (playlist || songs) {
            music = i;
        }
    }
    [_musicPopUp selectItemAtIndex:music];
    [_musicPopUp setEnabled:_library != nil];
    [_chooseButton setEnabled:[[_library songs] count] > 0];
    NSArray *songs = [self songs];
    NSString *note = nil;
    if (_library == nil) {
        note = NSLocalizedString(@"No SoundLibrary library was found to choose music from.", nil);
    } else if (music == 0) {
        note = NSLocalizedString(@"Choose a playlist, or songs, from SoundLibrary.", nil);
    } else if ([songs count] == 0) {
        note = NSLocalizedString(@"None of these songs can be found.", nil);
    } else {
        note = songsText(songs);
    }
    [_musicNote setStringValue:note];
    [_fitCheck setState:_settings.fitToMusic ? NSOnState : NSOffState];
    [_fitCheck setEnabled:[songs count] > 0 && PLSoundtrackLength(songs) > 0];
}

/// The songs the music would play, those whose files are there.
- (NSArray *)songs
{
    NSArray *songs = @[];
    if (_settings.soundtrack == PLSoundtrackKindPlaylist) {
        songs = [_library playlistWithPersistentID:_settings.playlistID].songs ?: @[];
    } else if (_settings.soundtrack == PLSoundtrackKindSongs) {
        songs = [_library songsWithIDs:_settings.songIDs];
    }
    return PLSoundtrackPlayableSongs(songs);
}

- (void)chooseSongs:(id)sender
{
    PLSongPicker *picker = [[PLSongPicker alloc] init];
    NSArray *ids = [picker chooseFrom:[_library songs] chosen:_settings.songIDs over:_panel];
    [self take];
    if (ids) {
        _settings.songIDs = ids;
        _settings.soundtrack = [ids count] > 0 ? PLSoundtrackKindSongs : PLSoundtrackKindNone;
    }
    [self refresh];
}

/// The settings as the controls show them.
- (void)take
{
    NSInteger seconds = MAX(0, [_secondsPopUp indexOfSelectedItem]);
    _settings.secondsPerPhoto = kSeconds[seconds];
    _settings.transition = [_transitionPopUp indexOfSelectedItem] == 1 ? PLSlideTransitionFadeThroughBlack
                                                                        : PLSlideTransitionDissolve;
    _settings.transitionSeconds = kTransitionSeconds[MAX(0, [_transitionSecondsPopUp indexOfSelectedItem])];
    _settings.panAndZoom = [_panZoomCheck state] == NSOnState;
    _settings.panZoomAmount = (PLPanZoomAmount)MAX(0, [_amountPopUp indexOfSelectedItem]);
    _settings.shuffle = [_shuffleCheck state] == NSOnState;
    _settings.repeat = [_repeatCheck state] == NSOnState;
    id music = [[_musicPopUp selectedItem] representedObject];
    if ([music isKindOfClass:[PLSoundtrackPlaylist class]]) {
        _settings.soundtrack = PLSoundtrackKindPlaylist;
        _settings.playlistID = ((PLSoundtrackPlaylist *)music).persistentID;
    } else if ([music isEqual:kChosenSongsItem]) {
        _settings.soundtrack = PLSoundtrackKindSongs;
    } else if (_library != nil) {
        // Without a library the choice is kept for when there is one
        _settings.soundtrack = PLSoundtrackKindNone;
    }
    if ([_fitCheck isEnabled]) {
        _settings.fitToMusic = [_fitCheck state] == NSOnState;
    }
}

- (void)changed:(id)sender
{
    [self take];
    // Chosen songs, and none chosen yet: the list to choose them from
    if (sender == _musicPopUp && _settings.soundtrack == PLSoundtrackKindSongs
        && [[_library songsWithIDs:_settings.songIDs] count] == 0) {
        [self chooseSongs:sender];
        return;
    }
    [self refresh];
}

- (void)end:(id)sender
{
    [NSApp stopModalWithCode:[sender tag]];
}

@end
