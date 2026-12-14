/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLInfoPanel.h"
#import "SLUndo.h"
#import "SLLibraryStore.h"
#import "SLLibrary.h"
#import "SLTrack.h"
#import "SLFormat.h"
#import "SLLayout.h"

// The width of each tab's pane; the panel is as tall as the tallest
static const CGFloat kPaneWidth = 480;
static const CGFloat kSummaryArtworkSide = 120;
static const CGFloat kArtworkSide = 300;
// Room for three lines of comments
static const CGFloat kCommentsHeight = 64;
// Fields for numbers: a year, and the two or three digits of the others
static const CGFloat kYearWidth = 60;
static const CGFloat kNumberWidth = 50;
static const CGFloat kRatingPopUpWidth = 140;
static const CGFloat kOptionsLabelWidth = 140;
static const CGFloat kVolumeSliderWidth = 220;
// Room for the longest value the volume label shows, "+100%"
static const CGFloat kVolumeLabelWidth = 60;
static const CGFloat kPresetPopUpWidth = 220;
static const CGFloat kTimeFieldWidth = 80;

/// The number properties, edited as text: empty means none (0).
static NSArray *numberFields(void)
{
    return @[@"year", @"trackNumber", @"trackCount", @"discNumber", @"discCount", @"bpm"];
}

@implementation SLInfoPanel {
    SLLibraryStore *_store;
    NSArray *_tracks;
    NSTabView *_tabs;
    // Summary
    NSImageView *_summaryArtwork;
    NSTextField *_summaryTitle;
    NSTextField *_summaryText;
    // Info
    NSMutableDictionary *_fields;     // property -> field
    NSMutableDictionary *_original;   // property -> shared value, missing when mixed
    NSPopUpButton *_ratingPopUp;
    NSInteger _originalRating;        // -1 when mixed
    // Artwork
    NSImageView *_artworkView;
    NSData *_newArtwork;
    BOOL _removeArtwork;
    // Options, sorting, lyrics
    NSMutableDictionary *_checks;      // property -> switch
    NSMutableDictionary *_originalChecks;
    NSMutableDictionary *_timeFields;  // startTime/stopTime -> field
    NSSlider *_volumeSlider;
    NSTextField *_volumeLabel;
    BOOL _volumeTouched;
    NSPopUpButton *_presetPopUp;
    NSString *_originalPreset;         // "" for none, nil when mixed
    NSTextView *_lyricsView;
    NSString *_originalLyrics;
    NSMutableDictionary *_sortHints;   // sort property -> label showing the shown value
}

- (instancetype)initWithStore:(SLLibraryStore *)store
{
    if ((self = [super init])) {
        _store = store;
        _fields = [NSMutableDictionary dictionary];
        _original = [NSMutableDictionary dictionary];
        _checks = [NSMutableDictionary dictionary];
        _originalChecks = [NSMutableDictionary dictionary];
        _timeFields = [NSMutableDictionary dictionary];
        _sortHints = [NSMutableDictionary dictionary];
        [self buildPanel];
    }
    return self;
}

- (SLFormView *)pane
{
    return [[SLFormView alloc] initWithWidth:kPaneWidth margin:METRICS_SPACE_16];
}

- (NSView *)buildSummary
{
    SLFormView *v = [self pane];
    _summaryArtwork = [[NSImageView alloc] initWithFrame:NSMakeRect(0, 0, kSummaryArtworkSide,
                                                                    kSummaryArtworkSide)];
    [_summaryArtwork setImageScaling:NSImageScaleProportionallyUpOrDown];
    [_summaryArtwork setImageFrameStyle:NSImageFrameGrayBezel];
    CGFloat top = v.y;
    [v addView:_summaryArtwork x:0];
    CGFloat below = v.y;
    CGFloat titleX = kSummaryArtworkSide + METRICS_SPACE_16;
    _summaryTitle = SLMakeLabel(@"", METRICS_FONT_SYSTEM_BOLD_13);
    [_summaryTitle setFrameSize:NSMakeSize([v rowWidth] - titleX, kSummaryArtworkSide)];
    v.y = top;
    [v addView:_summaryTitle x:titleX];
    v.y = below + METRICS_SPACE_16;
    _summaryText = SLMakeLabel(@"", METRICS_FONT_SYSTEM_REGULAR_11);
    [_summaryText setFrameSize:NSMakeSize([v rowWidth], kSummaryArtworkSide)];
    // The facts take whatever the tallest pane leaves below the artwork
    [_summaryText setAutoresizingMask:NSViewHeightSizable];
    [v addView:_summaryText x:0];
    [v finish];
    return v;
}

