/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLInfoPanel.h"
#import "PLLibrary.h"
#import "PLLibraryFolder.h"
#import "PLPhoto.h"
#import "PLEdits.h"
#import "PLFormat.h"
#import "PLRatingView.h"
#import "PLLayout.h"
#import "AppearanceMetrics.h"

static const CGFloat kPanelWidth = 340.0;
static const CGFloat kLabelWidth = 84.0;
static const CGFloat kDescriptionHeight = 64.0;

/// A value of the file's: selectable, so it can be copied.
static NSTextField *valueLabel(CGFloat width)
{
    NSTextField *t = PLMakeLabel(@"", METRICS_FONT_SYSTEM_REGULAR_11);
    [t setSelectable:YES];
    [[t cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
    [t setFrameSize:NSMakeSize(width, METRICS_SMALL_ROW_HEIGHT)];
    return t;
}

@interface PLInfoPanel () <NSTextFieldDelegate, NSTextViewDelegate, NSWindowDelegate>
@end

@implementation PLInfoPanel {
    PLLibrary *_library;
    PLLibraryFolder *_folder;
    NSPanel *_panel;
    NSArray *_photos;
    NSTextField *_heading;
    NSTextField *_titleField;
    PLRatingView *_rating;
    NSTextField *_keywordsField;
    NSTextView *_descriptionView;
    NSScrollView *_descriptionScroll;
    NSArray *_valueNames;
    NSMutableArray *_values;
    // A change made here comes back from the library; the fields being
    // typed in are not filled again then
    BOOL _applying;
}

- (instancetype)initWithLibrary:(PLLibrary *)library folder:(PLLibraryFolder *)folder
{
    self = [super init];
    if (self) {
        _library = library;
        _folder = folder;
        _photos = @[];
        [self build];
    }
    return self;
}

- (void)build
{
    PLFormView *form = [[PLFormView alloc] initWithWidth:kPanelWidth margin:METRICS_SPACE_16];
    form.labelWidth = kLabelWidth;
    CGFloat fieldWidth = [form rowWidth] - kLabelWidth - METRICS_SPACE_8;

    _heading = PLMakeLabel(@"", METRICS_FONT_SYSTEM_BOLD_13);
    [[_heading cell] setLineBreakMode:NSLineBreakByTruncatingTail];
    [_heading setFrameSize:NSMakeSize([form rowWidth], METRICS_ROW_HEIGHT)];
    [form addView:_heading x:0];
    [form addSpace:METRICS_SPACE_12];

    _titleField = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, fieldWidth, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    [_titleField setDelegate:self];
    [_titleField setTarget:self];
    [_titleField setAction:@selector(titleChanged:)];
    [form addLabel:NSLocalizedString(@"Title:", nil) controls:@[_titleField]];
    [form addSpace:METRICS_SPACE_8];

    NSSize starSize = [PLRatingView preferredSize];
    _rating = [[PLRatingView alloc] initWithFrame:NSMakeRect(0, 0, starSize.width, starSize.height)];
    [_rating setTarget:self];
    [_rating setAction:@selector(ratingChanged:)];
    [form addLabel:NSLocalizedString(@"Rating:", nil) controls:@[_rating]];
    [form addSpace:METRICS_SPACE_8];

    _keywordsField = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, fieldWidth,
                                                                   METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    [_keywordsField setDelegate:self];
    [_keywordsField setTarget:self];
    [_keywordsField setAction:@selector(keywordsChanged:)];
    NSTextField *keywordsLabel = [form addLabel:NSLocalizedString(@"Keywords:", nil) controls:@[_keywordsField]];
    [form addNote:NSLocalizedString(@"Separated by commas.", nil) x:[form xOf:keywordsLabel] + kLabelWidth + METRICS_SPACE_8];
    [form addSpace:METRICS_SPACE_8];

    _descriptionScroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, fieldWidth, kDescriptionHeight)];
    [_descriptionScroll setBorderType:NSBezelBorder];
    [_descriptionScroll setHasVerticalScroller:YES];
    NSSize inner = [_descriptionScroll contentSize];
    _descriptionView = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, inner.width, inner.height)];
    [_descriptionView setRichText:NO];
    [_descriptionView setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [_descriptionView setVerticallyResizable:YES];
    [_descriptionView setHorizontallyResizable:NO];
    [_descriptionView setAutoresizingMask:NSViewWidthSizable];
    [[_descriptionView textContainer] setWidthTracksTextView:YES];
    [_descriptionView setDelegate:self];
    [_descriptionScroll setDocumentView:_descriptionView];
    NSTextField *descriptionLabel = [form addLabel:NSLocalizedString(@"Description:", nil) controls:@[_descriptionScroll]];
    // The label goes beside the first line, not the middle of the box
    NSRect lf = [descriptionLabel frame];
    lf.origin.y = NSMinY([_descriptionScroll frame]) + 3;
    [descriptionLabel setFrame:lf];
    [form addSpace:METRICS_SPACE_16];

    NSBox *line = [[NSBox alloc] initWithFrame:NSMakeRect(0, 0, [form rowWidth], 1)];
    [line setBoxType:NSBoxSeparator];
    [form addView:line x:0];
    [form addSpace:METRICS_SPACE_12];

    _valueNames = @[NSLocalizedString(@"Taken:", nil), NSLocalizedString(@"Size:", nil), NSLocalizedString(@"Edited:", nil), NSLocalizedString(@"Camera:", nil), NSLocalizedString(@"Exposure:", nil), NSLocalizedString(@"Format:", nil), NSLocalizedString(@"File size:", nil),
                    NSLocalizedString(@"Imported:", nil), NSLocalizedString(@"File:", nil)];
    _values = [NSMutableArray array];
    for (NSString *name in _valueNames) {
        NSTextField *value = valueLabel(fieldWidth);
        NSTextField *label = [form addLabel:name controls:@[value]];
        [label setFont:METRICS_FONT_SYSTEM_REGULAR_11];
        [label setTextColor:[NSColor darkGrayColor]];
        [_values addObject:value];
        [form addSpace:METRICS_NOTE_GAP];
    }
    CGFloat height = [form finish];

    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, kPanelWidth, height)
                                        styleMask:NSTitledWindowMask | NSClosableWindowMask
                                          backing:NSBackingStoreBuffered defer:NO];
    [_panel setTitle:NSLocalizedString(@"Info", nil)];
    [_panel setFloatingPanel:YES];
    [_panel setBecomesKeyOnlyIfNeeded:YES];
    [_panel setHidesOnDeactivate:YES];
    [_panel setReleasedWhenClosed:NO];
    [_panel setDelegate:self];
    [_panel setContentView:form];
    [_panel setFrameAutosaveName:@"PictureLibraryInfo"];
    // The size comes from the layout, the place from where it was left
    NSRect frame = [_panel frame];
    NSRect screen = [[NSScreen mainScreen] visibleFrame];
    if (NSMaxX(frame) <= 0 || NSMinY(frame) <= 0) {
        [_panel setFrameOrigin:NSMakePoint(NSMaxX(screen) - NSWidth(frame) - METRICS_SPACE_24,
                                           NSMaxY(screen) - NSHeight(frame) - METRICS_ICON_SIDE)];
    }
    PLFitWindowKeepingPlace(_panel, NSMakeSize(kPanelWidth, height));
}

