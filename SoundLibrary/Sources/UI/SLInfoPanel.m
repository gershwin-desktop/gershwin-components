/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLInfoPanel.h"
#import "SLLibraryStore.h"
#import "SLLibrary.h"
#import "SLTrack.h"
#import "SLFormat.h"

static const CGFloat kPanelWidth = 500;
static const CGFloat kTabHeight = 380;

/// The number properties, edited as text: empty means none (0).
static NSArray *numberFields(void)
{
    return @[@"year", @"trackNumber", @"trackCount", @"discNumber", @"discCount"];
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
}

- (instancetype)initWithStore:(SLLibraryStore *)store
{
    if ((self = [super init])) {
        _store = store;
        _fields = [NSMutableDictionary dictionary];
        _original = [NSMutableDictionary dictionary];
        [self buildPanel];
    }
    return self;
}

- (NSTextField *)labelWithString:(NSString *)s frame:(NSRect)frame
{
    NSTextField *l = [[NSTextField alloc] initWithFrame:frame];
    [l setStringValue:s];
    [l setEditable:NO];
    [l setSelectable:NO];
    [l setBordered:NO];
    [l setDrawsBackground:NO];
    return l;
}

- (NSButton *)buttonWithTitle:(NSString *)title frame:(NSRect)frame action:(SEL)action
{
    NSButton *b = [[NSButton alloc] initWithFrame:frame];
    [b setTitle:title];
    [b setBezelStyle:NSRoundedBezelStyle];
    [b setTarget:self];
    [b setAction:action];
    return b;
}

- (NSView *)buildSummary
{
    NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kPanelWidth - 20, kTabHeight)];
    _summaryArtwork = [[NSImageView alloc] initWithFrame:NSMakeRect(12, kTabHeight - 140, 120, 120)];
    [_summaryArtwork setImageScaling:NSImageScaleProportionallyUpOrDown];
    [_summaryArtwork setImageFrameStyle:NSImageFrameGrayBezel];
    [v addSubview:_summaryArtwork];
    _summaryTitle = [self labelWithString:@"" frame:NSMakeRect(144, kTabHeight - 80, kPanelWidth - 180, 60)];
    [_summaryTitle setFont:[NSFont boldSystemFontOfSize:13]];
    [[_summaryTitle cell] setWraps:YES];
    [v addSubview:_summaryTitle];
    _summaryText = [self labelWithString:@"" frame:NSMakeRect(12, 10, kPanelWidth - 50, kTabHeight - 160)];
    [_summaryText setFont:[NSFont systemFontOfSize:11]];
    [[_summaryText cell] setWraps:YES];
    [_summaryText setSelectable:YES];
    [v addSubview:_summaryText];
    return v;
}

- (NSTextField *)addField:(NSString *)key label:(NSString *)label frame:(NSRect)frame to:(NSView *)v
{
    NSTextField *l = [self labelWithString:label frame:NSMakeRect(frame.origin.x, frame.origin.y + 24,
                                                                  frame.size.width, 16)];
    [l setFont:[NSFont systemFontOfSize:11]];
    [v addSubview:l];
    NSTextField *f = [[NSTextField alloc] initWithFrame:frame];
    [f setFont:[NSFont systemFontOfSize:12]];
    [v addSubview:f];
    _fields[key] = f;
    return f;
}