// A field WIDTH wide at X with its caption above it, the row starting at
// TOP; returns the field.  The caller moves on to the next row.
- (NSTextField *)addField:(NSString *)key caption:(NSString *)caption x:(CGFloat)x width:(CGFloat)width
                      top:(CGFloat)top to:(SLFormView *)v
{
    NSTextField *label = SLMakeLabel(caption, METRICS_FONT_SYSTEM_REGULAR_11);
    v.y = top;
    [v addView:label x:x];
    v.y += METRICS_NOTE_GAP;
    NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, width,
                                                                       METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    [field setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [v addView:field x:x];
    _fields[key] = field;
    return field;
}

// Where the field of a captioned row starts, from the row's top
- (CGFloat)captionHeight
{
    return NSHeight([SLMakeLabel(NSLocalizedString(@"Name", nil), METRICS_FONT_SYSTEM_REGULAR_11) frame]) + METRICS_NOTE_GAP;
}

// A number field, then "of" and a second number field, as in "Track 3 of 12"
- (void)addField:(NSString *)key ofField:(NSString *)countKey caption:(NSString *)caption x:(CGFloat)x
             top:(CGFloat)top to:(SLFormView *)v
{
    NSTextField *field = [self addField:key caption:caption x:x width:kNumberWidth top:top to:v];
    NSTextField *of = SLMakeLabel(NSLocalizedString(@"of", nil), nil);
    v.y = NSMinY([field frame]) + floor((METRICS_TEXT_INPUT_FIELD_HEIGHT - NSHeight([of frame])) / 2);
    CGFloat ofX = x + kNumberWidth + METRICS_SPACE_8;
    [v addView:of x:ofX];
    [self addField:countKey caption:@"" x:ofX + NSWidth([of frame]) + METRICS_SPACE_8 width:kNumberWidth
               top:top to:v];
}

- (NSButton *)addCheck:(NSString *)key title:(NSString *)title
{
    NSButton *b = SLMakeCheckbox(title, self, @selector(checkClicked:));
    [b setAllowsMixedState:YES];
    _checks[key] = b;
    return b;
}

// A click leaves "mixed" for good: on or off for every song
- (void)checkClicked:(NSButton *)sender
{
    if ([sender state] == NSMixedState) {
        [sender setState:NSOnState];
    }
}

- (NSView *)buildInfo
{
    SLFormView *v = [self pane];
    CGFloat w = [v rowWidth];
    CGFloat half = (w - METRICS_SPACE_16) / 2;
    CGFloat right = half + METRICS_SPACE_16;
    // Each row: captions, fields, then the space before the next row
    CGFloat row = [self captionHeight] + METRICS_TEXT_INPUT_FIELD_HEIGHT + METRICS_SPACE_16;
    CGFloat top = v.y;
    [self addField:@"name" caption:NSLocalizedString(@"Name", nil) x:0 width:w top:top to:v];
    top += row;
    [self addField:@"artist" caption:NSLocalizedString(@"Artist", nil) x:0 width:half top:top to:v];
    [self addField:@"year" caption:NSLocalizedString(@"Year", nil) x:right width:kYearWidth top:top to:v];
    [self addField:@"bpm" caption:@"BPM" x:right + kYearWidth + METRICS_SPACE_16 width:kNumberWidth
               top:top to:v];
    top += row;
    [self addField:@"albumArtist" caption:NSLocalizedString(@"Album Artist", nil) x:0 width:half top:top to:v];
    [self addField:@"trackNumber" ofField:@"trackCount" caption:NSLocalizedString(@"Track Number", nil) x:right top:top to:v];
    top += row;
    [self addField:@"album" caption:NSLocalizedString(@"Album", nil) x:0 width:half top:top to:v];
    [self addField:@"discNumber" ofField:@"discCount" caption:NSLocalizedString(@"Disc Number", nil) x:right top:top to:v];
    top += row;
    [self addField:@"grouping" caption:NSLocalizedString(@"Grouping", nil) x:0 width:half top:top to:v];
    NSButton *compilation = [self addCheck:@"compilation" title:NSLocalizedString(@"Part of a compilation", nil)];
    // On the line of the fields beside it
    v.y = top + [self captionHeight] + floor((METRICS_TEXT_INPUT_FIELD_HEIGHT - METRICS_RADIO_BUTTON_SIZE) / 2);
    [v addView:compilation x:right];
    top += row;
    [self addField:@"composer" caption:NSLocalizedString(@"Composer", nil) x:0 width:w top:top to:v];
    top += row;
    [self addField:@"genre" caption:NSLocalizedString(@"Genre", nil) x:0 width:half top:top to:v];
    v.y = top;
    [v addView:SLMakeLabel(NSLocalizedString(@"Rating", nil), METRICS_FONT_SYSTEM_REGULAR_11) x:right];
    v.y += METRICS_NOTE_GAP + floor((METRICS_TEXT_INPUT_FIELD_HEIGHT - METRICS_BUTTON_HEIGHT) / 2);
    _ratingPopUp = SLMakePopUp(@[NSLocalizedString(@"None", nil), @"*", @"* *", @"* * *", @"* * * *", @"* * * * *"],
                               kRatingPopUpWidth, nil, NULL);
    [v addView:_ratingPopUp x:right];
    top += row;
    NSTextField *comments = [self addField:@"comments" caption:NSLocalizedString(@"Comments", nil) x:0 width:w top:top to:v];
    [comments setFrameSize:NSMakeSize(w, kCommentsHeight)];
    v.y = NSMaxY([comments frame]);
    [[comments cell] setWraps:YES];
    [[comments cell] setScrollable:NO];
    [v finish];
    return v;
}

- (NSView *)buildOptions
{
    SLFormView *v = [self pane];
    v.labelWidth = kOptionsLabelWidth;
    CGFloat controlX = kOptionsLabelWidth + METRICS_SPACE_8;
    _volumeSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(0, 0, kVolumeSliderWidth, METRICS_SLIDER_HEIGHT)];
    [_volumeSlider setMinValue:-100];
    [_volumeSlider setMaxValue:100];
    [_volumeSlider setTarget:self];
    [_volumeSlider setAction:@selector(volumeMoved:)];
    _volumeLabel = SLMakeLabel(@"", nil);
    [_volumeLabel setFrameSize:NSMakeSize(kVolumeLabelWidth, NSHeight([_volumeLabel frame]))];
    [v addLabel:NSLocalizedString(@"Volume Adjustment:", nil) controls:@[_volumeSlider, _volumeLabel]];
    // The slider's scale: its ends and its middle
    NSArray *marks = @[@"-100%", NSLocalizedString(@"None", nil), @"+100%"];
    CGFloat top = v.y;
    for (NSUInteger i = 0; i < [marks count]; i++) {
        NSTextField *mark = SLMakeLabel(marks[i], METRICS_FONT_LABEL_10);
        CGFloat x = controlX + floor((kVolumeSliderWidth - NSWidth([mark frame])) * i / ([marks count] - 1));
        v.y = top;
        [v addView:mark x:x];
    }
    [v addSpace:METRICS_SPACE_16];
    _presetPopUp = SLMakePopUp(@[], kPresetPopUpWidth, nil, NULL);
    [v addLabel:NSLocalizedString(@"Equalizer Preset:", nil) controls:@[_presetPopUp]];
    [v addSpace:METRICS_SPACE_20];
    NSArray *times = @[@[@"startTime", NSLocalizedString(@"Start Time:", nil)], @[@"stopTime", NSLocalizedString(@"Stop Time:", nil)]];
    for (NSArray *t in times) {
        NSTextField *f = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, kTimeFieldWidth,
                                                                   METRICS_TEXT_INPUT_FIELD_HEIGHT)];
        [[f cell] setPlaceholderString:[t[0] isEqual:@"startTime"] ? @"0:00" : @"the end"];
        [v addLabel:t[1] controls:@[f]];
        _timeFields[t[0]] = f;
        [v addSpace:METRICS_SPACE_8];
    }
    [v addSpace:METRICS_SPACE_20 - METRICS_SPACE_8];
    [v addView:[self addCheck:@"bookmarkable" title:NSLocalizedString(@"Remember playback position", nil)] x:controlX];
    [v addSpace:METRICS_RADIO_BUTTON_LINE_SPACING - METRICS_RADIO_BUTTON_SIZE];
    [v addView:[self addCheck:@"disabled" title:NSLocalizedString(@"Skip when playing through a list", nil)] x:controlX];
    [v finish];
    return v;
}