- (NSPanel *)panel
{
    return _panel;
}

- (BOOL)isVisible
{
    return [_panel isVisible];
}

- (void)orderFront
{
    [self fill];
    [_panel orderFront:nil];
}

- (void)close
{
    [self commitTyping];
    [_panel orderOut:nil];
}

- (void)windowWillClose:(NSNotification *)n
{
    [self commitTyping];
}

- (void)showPhotos:(NSArray *)photos
{
    if ([photos isEqual:_photos]) {
        return;
    }
    // What was typed belongs to the photos shown until now
    [self commitTyping];
    _photos = [photos copy] ?: @[];
    [self fill];
}

- (void)refresh
{
    if (!_applying) {
        [self fill];
    }
}

- (void)commitTyping
{
    if ([_panel firstResponder] != _panel && [_panel isVisible]) {
        [_panel makeFirstResponder:_panel];
    }
}

- (PLPhoto *)photo
{
    return [_photos count] == 1 ? _photos[0] : nil;
}

static void setValue(NSTextField *field, NSString *value)
{
    [field setStringValue:[value length] > 0 ? value : @"-"];
    [field setToolTip:[value length] > 0 ? value : nil];
}

- (void)fill
{
    NSUInteger count = [_photos count];
    PLPhoto *p = [self photo];
    BOOL editable = count > 0;
    [_titleField setEnabled:p != nil];
    [_descriptionView setEditable:p != nil];
    [_rating setEnabled:editable];
    [_keywordsField setEnabled:editable];

    if (count == 0) {
        [_heading setStringValue:NSLocalizedString(@"No Photo Chosen", nil)];
    } else if (p) {
        [_heading setStringValue:[p displayTitle]];
    } else {
        [_heading setStringValue:[NSString stringWithFormat:NSLocalizedString(@"%@ Chosen", nil), PLPhotoCount(count)]];
    }
    [_titleField setStringValue:p.title ?: @""];
    [[_titleField cell] setPlaceholderString:p ? [p displayTitle] : @""];
    [_descriptionView setString:p.photoDescription ?: @""];

    // Several photos: their rating if they share one, else all dim
    NSInteger rating = count > 0 ? [_photos[0] rating] : 0;
    for (PLPhoto *other in _photos) {
        if (other.rating != rating) {
            rating = -1;
            break;
        }
    }
    [_rating setRating:rating];
    if (p) {
        [_keywordsField setStringValue:[p.keywords componentsJoinedByString:@", "]];
        [[_keywordsField cell] setPlaceholderString:@""];
    } else {
        [_keywordsField setStringValue:@""];
        [[_keywordsField cell] setPlaceholderString:count > 1 ? NSLocalizedString(@"Added to every photo chosen", nil) : @""];
    }

    NSString *path = p ? [_folder fileOfPhoto:p] : nil;
    NSSize edited = p ? [p editedSize] : NSZeroSize;
    BOOL changed = p && ![p.edits isOriginal];
    NSArray *texts = @[
        p.dateTaken ? PLLongDate(p.dateTaken) : (p ? NSLocalizedString(@"Not recorded", nil) : @""),
        p ? PLPixelSize(p.width, p.height) : @"",
        changed ? PLPixelSize((NSInteger)edited.width, (NSInteger)edited.height) : (p ? NSLocalizedString(@"Original", nil) : @""),
        [p cameraName] ?: @"",
        p.exposure ?: @"",
        p.format ?: @"",
        p ? PLByteSize(p.fileSize) : @"",
        p.dateImported ? PLLongDate(p.dateImported) : @"",
        p ? [NSString stringWithFormat:@"%@%@", path ?: @"", p.referenced ? NSLocalizedString(@" (in place)", nil) : @""] : @""
    ];
    for (NSUInteger i = 0; i < [_values count]; i++) {
        setValue(_values[i], count == 0 ? @"" : (p ? texts[i] : @""));
    }
}