- (NSView *)buildInfo
{
    NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kPanelWidth - 20, kTabHeight)];
    CGFloat w = kPanelWidth - 50;
    CGFloat half = (w - 12) / 2;
    CGFloat y = kTabHeight - 52;
    [self addField:@"name" label:@"Name" frame:NSMakeRect(12, y, w, 22) to:v];
    y -= 46;
    [self addField:@"artist" label:@"Artist" frame:NSMakeRect(12, y, half, 22) to:v];
    [self addField:@"year" label:@"Year" frame:NSMakeRect(24 + half, y, 70, 22) to:v];
    y -= 46;
    [self addField:@"albumArtist" label:@"Album Artist" frame:NSMakeRect(12, y, half, 22) to:v];
    [self addField:@"trackNumber" label:@"Track Number" frame:NSMakeRect(24 + half, y, 40, 22) to:v];
    [v addSubview:[self labelWithString:@"of" frame:NSMakeRect(68 + half, y + 2, 16, 18)]];
    [self addField:@"trackCount" label:@"" frame:NSMakeRect(86 + half, y, 40, 22) to:v];
    y -= 46;
    [self addField:@"album" label:@"Album" frame:NSMakeRect(12, y, half, 22) to:v];
    [self addField:@"discNumber" label:@"Disc Number" frame:NSMakeRect(24 + half, y, 40, 22) to:v];
    [v addSubview:[self labelWithString:@"of" frame:NSMakeRect(68 + half, y + 2, 16, 18)]];
    [self addField:@"discCount" label:@"" frame:NSMakeRect(86 + half, y, 40, 22) to:v];
    y -= 46;
    [self addField:@"composer" label:@"Composer" frame:NSMakeRect(12, y, w, 22) to:v];
    y -= 46;
    [self addField:@"genre" label:@"Genre" frame:NSMakeRect(12, y, half, 22) to:v];
    NSTextField *ratingLabel = [self labelWithString:@"Rating" frame:NSMakeRect(24 + half, y + 24, 100, 16)];
    [ratingLabel setFont:[NSFont systemFontOfSize:11]];
    [v addSubview:ratingLabel];
    _ratingPopUp = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(24 + half, y - 1, 140, 24) pullsDown:NO];
    [_ratingPopUp addItemsWithTitles:@[@"None", @"*", @"* *", @"* * *", @"* * * *", @"* * * * *"]];
    [v addSubview:_ratingPopUp];
    y -= 46;
    NSTextField *comments = [self addField:@"comments" label:@"Comments"
                                     frame:NSMakeRect(12, 12, w, y - 12 + 22) to:v];
    [[comments cell] setWraps:YES];
    [[comments cell] setScrollable:NO];
    return v;
}

- (NSView *)buildArtwork
{
    NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kPanelWidth - 20, kTabHeight)];
    _artworkView = [[NSImageView alloc] initWithFrame:NSMakeRect((kPanelWidth - 20 - 260) / 2, 70, 260, 260)];
    [_artworkView setImageScaling:NSImageScaleProportionallyUpOrDown];
    [_artworkView setImageFrameStyle:NSImageFrameGrayBezel];
    [_artworkView setEditable:YES];
    [_artworkView setTarget:self];
    [_artworkView setAction:@selector(artworkDropped:)];
    [v addSubview:_artworkView];
    NSTextField *hint = [self labelWithString:@"Drag a picture here, or add one from a file."
                                        frame:NSMakeRect(12, 340, kPanelWidth - 50, 18)];
    [hint setAlignment:NSCenterTextAlignment];
    [hint setTextColor:[NSColor darkGrayColor]];
    [v addSubview:hint];
    [v addSubview:[self buttonWithTitle:@"Add..." frame:NSMakeRect(kPanelWidth / 2 - 110, 24, 96, 28)
                                 action:@selector(addArtwork:)]];
    [v addSubview:[self buttonWithTitle:@"Remove" frame:NSMakeRect(kPanelWidth / 2 - 4, 24, 96, 28)
                                 action:@selector(removeArtwork:)]];
    return v;
}