- (NSView *)buildSorting
{
    SLFormView *v = [self pane];
    NSArray *rows = @[@[@"sortName", NSLocalizedString(@"Sort Name", nil)], @[@"sortArtist", NSLocalizedString(@"Sort Artist", nil)],
                      @[@"sortAlbumArtist", NSLocalizedString(@"Sort Album Artist", nil)], @[@"sortAlbum", NSLocalizedString(@"Sort Album", nil)],
                      @[@"sortComposer", NSLocalizedString(@"Sort Composer", nil)]];
    for (NSArray *row in rows) {
        [self addField:row[0] caption:row[1] x:0 width:[v rowWidth] top:v.y to:v];
        [v addSpace:METRICS_SPACE_16];
    }
    [v addNote:NSLocalizedString(@"A song is sorted by these instead of the names shown, when they are filled in.", nil) x:0];
    [v finish];
    return v;
}

- (NSView *)buildLyrics
{
    SLFormView *v = [self pane];
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, [v rowWidth], kArtworkSide)];
    [scroll setHasVerticalScroller:YES];
    [scroll setBorderType:NSBezelBorder];
    // As tall as the tallest pane allows
    [scroll setAutoresizingMask:NSViewHeightSizable];
    _lyricsView = [[NSTextView alloc] initWithFrame:[[scroll contentView] bounds]];
    [_lyricsView setRichText:NO];
    [_lyricsView setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [_lyricsView setAutoresizingMask:NSViewWidthSizable];
    [scroll setDocumentView:_lyricsView];
    [v addView:scroll x:0];
    [v finish];
    return v;
}

