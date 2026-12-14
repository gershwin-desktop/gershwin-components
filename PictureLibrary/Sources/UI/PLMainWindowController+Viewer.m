/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLMainWindowController+Private.h"
#import "PLLibrary.h"
#import "PLPhoto.h"
#import "PLEdits.h"
#import "PLThumbnailCache.h"
#import "PLBars.h"
#import "PLGlyphs.h"
#import "PLLayout.h"
#import "AppearanceMetrics.h"

static NSString *const kViewerChannel = @"viewer";
static const CGFloat kStraightenWidth = 110.0;
/// While a slider is dragged the picture is made this small, so it
/// keeps up; the full one follows when the slider is let go.
static const NSUInteger kQuickSide = 900;

/// The crop shapes offered, width over height; 0 is any shape, -1 the
/// photo's own.
static const double kAspects[] = {0, -1, 1, 4.0 / 3.0, 3.0 / 2.0, 16.0 / 9.0};

@implementation PLMainWindowController (Viewer)

- (void)buildViewerIn:(NSView *)pane
{
    self.viewer = [[PLViewerView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
    self.viewer.delegate = self;
    [self.viewer setHidden:YES];
    [pane addSubview:self.viewer];

    PLBarView *bar = [[PLBarView alloc] initWithFrame:NSMakeRect(0, 0, 400, PLBarHeight)];
    bar.hairlineAtTop = YES;
    [bar setHidden:YES];
    self.editBar = bar;
    [pane addSubview:bar];

    self.previousButton = PLMakeBarButton(@"previous", self, @selector(showPreviousPhoto:), NSLocalizedString(@"Previous photo", nil));
    self.nextButton = PLMakeBarButton(@"next", self, @selector(showNextPhoto:), NSLocalizedString(@"Next photo", nil));
    self.viewerTitleLabel = PLMakeLabel(@"", METRICS_FONT_SYSTEM_REGULAR_11);
    [self.viewerTitleLabel setFrameSize:NSMakeSize(70, METRICS_SMALL_ROW_HEIGHT)];
    self.rotateLeftButton = PLMakeBarButton(@"rotateLeft", self, @selector(rotateLeft:), NSLocalizedString(@"Rotate left", nil));
    self.rotateRightButton = PLMakeBarButton(@"rotateRight", self, @selector(rotateRight:), NSLocalizedString(@"Rotate right", nil));
    self.cropButton = PLMakeBarButton(@"crop", self, @selector(cropPhoto:), NSLocalizedString(@"Crop", nil));
    self.straightenIcon = [[NSImageView alloc] initWithFrame:NSMakeRect(0, 0, METRICS_BEVEL_ICON_SIDE,
                                                                        METRICS_BEVEL_ICON_SIDE)];
    [self.straightenIcon setImage:[PLGlyphs imageNamed:@"straighten" size:METRICS_BEVEL_ICON_SIDE color:nil]];
    self.straightenSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(0, 0, kStraightenWidth,
                                                                       METRICS_SLIDER_HEIGHT)];
    [[self.straightenSlider cell] setControlSize:NSSmallControlSize];
    [self.straightenSlider setMinValue:-PLStraightenLimit];
    [self.straightenSlider setMaxValue:PLStraightenLimit];
    [self.straightenSlider setContinuous:YES];
    [self.straightenSlider setTarget:self];
    [self.straightenSlider setAction:@selector(straightenChanged:)];
    [self.straightenSlider setToolTip:NSLocalizedString(@"Straighten", nil)];
    self.adjustButton = PLMakeBarButton(@"adjust", self, @selector(toggleAdjust:), NSLocalizedString(@"Adjust the colors", nil));
    self.revertButton = PLMakePushButton(NSLocalizedString(@"Revert to Original", nil), self, @selector(revertToOriginal:));
    self.doneButton = PLMakePushButton(NSLocalizedString(@"Done", nil), self, @selector(closeViewerClicked:));

    NSMutableArray *aspectTitles = [NSMutableArray arrayWithObjects:NSLocalizedString(@"Any Shape", nil), NSLocalizedString(@"Original", nil), NSLocalizedString(@"Square", nil),
                                    @"4 x 3", @"3 x 2", @"16 x 9", nil];
    self.cropAspectPopUp = PLMakePopUp(aspectTitles, 120, self, @selector(cropAspectChanged:));
    self.cropCancelButton = PLMakePushButton(NSLocalizedString(@"Cancel", nil), self, @selector(cancelCrop:));
    self.cropApplyButton = PLMakePushButton(NSLocalizedString(@"Apply", nil), self, @selector(applyCrop:));
    for (NSView *v in @[self.previousButton, self.nextButton, self.viewerTitleLabel, self.rotateLeftButton,
                        self.rotateRightButton, self.cropButton, self.straightenIcon, self.straightenSlider,
                        self.adjustButton, self.revertButton, self.doneButton, self.cropAspectPopUp,
                        self.cropCancelButton, self.cropApplyButton]) {
        [bar addSubview:v];
    }
}

/// Places the views from X along the bar; returns where the next goes.
static CGFloat place(NSArray *views, NSView *bar, CGFloat x)
{
    CGFloat height = NSHeight([bar bounds]);
    for (NSView *v in views) {
        [v setFrameOrigin:NSMakePoint(x, floor((height - NSHeight([v frame])) / 2))];
        x = NSMaxX([v frame]) + METRICS_SPACE_8;
    }
    return x;
}

static CGFloat widthOf(NSArray *views)
{
    CGFloat w = 0;
    for (NSView *v in views) {
        w += NSWidth([v frame]) + METRICS_SPACE_8;
    }
    return w > 0 ? w - METRICS_SPACE_8 : 0;
}

- (void)layoutViewerIn:(NSRect)rect
{
    BOOL shown = NSWidth(rect) > 0;
    [self.viewer setHidden:!shown];
    [self.editBar setHidden:!shown];
    if (!shown) {
        return;
    }
    [self.viewer setFrame:NSMakeRect(NSMinX(rect), NSMinY(rect), NSWidth(rect), NSHeight(rect) - PLBarHeight)];
    PLBarView *bar = self.editBar;
    [bar setFrame:NSMakeRect(NSMinX(rect), NSMaxY(rect) - PLBarHeight, NSWidth(rect), PLBarHeight)];
    CGFloat width = NSWidth(rect);

    place(@[self.previousButton, self.nextButton, self.viewerTitleLabel], bar, METRICS_SPACE_8);
    NSArray *tools = @[self.rotateLeftButton, self.rotateRightButton, self.cropButton, self.straightenIcon,
                       self.straightenSlider, self.adjustButton, self.revertButton];
    NSArray *cropTools = @[self.cropAspectPopUp, self.cropCancelButton, self.cropApplyButton];
    BOOL cropping = self.cropping;
    for (NSView *v in tools) {
        [v setHidden:cropping];
    }
    for (NSView *v in cropTools) {
        [v setHidden:!cropping];
    }
    [self.doneButton setHidden:cropping];
    // The tools in the middle when there is room, else after the title
    NSArray *middle = cropping ? cropTools : tools;
    CGFloat left = NSMaxX([self.viewerTitleLabel frame]) + METRICS_SPACE_16;
    CGFloat x = MAX(left, floor((width - widthOf(middle)) / 2));
    place(middle, bar, x);
    place(@[self.doneButton], bar, width - METRICS_SPACE_8 - NSWidth([self.doneButton frame]));
}

#pragma mark - Opening and closing

- (PLPhoto *)viewerPhoto
{
    return self.viewerIndex < [self.viewerPhotos count] ? self.viewerPhotos[self.viewerIndex] : nil;
}

- (void)openViewerWithPhotos:(NSArray *)photos index:(NSUInteger)index
{
    if (index >= [photos count]) {
        return;
    }
    self.viewerPhotos = photos;
    self.viewerIndex = index;
    self.viewing = YES;
    self.cropping = NO;
    self.workingEdits = nil;
    self.viewer.cropping = NO;
    self.viewer.image = nil;
    [self updateView];
    [self layoutContent];
    [self showViewerPhoto];
    [self.window makeFirstResponder:self.viewer];
}

- (void)closeViewer
{
    if (!self.viewing) {
        return;
    }
    PLPhoto *shown = [self viewerPhoto];
    [self endCropKeeping:NO];
    self.viewing = NO;
    self.workingEdits = nil;
    self.viewer.image = nil;
    [self.adjustPanel close];
    [self updateView];
    [self layoutContent];
    // Back in the grid at the photo last shown
    NSNumber *item = shown ? self.itemOfPhotoID[@(shown.photoID)] : nil;
    if (item && !self.state.showsEvents) {
        [self.grid selectIndexes:[NSIndexSet indexSetWithIndex:[item unsignedIntegerValue]]];
        [self.grid scrollItemToVisible:[item unsignedIntegerValue]];
        [self updateView];
    }
    [self.window makeFirstResponder:self.grid];
}

- (void)closeViewerClicked:(id)sender
{
    [self closeViewer];
}

- (void)viewerPhotosDidChange
{
    // The library changed under the photo shown: the same photo from the
    // photos shown now, else the one in its place
    PLPhoto *shown = [self viewerPhoto];
    NSArray *photos = self.shownPhotos;
    NSUInteger i = shown ? [photos indexOfObject:shown] : NSNotFound;
    if ([photos count] == 0) {
        [self closeViewer];
        return;
    }
    if (i == NSNotFound) {
        i = MIN(self.viewerIndex, [photos count] - 1);
    }
    BOOL samePhoto = i < [photos count] && photos[i] == shown;
    self.viewerPhotos = photos;
    self.viewerIndex = i;
    if (!samePhoto) {
        [self endCropKeeping:NO];
        self.workingEdits = nil;
        self.viewer.image = nil;
    }
    [self showViewerPhoto];
}

- (void)showPhotoAtIndex:(NSUInteger)index
{
    if (index >= [self.viewerPhotos count] || index == self.viewerIndex) {
        return;
    }
    self.viewerIndex = index;
    self.workingEdits = nil;
    self.viewer.image = nil;
    [self updateView];
    [self showViewerPhoto];
}

- (void)showPreviousPhoto:(id)sender
{
    if (self.viewing && self.viewerIndex > 0 && !self.cropping) {
        [self showPhotoAtIndex:self.viewerIndex - 1];
    }
}

- (void)showNextPhoto:(id)sender
{
    if (self.viewing && !self.cropping) {
        [self showPhotoAtIndex:self.viewerIndex + 1];
    }
}

#pragma mark - Showing

- (PLEdits *)shownEdits
{
    return self.workingEdits ?: [self viewerPhoto].edits;
}

/// The longest side worth making for the viewer, in pixels.
- (NSUInteger)viewerSide
{
    NSRect b = [self.viewer bounds];
    CGFloat side = MAX(NSWidth(b), NSHeight(b));
    return (NSUInteger)MAX(512, MIN(2560, ceil(side)));
}

- (void)showViewerPhotoQuick:(BOOL)quick
{
    PLPhoto *p = [self viewerPhoto];
    if (p == nil) {
        self.viewer.image = nil;
        return;
    }
    PLEdits *edits = [self shownEdits];
    if (self.cropping) {
        // The whole picture, with the part kept framed
        edits = [edits editsWithCrop:NSMakeRect(0, 0, 1, 1)];
    }
    if (self.viewer.image == nil && [edits isEqual:p.edits]) {
        // The thumbnail stands in until the large picture is made
        self.viewer.image = [self.thumbnails thumbnailForPhoto:p];
    }
    self.viewer.message = self.viewer.image ? nil : NSLocalizedString(@"Loading...", nil);
    int64_t photoID = p.photoID;
    __weak PLMainWindowController *weakSelf = self;
    [self.thumbnails renderPhoto:p edits:edits maxSide:quick ? kQuickSide : [self viewerSide]
                         channel:kViewerChannel completion:^(NSImage *image) {
        PLMainWindowController *me = weakSelf;
        if (me == nil || !me.viewing || [[me viewerPhoto] photoID] != photoID) {
            return;
        }
        if (image) {
            me.viewer.image = image;
            me.viewer.message = nil;
        } else if (me.viewer.image == nil) {
            me.viewer.message = NSLocalizedString(@"The photo's file cannot be read.", nil);
        }
    }];
    [self updateEditBar];
}

- (void)showViewerPhoto
{
    [self showViewerPhotoQuick:NO];
}

- (void)updateEditBar
{
    PLViewState *s = self.state;
    [self.previousButton setEnabled:s.previousEnabled];
    [self.nextButton setEnabled:s.nextEnabled];
    [self.viewerTitleLabel setStringValue:s.viewerTitle ?: @""];
    BOOL tools = s.editToolsEnabled;
    for (NSControl *c in @[self.rotateLeftButton, self.rotateRightButton, self.cropButton, self.straightenSlider,
                           self.adjustButton]) {
        [c setEnabled:tools];
    }
    [self.revertButton setEnabled:s.revertEnabled && !self.cropping];
    PLEdits *edits = [self shownEdits];
    if (edits && [[NSApp currentEvent] type] != NSLeftMouseDragged) {
        [self.straightenSlider setDoubleValue:edits.straighten];
    }
    if (edits && [self.adjustPanel isVisible]) {
        self.adjustPanel.brightness = edits.brightness;
        self.adjustPanel.contrast = edits.contrast;
        self.adjustPanel.saturation = edits.saturation;
    }
}

#pragma mark - Editing

/// Keeps EDITS for the photo shown (and the thumbnails follow).
- (void)keepEdits:(PLEdits *)edits
{
    PLPhoto *p = [self viewerPhoto];
    self.workingEdits = nil;
    if (p == nil || [edits isEqual:p.edits]) {
        return;
    }
    [self.library setEdits:edits ofPhoto:p];
    [self.thumbnails forgetPhoto:p];
}

- (void)straightenChanged:(id)sender
{
    PLPhoto *p = [self viewerPhoto];
    if (p == nil) {
        return;
    }
    double degrees = round([self.straightenSlider doubleValue] * 10) / 10;
    PLEdits *edits = [[self shownEdits] editsWithStraighten:degrees];
    NSEventType type = [[NSApp currentEvent] type];
    BOOL dragging = type == NSLeftMouseDragged || type == NSLeftMouseDown;
    if (dragging) {
        self.workingEdits = edits;
        [self showViewerPhotoQuick:YES];
    } else {
        [self keepEdits:edits];
        [self showViewerPhoto];
    }
}

- (void)adjustPanelDidChange:(PLAdjustPanel *)panel finished:(BOOL)finished
{
    if (!self.viewing || self.cropping || [self viewerPhoto] == nil) {
        return;
    }
    PLEdits *edits = [[self shownEdits] editsWithBrightness:panel.brightness contrast:panel.contrast
                                                 saturation:panel.saturation];
    if (finished) {
        [self keepEdits:edits];
        [self showViewerPhoto];
    } else {
        self.workingEdits = edits;
        [self showViewerPhotoQuick:YES];
    }
}

- (void)toggleAdjust:(id)sender
{
    if (self.adjustPanel == nil) {
        self.adjustPanel = [[PLAdjustPanel alloc] init];
        self.adjustPanel.delegate = self;
    }
    if ([self.adjustPanel isVisible]) {
        [self.adjustPanel close];
        return;
    }
    if (!self.viewing) {
        [self editPhoto:sender];
    }
    PLEdits *edits = [self shownEdits];
    self.adjustPanel.brightness = edits.brightness;
    self.adjustPanel.contrast = edits.contrast;
    self.adjustPanel.saturation = edits.saturation;
    self.adjustPanel.enabled = self.state.editToolsEnabled;
    [self.adjustPanel orderFront];
}

#pragma mark - Cropping

- (double)aspectForChoice:(NSInteger)choice
{
    PLPhoto *p = [self viewerPhoto];
    if (choice < 0 || choice >= (NSInteger)(sizeof(kAspects) / sizeof(kAspects[0])) || p == nil) {
        return 0;
    }
    NSSize whole = [[[self shownEdits] editsWithCrop:NSMakeRect(0, 0, 1, 1)]
                    outputSizeForSourceSize:NSMakeSize(p.width, p.height)];
    if (whole.width <= 0 || whole.height <= 0) {
        return 0;
    }
    double aspect = kAspects[choice];
    if (aspect < 0) {
        return whole.width / whole.height;
    }
    // A standing photo is cropped standing
    if (aspect > 0 && whole.height > whole.width) {
        aspect = 1 / aspect;
    }
    return aspect;
}

- (void)cropPhoto:(id)sender
{
    if (!self.viewing) {
        [self editPhoto:sender];
    }
    if (self.cropping || [self viewerPhoto] == nil || !self.state.editToolsEnabled) {
        return;
    }
    self.cropping = YES;
    self.viewer.image = nil;
    self.viewer.crop = [self shownEdits].crop;
    self.viewer.cropping = YES;
    self.viewer.cropAspect = [self aspectForChoice:[self.cropAspectPopUp indexOfSelectedItem]];
    [self.adjustPanel close];
    [self updateView];
    [self layoutContent];
    [self showViewerPhoto];
    [self.window makeFirstResponder:self.viewer];
    [self.window invalidateCursorRectsForView:self.viewer];
}

- (void)cropAspectChanged:(id)sender
{
    self.viewer.cropAspect = [self aspectForChoice:[self.cropAspectPopUp indexOfSelectedItem]];
}

- (void)endCropKeeping:(BOOL)keep
{
    if (!self.cropping) {
        return;
    }
    NSRect crop = self.viewer.crop;
    self.cropping = NO;
    self.viewer.cropping = NO;
    self.viewer.image = nil;
    if (keep) {
        [self keepEdits:[[self shownEdits] editsWithCrop:crop]];
    }
    [self updateView];
    [self layoutContent];
    [self showViewerPhoto];
    [self.window invalidateCursorRectsForView:self.viewer];
}

- (void)applyCrop:(id)sender
{
    [self endCropKeeping:YES];
}

- (void)cancelCrop:(id)sender
{
    [self endCropKeeping:NO];
}

#pragma mark - PLViewerViewDelegate

- (void)viewerShowPrevious:(PLViewerView *)viewer
{
    [self showPreviousPhoto:viewer];
}

- (void)viewerShowNext:(PLViewerView *)viewer
{
    [self showNextPhoto:viewer];
}

- (void)viewerCancel:(PLViewerView *)viewer
{
    if (self.cropping) {
        [self cancelCrop:viewer];
    } else {
        [self closeViewer];
    }
}

- (void)viewerConfirm:(PLViewerView *)viewer
{
    [self applyCrop:viewer];
}

@end