- (void)buildPanel
{
    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, kPanelWidth, kTabHeight + 90)
                                        styleMask:NSTitledWindowMask | NSClosableWindowMask
                                          backing:NSBackingStoreBuffered
                                            defer:NO];
    [_panel setReleasedWhenClosed:NO];
    [_panel setHidesOnDeactivate:NO];
    [_panel setFloatingPanel:NO];
    NSView *content = [_panel contentView];
    _tabs = [[NSTabView alloc] initWithFrame:NSMakeRect(4, 50, kPanelWidth - 8, kTabHeight + 34)];
    NSArray *tabs = @[@[@"Summary", [self buildSummary]], @[@"Info", [self buildInfo]],
                      @[@"Artwork", [self buildArtwork]]];
    for (NSArray *t in tabs) {
        NSTabViewItem *item = [[NSTabViewItem alloc] initWithIdentifier:t[0]];
        [item setLabel:t[0]];
        [item setView:t[1]];
        [_tabs addTabViewItem:item];
    }
    [content addSubview:_tabs];
    NSButton *cancel = [self buttonWithTitle:@"Cancel" frame:NSMakeRect(kPanelWidth - 206, 12, 90, 28)
                                      action:@selector(cancel:)];
    [cancel setKeyEquivalent:@"\e"];
    NSButton *ok = [self buttonWithTitle:@"OK" frame:NSMakeRect(kPanelWidth - 106, 12, 90, 28)
                                  action:@selector(ok:)];
    [ok setKeyEquivalent:@"\r"];
    [content addSubview:cancel];
    [content addSubview:ok];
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
    [lines addObject:[NSString stringWithFormat:@"Kind: %@", t.kind ?: @"Audio file"]];
    [lines addObject:[NSString stringWithFormat:@"Size: %@", SLFormatSize(t.size)]];
    [lines addObject:[NSString stringWithFormat:@"Time: %@", SLFormatTime(t.totalTime / 1000.0)]];
    if (t.bitRate > 0) {
        [lines addObject:[NSString stringWithFormat:@"Bit Rate: %ld kbps", (long)t.bitRate]];
    }
    if (t.sampleRate > 0) {
        [lines addObject:[NSString stringWithFormat:@"Sample Rate: %@ Hz", SLFormatInteger(t.sampleRate)]];
    }
    if (t.dateModified) {
        [lines addObject:[NSString stringWithFormat:@"Date Modified: %@", [dates stringFromDate:t.dateModified]]];
    }
    if (t.dateAdded) {
        [lines addObject:[NSString stringWithFormat:@"Date Added: %@", [dates stringFromDate:t.dateAdded]]];
    }
    [lines addObject:[NSString stringWithFormat:@"Plays: %ld", (long)t.playCount]];
    [lines addObject:[NSString stringWithFormat:@"Last Played: %@",
                      t.playDate ? [dates stringFromDate:t.playDate] : @"Never"]];
    [lines addObject:@""];
    NSString *path = [t path];
    BOOL missing = path == nil || ![[NSFileManager defaultManager] fileExistsAtPath:path];
    [lines addObject:[NSString stringWithFormat:@"Where: %@%@", path ?: t.location ?: @"",
                      missing ? @"  (the file cannot be found)" : @""]];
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
    [_summaryTitle setStringValue:[NSString stringWithFormat:@"%@ selected", SLFormatSongCount([_tracks count])]];
    [_summaryText setStringValue:[NSString stringWithFormat:@"Total time: %@\nTotal size: %@\n\n"
                                  @"Changes on the Info tab apply to every song chosen; fields left "
                                  @"empty where the songs differ stay as they are.",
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
        [[f cell] setPlaceholderString:shared == nil && many ? @"Mixed" : @""];
    }
    NSNumber *stars = [self sharedValueForKey:@"stars"];
    _originalRating = stars ? [stars integerValue] : -1;
    [_ratingPopUp removeItemWithTitle:@"Mixed"];
    if (stars) {
        [_ratingPopUp selectItemAtIndex:[stars integerValue]];
    } else {
        [_ratingPopUp addItemWithTitle:@"Mixed"];
        [_ratingPopUp selectItemWithTitle:@"Mixed"];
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
                                         : [NSString stringWithFormat:@"%@ - Info", SLFormatSongCount([tracks count])]];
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
    if ([changes count] == 0 && !ratingChanged && _newArtwork == nil && !_removeArtwork) {
        return;
    }
    NSArray *numbers = numberFields();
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