- (void)volumeMoved:(id)sender
{
    _volumeTouched = YES;
    [self showVolume];
}

- (void)showVolume
{
    NSInteger percent = (NSInteger)lround([_volumeSlider doubleValue]);
    [_volumeLabel setStringValue:percent == 0 ? NSLocalizedString(@"None", nil) : [NSString stringWithFormat:@"%+ld%%", (long)percent]];
}

- (NSView *)buildArtwork
{
    SLFormView *v = [self pane];
    NSTextField *hint = SLMakeLabel(NSLocalizedString(@"Drag a picture here, or add one from a file.", nil), nil);
    [hint setAlignment:NSCenterTextAlignment];
    [hint setTextColor:[NSColor darkGrayColor]];
    [hint setFrameSize:NSMakeSize([v rowWidth], NSHeight([hint frame]))];
    [v addView:hint x:0];
    [v addSpace:METRICS_SPACE_16];
    _artworkView = [[NSImageView alloc] initWithFrame:NSMakeRect(0, 0, kArtworkSide, kArtworkSide)];
    [_artworkView setImageScaling:NSImageScaleProportionallyUpOrDown];
    [_artworkView setImageFrameStyle:NSImageFrameGrayBezel];
    [_artworkView setEditable:YES];
    [_artworkView setTarget:self];
    [_artworkView setAction:@selector(artworkDropped:)];
    [v addView:_artworkView x:floor(([v rowWidth] - kArtworkSide) / 2)];
    [v addSpace:METRICS_SPACE_16];
    // Centered under the picture they change
    NSButton *add = SLMakePushButton(NSLocalizedString(@"Add...", nil), self, @selector(addArtwork:));
    NSButton *remove = SLMakePushButton(NSLocalizedString(@"Remove", nil), self, @selector(removeArtwork:));
    CGFloat both = NSWidth([add frame]) + METRICS_BUTTON_HORIZ_INTERSPACE + NSWidth([remove frame]);
    CGFloat top = v.y;
    CGFloat x = 2 * floor(([v rowWidth] - both) / 4);
    [v addView:add x:x];
    v.y = top;
    [v addView:remove x:x + NSWidth([add frame]) + METRICS_BUTTON_HORIZ_INTERSPACE];
    [v finish];
    return v;
}