#pragma mark - Changes

- (void)apply:(void (^)(void))change
{
    _applying = YES;
    change();
    _applying = NO;
}

- (void)titleChanged:(id)sender
{
    PLPhoto *p = [self photo];
    NSString *title = [[_titleField stringValue] stringByTrimmingCharactersInSet:
                       [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (p == nil || [title isEqual:p.title ?: @""]) {
        return;
    }
    [self apply:^{
        p.title = [title length] > 0 ? title : nil;
        [self->_library photoDidChange:p];
    }];
    [_heading setStringValue:[p displayTitle]];
}

- (void)ratingChanged:(id)sender
{
    NSInteger rating = [_rating rating];
    if ([_photos count] == 0 || rating < 0) {
        return;
    }
    [self apply:^{
        [self->_library setRating:rating ofPhotos:self->_photos];
    }];
}

static NSArray *keywordsFromText(NSString *text)
{
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *part in [text componentsSeparatedByString:@","]) {
        NSString *word = [part stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([word length] > 0) {
            [words addObject:word];
        }
    }
    return words;
}

- (void)keywordsChanged:(id)sender
{
    NSArray *words = keywordsFromText([_keywordsField stringValue]);
    PLPhoto *p = [self photo];
    if (p) {
        if ([words isEqual:p.keywords]) {
            return;
        }
        [self apply:^{
            [self->_library setKeywords:words ofPhoto:p];
        }];
        [_keywordsField setStringValue:[p.keywords componentsJoinedByString:@", "]];
        return;
    }
    if ([words count] == 0 || [_photos count] == 0) {
        return;
    }
    // Several photos: the words are added to each, and the field is
    // ready for more
    [self apply:^{
        for (NSString *word in words) {
            [self->_library addKeyword:word toPhotos:self->_photos];
        }
    }];
    [_keywordsField setStringValue:@""];
}

- (void)controlTextDidEndEditing:(NSNotification *)n
{
    if ([n object] == _titleField) {
        [self titleChanged:nil];
    } else if ([n object] == _keywordsField) {
        [self keywordsChanged:nil];
    }
}

- (void)textDidEndEditing:(NSNotification *)n
{
    PLPhoto *p = [self photo];
    NSString *text = [[_descriptionView string] stringByTrimmingCharactersInSet:
                      [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (p == nil || [text isEqual:p.photoDescription ?: @""]) {
        return;
    }
    [self apply:^{
        p.photoDescription = [text length] > 0 ? text : nil;
        [self->_library photoDidChange:p];
    }];
}

@end