- (void)buildPanel
{
    NSArray *titles = @[NSLocalizedString(@"Summary", nil), NSLocalizedString(@"Info", nil), NSLocalizedString(@"Options", nil), NSLocalizedString(@"Sorting", nil), NSLocalizedString(@"Lyrics", nil), NSLocalizedString(@"Artwork", nil)];
    NSArray *panes = @[[self buildSummary], [self buildInfo], [self buildOptions], [self buildSorting],
                       [self buildLyrics], [self buildArtwork]];
    // Every pane as tall as the tallest, so their rows start at the top
    CGFloat height = 0;
    for (NSView *pane in panes) {
        height = MAX(height, NSHeight([pane frame]));
    }
    for (NSView *pane in panes) {
        [pane setFrameSize:NSMakeSize(kPaneWidth, height)];
    }
    _tabs = SLMakeTabView(titles, panes);
    CGFloat buttonsTop = METRICS_CONTENT_BOTTOM_MARGIN + METRICS_BUTTON_HEIGHT + METRICS_SPACE_16;
    NSSize size = NSMakeSize(NSWidth([_tabs frame]) + 2 * METRICS_CONTENT_SIDE_MARGIN,
                             METRICS_SPACE_12 + NSHeight([_tabs frame]) + buttonsTop);
    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, size.width, size.height)
                                        styleMask:NSTitledWindowMask | NSClosableWindowMask
                                          backing:NSBackingStoreBuffered
                                            defer:NO];
    [_panel setReleasedWhenClosed:NO];
    [_panel setHidesOnDeactivate:NO];
    [_panel setFloatingPanel:NO];
    NSView *content = [_panel contentView];
    [_tabs setFrameOrigin:NSMakePoint(METRICS_CONTENT_SIDE_MARGIN, buttonsTop)];
    [content addSubview:_tabs];
    NSButton *cancel = SLMakePushButton(NSLocalizedString(@"Cancel", nil), self, @selector(cancel:));
    [cancel setKeyEquivalent:@"\e"];
    NSButton *ok = SLMakePushButton(@"OK", self, @selector(ok:));
    [ok setKeyEquivalent:@"\r"];
    [content addSubview:cancel];
    [content addSubview:ok];
    SLPlaceButtonsAtLowerRight(@[cancel, ok], size.width);
    [_panel center];
}

/// The value every track shares, else nil.
- (id)sharedValueForKey:(NSString *)key
{
    id first = [_tracks[0] valueForKey:key];
    for (SLTrack *t in _tracks) {
        id v = [t valueForKey:key];
        if (!(v == first || [v isEqual:first])) {
            return nil;
        }
    }
    return first ?: @"";
}

- (NSString *)summaryForTrack:(SLTrack *)t
{
    NSDateFormatter *dates = [[NSDateFormatter alloc] init];
    [dates setDateStyle:NSDateFormatterMediumStyle];
    [dates setTimeStyle:NSDateFormatterShortStyle];
    NSMutableArray *lines = [NSMutableArray array];
    [lines addObject:[NSString stringWithFormat:NSLocalizedString(@"Kind: %@", nil), t.kind ?: NSLocalizedString(@"Audio file", nil)]];
    [lines addObject:[NSString stringWithFormat:NSLocalizedString(@"Size: %@", nil), SLFormatSize(t.size)]];
    [lines addObject:[NSString stringWithFormat:NSLocalizedString(@"Time: %@", nil), SLFormatTime(t.totalTime / 1000.0)]];
    if (t.bitRate > 0) {
        [lines addObject:[NSString stringWithFormat:NSLocalizedString(@"Bit Rate: %ld kbps", nil), (long)t.bitRate]];
    }
    if (t.sampleRate > 0) {
        [lines addObject:[NSString stringWithFormat:NSLocalizedString(@"Sample Rate: %@ Hz", nil), SLFormatInteger(t.sampleRate)]];
    }
    if (t.dateModified) {
        [lines addObject:[NSString stringWithFormat:NSLocalizedString(@"Date Modified: %@", nil), [dates stringFromDate:t.dateModified]]];
    }
    if (t.dateAdded) {
        [lines addObject:[NSString stringWithFormat:NSLocalizedString(@"Date Added: %@", nil), [dates stringFromDate:t.dateAdded]]];
    }
    [lines addObject:[NSString stringWithFormat:NSLocalizedString(@"Plays: %ld", nil), (long)t.playCount]];
    [lines addObject:[NSString stringWithFormat:NSLocalizedString(@"Last Played: %@", nil),
                      t.playDate ? [dates stringFromDate:t.playDate] : NSLocalizedString(@"Never", nil)]];
    [lines addObject:@""];
    NSString *path = [t path];
    BOOL missing = path == nil || ![[NSFileManager defaultManager] fileExistsAtPath:path];
    [lines addObject:[NSString stringWithFormat:NSLocalizedString(@"Where: %@%@", nil), path ?: t.location ?: @"",
                      missing ? NSLocalizedString(@"  (the file cannot be found)", nil) : @""]];
    return [lines componentsJoinedByString:@"\n"];
}

- (void)fillSummary
{
    if ([_tracks count] == 1) {
        SLTrack *t = _tracks[0];
        [_summaryTitle setStringValue:[NSString stringWithFormat:@"%@\n%@\n%@", [t displayName],
                                       t.artist ?: @"", t.album ?: @""]];
        [_summaryText setStringValue:[self summaryForTrack:t]];
        [_summaryArtwork setImage:[_store artworkForTrack:t] ?: [_store placeholderArtwork]];
        return;
    }
    long long size = 0;
    double seconds = 0;
    for (SLTrack *t in _tracks) {
        size += t.size;
        seconds += t.totalTime / 1000.0;
    }
    [_summaryTitle setStringValue:[NSString stringWithFormat:NSLocalizedString(@"%@ selected", nil), SLFormatSongCount([_tracks count])]];
    [_summaryText setStringValue:[NSString stringWithFormat:NSLocalizedString(@"Total time: %@\nTotal size: %@\n\nChanges on the Info tab apply to every song chosen; fields left empty where the songs differ stay as they are.", nil),
                                  SLFormatTotalTime(seconds), SLFormatSize(size)]];
    [_summaryArtwork setImage:[_store placeholderArtwork]];
}

- (void)fillInfo
{
    [_original removeAllObjects];
    BOOL many = [_tracks count] > 1;
    for (NSString *key in _fields) {
        NSTextField *f = _fields[key];
        id shared = [self sharedValueForKey:key];
        NSString *text = @"";
        if (shared) {
            text = [shared isKindOfClass:[NSNumber class]]
                ? ([shared integerValue] > 0 ? [shared stringValue] : @"") : shared;
            _original[key] = text;
        }
        [f setStringValue:text];
        [[f cell] setPlaceholderString:shared == nil && many ? NSLocalizedString(@"Mixed", nil) : @""];
    }
    [_originalChecks removeAllObjects];
    for (NSString *key in _checks) {
        NSNumber *shared = [self sharedValueForKey:key];
        NSInteger state = shared ? ([shared boolValue] ? NSOnState : NSOffState) : NSMixedState;
        [_checks[key] setState:state];
        _originalChecks[key] = @(state);
    }
    for (NSString *key in _timeFields) {
        NSNumber *shared = [self sharedValueForKey:key];
        NSString *text = shared && [shared integerValue] > 0
            ? SLFormatTime([shared integerValue] / 1000.0) : @"";
        [_timeFields[key] setStringValue:text];
        [[_timeFields[key] cell] setPlaceholderString:shared == nil && many ? NSLocalizedString(@"Mixed", nil)
                                 : ([key isEqual:@"startTime"] ? @"0:00" : @"the end")];
        if (shared) {
            _original[key] = text;
        } else {
            [_original removeObjectForKey:key];
        }
    }
    NSNumber *volume = [self sharedValueForKey:@"volumeAdjustment"];
    [_volumeSlider setDoubleValue:volume ? round([volume integerValue] * 100.0 / 255.0) : 0];
    _volumeTouched = NO;
    [self showVolume];
    if (volume == nil) {
        [_volumeLabel setStringValue:NSLocalizedString(@"Mixed", nil)];
    }
    // The shown names, so the user sees what a sort field stands in for
    for (NSString *key in @[@"sortName", @"sortArtist", @"sortAlbumArtist", @"sortAlbum",
                            @"sortComposer"]) {
        if ([[_fields[key] stringValue] length] == 0 && !(many && _original[key] == nil)) {
            NSString *shown = [key isEqual:@"sortName"] ? @"name" : [[key substringFromIndex:4]
                               stringByReplacingCharactersInRange:NSMakeRange(0, 1)
                               withString:[[key substringWithRange:NSMakeRange(4, 1)] lowercaseString]];
            id value = [self sharedValueForKey:shown];
            [[_fields[key] cell] setPlaceholderString:[value isKindOfClass:[NSString class]] ? value : @""];
        }
    }
    [self fillPresetPopUp];
    NSString *lyrics = [self sharedValueForKey:@"lyrics"];
    _originalLyrics = lyrics;
    [_lyricsView setString:lyrics ?: @""];
    [_lyricsView setEditable:!many || lyrics != nil];
    NSNumber *stars = [self sharedValueForKey:@"stars"];
    _originalRating = stars ? [stars integerValue] : -1;
    // GNUstep does not take removing an item that is not there
    if ([_ratingPopUp indexOfItemWithTitle:NSLocalizedString(@"Mixed", nil)] >= 0) {
        [_ratingPopUp removeItemWithTitle:NSLocalizedString(@"Mixed", nil)];
    }
    if (stars) {
        [_ratingPopUp selectItemAtIndex:[stars integerValue]];
    } else {
        [_ratingPopUp addItemWithTitle:NSLocalizedString(@"Mixed", nil)];
        [_ratingPopUp selectItemWithTitle:NSLocalizedString(@"Mixed", nil)];
    }
}

- (void)fillPresetPopUp
{
    [_presetPopUp removeAllItems];
    [_presetPopUp addItemWithTitle:NSLocalizedString(@"None", nil)];
    [[_presetPopUp menu] addItem:[NSMenuItem separatorItem]];
    for (NSString *name in _presetNames) {
        // The pop-up keeps one item per title
        if ([_presetPopUp indexOfItemWithTitle:name] < 0) {
            [_presetPopUp addItemWithTitle:name];
        }
    }
    id shared = [self sharedValueForKey:@"equalizer"];
    _originalPreset = shared;
    if (shared == nil) {
        [[_presetPopUp menu] insertItem:[NSMenuItem separatorItem] atIndex:0];
        [_presetPopUp insertItemWithTitle:NSLocalizedString(@"Mixed", nil) atIndex:0];
        [_presetPopUp selectItemAtIndex:0];
    } else if ([shared length] == 0) {
        [_presetPopUp selectItemWithTitle:NSLocalizedString(@"None", nil)];
    } else {
        // A preset since deleted is still shown, so OK does not drop it
        if ([_presetPopUp indexOfItemWithTitle:shared] < 0) {
            [_presetPopUp addItemWithTitle:shared];
        }
        [_presetPopUp selectItemWithTitle:shared];
    }
}

- (void)fillArtwork
{
    _newArtwork = nil;
    _removeArtwork = NO;
    NSImage *image = nil;
    for (SLTrack *t in _tracks) {
        image = [_store artworkForTrack:t];
        if (image) {
            break;
        }
    }
    [_artworkView setImage:image];
}

- (void)showTracks:(NSArray *)tracks
{
    if ([tracks count] == 0) {
        return;
    }
    _tracks = [tracks copy];
    [_panel setTitle:[tracks count] == 1 ? [tracks[0] displayName]
                                         : [NSString stringWithFormat:NSLocalizedString(@"%@ - Info", nil), SLFormatSongCount([tracks count])]];
    [self fillSummary];
    [self fillInfo];
    [self fillArtwork];
    if ([tracks count] > 1) {
        [_tabs selectTabViewItemWithIdentifier:@"Info"];
    }
    [_panel makeKeyAndOrderFront:nil];
}

- (void)artworkDropped:(id)sender
{
    NSImage *image = [_artworkView image];
    _newArtwork = image ? [image TIFFRepresentation] : nil;
    _removeArtwork = image == nil;
    // Keep it small on disk: a PNG of the picture as dropped
    if (_newArtwork) {
        NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData:_newArtwork];
        NSData *png = [rep representationUsingType:NSPNGFileType properties:@{}];
        if (png) {
            _newArtwork = png;
        }
    }
}

- (void)addArtwork:(id)sender
{
    NSOpenPanel *open = [NSOpenPanel openPanel];
    [open setAllowsMultipleSelection:NO];
    [open setCanChooseDirectories:NO];
    if ([open runModalForTypes:[NSImage imageFileTypes]] != NSModalResponseOK) {
        return;
    }
    NSString *path = [[open filenames] firstObject];
    NSData *data = path ? [NSData dataWithContentsOfFile:path] : nil;
    NSImage *image = data ? [[NSImage alloc] initWithData:data] : nil;
    if (image == nil) {
        NSBeep();
        return;
    }
    [_artworkView setImage:image];
    _newArtwork = data;
    _removeArtwork = NO;
}

- (void)removeArtwork:(id)sender
{
    [_artworkView setImage:nil];
    _newArtwork = nil;
    _removeArtwork = YES;
}

- (void)applyChanges
{
    NSMutableDictionary *changes = [NSMutableDictionary dictionary];
    for (NSString *key in _fields) {
        NSString *text = [[_fields[key] stringValue] stringByTrimmingCharactersInSet:
                          [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSString *original = _original[key];
        // A field left empty where the songs differ keeps their values
        if (original == nil ? [text length] == 0 : [text isEqual:original]) {
            continue;
        }
        changes[key] = text;
    }
    NSInteger rating = [_ratingPopUp indexOfSelectedItem];
    BOOL ratingChanged = rating <= 5 && rating != _originalRating;
    NSMutableDictionary *checkChanges = [NSMutableDictionary dictionary];
    for (NSString *key in _checks) {
        NSInteger state = [_checks[key] state];
        if (state != NSMixedState && state != [_originalChecks[key] integerValue]) {
            checkChanges[key] = @(state == NSOnState);
        }
    }
    NSMutableDictionary *timeChanges = [NSMutableDictionary dictionary];
    for (NSString *key in _timeFields) {
        NSString *text = [[_timeFields[key] stringValue] stringByTrimmingCharactersInSet:
                          [NSCharacterSet whitespaceCharacterSet]];
        NSString *original = _original[key];
        if (original == nil ? [text length] == 0 : [text isEqual:original]) {
            continue;
        }
        NSTimeInterval seconds = [text length] ? SLParseTime(text) : 0;
        if (seconds >= 0) {
            timeChanges[key] = @((NSInteger)llround(seconds * 1000));
        }
    }
    NSString *lyrics = [_lyricsView string];
    BOOL lyricsChanged = [_lyricsView isEditable]
        && !([lyrics isEqual:_originalLyrics ?: @""]);
    NSString *preset = [_presetPopUp titleOfSelectedItem];
    if ([preset isEqual:@"None"]) {
        preset = @"";
    }
    BOOL presetChanged = preset && ![preset isEqual:@"Mixed"] && ![preset isEqual:_originalPreset];
    BOOL changed = [changes count] > 0 || ratingChanged || [checkChanges count] > 0
        || [timeChanges count] > 0 || _volumeTouched || lyricsChanged || presetChanged;
    if (!changed && _newArtwork == nil && !_removeArtwork) {
        return;
    }
    NSArray *numbers = numberFields();
    SLUndoRegisterTrackEdit([_store library], _tracks, NSLocalizedString(@"Get Info", nil));
    for (SLTrack *t in _tracks) {
        for (NSString *key in changes) {
            NSString *text = changes[key];
            if ([numbers containsObject:key]) {
                [t setValue:@([text integerValue]) forKey:key];
            } else {
                [t setValue:[text length] ? text : nil forKey:key];
            }
        }
        if (ratingChanged) {
            [t setStars:rating];
        }
        [t setValuesForKeysWithDictionary:checkChanges];
        [t setValuesForKeysWithDictionary:timeChanges];
        if (_volumeTouched) {
            t.volumeAdjustment = (NSInteger)lround([_volumeSlider doubleValue] * 255.0 / 100.0);
        }
        if (lyricsChanged) {
            t.lyrics = [lyrics length] ? lyrics : nil;
        }
        if (presetChanged) {
            t.equalizer = [preset length] ? preset : nil;
        }
    }
    if (_newArtwork) {
        for (SLTrack *t in _tracks) {
            [_store storeArtwork:_newArtwork forTrack:t];
        }
    } else if (_removeArtwork) {
        [_store removeArtworkForTracks:_tracks];
    }
    [[_store library] tracksDidChange:_tracks];
}

- (void)ok:(id)sender
{
    [_panel makeFirstResponder:nil];
    [self applyChanges];
    [_panel orderOut:nil];
}

- (void)cancel:(id)sender
{
    [_panel orderOut:nil];
}

@end
