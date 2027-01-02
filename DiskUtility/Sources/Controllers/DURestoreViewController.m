/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DURestoreViewController.h"

#import "AppearanceMetrics.h"
#import "DUDiskImage.h"
#import "DUStorageCapabilities.h"
#import "DUStorageVolume.h"
#import "DUErrors.h"
#import "DUOperation.h"
#import "DUOperationLogView.h"
#import "DUPaneView.h"
#import "DUOperationManager.h"
#import "DUNotifications.h"
#import "DUPartition.h"
#import "DURestoreOperation.h"
#import "DUStorageBackend.h"
#import "DUStorageDevice.h"
#import "DUStorageManager.h"
#import "DUStorageObject.h"
#import "DUZFSPool.h"
#import "DUZFSVolume.h"

static NSString * const kDefaultsConfirmDestructive =
    @"DUConfirmDestructiveOperations";

@interface DURestoreViewController ()
@property (nonatomic, strong) DUStorageManager *storageManager;
@property (nonatomic, strong) DUOperationLogView *logView;
@property (nonatomic, strong, readwrite) NSView *view;

@property (nonatomic, strong) NSTextField *sourceLabel;
@property (nonatomic, strong) NSTextField *sourceField;
@property (nonatomic, strong) NSButton *sourceChooseButton;
@property (nonatomic, strong) NSTextField *destinationLabel;
@property (nonatomic, strong) NSTextField *destinationField;
@property (nonatomic, strong) NSButton *destinationChooseButton;
@property (nonatomic, strong) NSButton *eraseDestinationCheck;
@property (nonatomic, strong) NSButton *skipChecksumCheck;
@property (nonatomic, strong) NSButton *restoreButton;

@property (nonatomic, weak) DUStorageObject *currentObject;
// Resolved objects behind the text fields; the fields hold display strings.
@property (nonatomic, strong) DUStorageObject *resolvedSource;
@property (nonatomic, strong) DUStorageObject *resolvedDestination;
// YES once the user picked a destination explicitly; the selection
// convenience preselect then stops overriding it.
@property (nonatomic, assign) BOOL destinationChosenByUser;
@property (nonatomic, assign) BOOL operationRunning;
@end

// A plain display field that also accepts file drops (Filer images).  The
// drop is forwarded to a block so the controller can resolve it to a restore
// source without subclassing the whole pane.
@interface DUFileDropTextField : NSTextField
@property (nonatomic, copy) void (^dropHandler)(NSArray<NSURL *> *urls);
@end

@implementation DUFileDropTextField

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info
{
    (void)info;
    return NSDragOperationCopy;
}

- (BOOL)prepareForDragOperation:(id<NSDraggingInfo>)info
{
    (void)info;
    return YES;
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)info
{
    NSPasteboard *pb = [info draggingPasteboard];
    NSArray *entries = [pb propertyListForType:NSFilenamesPboardType];
    if (entries == nil) {
        entries = [pb propertyListForType:NSURLPboardType];
    }
    NSMutableArray<NSURL *> *urls = [NSMutableArray array];
    for (id entry in entries) {
        NSURL *url = nil;
        if ([entry isKindOfClass:[NSString class]]) {
            url = [NSURL fileURLWithPath:entry];
        } else if ([entry isKindOfClass:[NSURL class]]) {
            url = entry;
        }
        if (url != nil && [url isFileURL]) {
            [urls addObject:url];
        }
    }
    if (urls.count > 0 && self.dropHandler != nil) {
        self.dropHandler(urls);
    }
    return urls.count > 0;
}

@end

@implementation DURestoreViewController

- (instancetype)initWithStorageManager:(DUStorageManager *)manager
                               logView:(DUOperationLogView *)logView
{
    NSParameterAssert(manager != nil);
    NSParameterAssert(logView != nil);
    self = [super init];
    if (self == nil) {
        return nil;
    }
    _storageManager = manager;
    _logView = logView;

    CGFloat width = 400.0;
    // DUPaneView re-runs the layout whenever the tab view resizes us.
    DUPaneView *pane = [[DUPaneView alloc]
        initWithFrame:NSMakeRect(0, 0, width, 200)];
    pane.layoutOwner = self;
    pane.layoutSelector = @selector(relayout);
    _view = pane;
    _view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;

    _sourceLabel = [self label:NSLocalizedString(@"Source:", nil)];
    DUFileDropTextField *sourceField = [[DUFileDropTextField alloc] init];
    [self setUpChoiceField:sourceField
               placeholder:NSLocalizedString(
                   @"Drag a disk image here or click Choose...", nil)];
    // Let image files be dropped straight onto the Source field, mirroring
    // the "Image File..." route in the chooser.
    [sourceField
        registerForDraggedTypes:@[ NSFilenamesPboardType, NSURLPboardType ]];
    __weak typeof(self) weakSelf = self;
    sourceField.dropHandler = ^(NSArray<NSURL *> *urls) {
        [weakSelf sourceDroppedFileAtURL:urls.firstObject];
    };
    _sourceField = sourceField;
    _sourceChooseButton = [self button:NSLocalizedString(@"Choose...", nil)
                                 action:@selector(chooseSource:)];

    _destinationLabel = [self label:NSLocalizedString(@"Destination:", nil)];
    _destinationField = [[NSTextField alloc] init];
    [self setUpChoiceField:_destinationField
               placeholder:NSLocalizedString(
                   @"Click Choose... to pick a disk", nil)];
    _destinationChooseButton =
        [self button:NSLocalizedString(@"Choose...", nil)
              action:@selector(chooseDestination:)];

    _eraseDestinationCheck = [[NSButton alloc] initWithFrame:NSZeroRect];
    _eraseDestinationCheck.buttonType = NSSwitchButton;
    _eraseDestinationCheck.title =
        NSLocalizedString(@"Erase destination", nil);
    _eraseDestinationCheck.font = METRICS_FONT_SYSTEM_REGULAR_13;
    [_eraseDestinationCheck sizeToFit];

    _skipChecksumCheck = [[NSButton alloc] initWithFrame:NSZeroRect];
    _skipChecksumCheck.buttonType = NSSwitchButton;
    _skipChecksumCheck.title = NSLocalizedString(@"Skip checksum", nil);
    _skipChecksumCheck.font = METRICS_FONT_SYSTEM_REGULAR_13;
    [_skipChecksumCheck sizeToFit];

    _restoreButton = [self button:NSLocalizedString(@"Restore", nil)
                           action:@selector(restoreClicked:)];
    _restoreButton.keyEquivalent = @"\r";

    for (NSView *subview in @[ _sourceLabel, _sourceField,
                               _sourceChooseButton,
                               _destinationLabel, _destinationField,
                               _destinationChooseButton,
                               _eraseDestinationCheck,
                               _skipChecksumCheck,
                               _restoreButton ]) {
        [_view addSubview:subview];
    }

    /* BOTH notifications: DUOperation posts DidFail (a different name) for
     * every failure, and this controller observed only DidFinish. A failed
     * restore therefore left operationRunning = YES, the Restore button
     * disabled for good, and nothing in the log - the user could not retry
     * until some other operation happened to finish. */
    [[NSNotificationCenter defaultCenter]
        addObserver:self
           selector:@selector(operationDidFinish:)
               name:DUOperationDidFinishNotification
             object:nil];
    [[NSNotificationCenter defaultCenter]
        addObserver:self
           selector:@selector(operationDidFinish:)
               name:DUOperationDidFailNotification
             object:nil];

    [self layoutForWidth:NSWidth(_view.frame) height:NSHeight(_view.frame)];
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - Construction helpers

- (NSTextField *)label:(NSString *)text
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:NSZeroRect];
    label.editable = NO;
    label.bezeled = NO;
    label.drawsBackground = NO;
    label.stringValue = text;
    label.font = METRICS_FONT_SYSTEM_REGULAR_13;
    [label sizeToFit];
    return label;
}

/* Source and Destination look like the Name field on the Erase tab, but
   only Choose... or a drop fills them in; the gray placeholder says how. */
- (void)setUpChoiceField:(NSTextField *)field placeholder:(NSString *)text
{
    field.editable = NO;
    field.selectable = NO;
    field.bezeled = YES;
    field.drawsBackground = YES;
    [[field cell] setPlaceholderString:text];
}

- (NSButton *)button:(NSString *)title action:(SEL)action
{
    NSButton *button = [[NSButton alloc] initWithFrame:NSZeroRect];
    button.title = title;
    button.bezelStyle = NSRoundedBezelStyle;
    button.font = METRICS_FONT_SYSTEM_REGULAR_13;
    [button sizeToFit];
    {
        NSRect frame = button.frame;
        frame.size.width = MAX(METRICS_BUTTON_MIN_WIDTH, NSWidth(frame));
        frame.size.height = METRICS_BUTTON_HEIGHT;
        button.frame = frame;
    }
    [button setTarget:self];
    [button setAction:action];
    return button;
}

// The form starts at the top of the pane with its labels right-aligned
// before the fields; the options follow under the fields and Restore is
// the default button in the lower right corner.
- (void)layoutForWidth:(CGFloat)width height:(CGFloat)height
{
    CGFloat side = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat bottom = METRICS_CONTENT_BOTTOM_MARGIN;
    CGFloat chooseWidth = NSWidth(_sourceChooseButton.frame);
    CGFloat chooseX = width - side - chooseWidth;
    CGFloat fieldX = side +
        DUWidestLabelWidth(@[ _sourceLabel, _destinationLabel ]) +
        METRICS_SPACE_8;
    CGFloat fieldWidth = chooseX - METRICS_SPACE_8 - fieldX;
    // The Choose... buttons are centered on their field's row.
    CGFloat buttonOffset =
        (METRICS_TEXT_INPUT_FIELD_HEIGHT - METRICS_BUTTON_HEIGHT) / 2.0;

    CGFloat sourceY = height - METRICS_CONTENT_TOP_MARGIN -
        METRICS_TEXT_INPUT_FIELD_HEIGHT;
    _sourceField.frame = NSMakeRect(fieldX, sourceY, fieldWidth,
                                    METRICS_TEXT_INPUT_FIELD_HEIGHT);
    [_sourceChooseButton setFrameOrigin:
        NSMakePoint(chooseX, sourceY + buttonOffset)];
    DUPlaceLabelBeforeControl(_sourceLabel, _sourceField);

    CGFloat destinationY = sourceY - METRICS_SPACE_12 -
        METRICS_TEXT_INPUT_FIELD_HEIGHT;
    _destinationField.frame = NSMakeRect(fieldX, destinationY, fieldWidth,
                                         METRICS_TEXT_INPUT_FIELD_HEIGHT);
    [_destinationChooseButton setFrameOrigin:
        NSMakePoint(chooseX, destinationY + buttonOffset)];
    DUPlaceLabelBeforeControl(_destinationLabel, _destinationField);

    // Checkboxes stacked 20px baseline-to-baseline (HIG checkbox line
    // spacing), lined up with the fields they qualify.
    CGFloat eraseY = destinationY - METRICS_SPACE_16 -
        NSHeight(_eraseDestinationCheck.frame);
    [_eraseDestinationCheck setFrameOrigin:NSMakePoint(fieldX, eraseY)];
    [_skipChecksumCheck setFrameOrigin:
        NSMakePoint(fieldX, eraseY - METRICS_RADIO_BUTTON_LINE_SPACING)];

    [_restoreButton setFrameOrigin:
        NSMakePoint(width - side - NSWidth(_restoreButton.frame), bottom)];
}

#pragma mark - Selection state

- (void)refreshForObject:(DUStorageObject *)object
            capabilities:(DUStorageCapabilities *)capabilities
{
    self.currentObject = object;
    // A pool can only take a copy of a ZFS volume.
    BOOL offerable = [self canOffer:object asDestination:YES];
    // Preselect the current selection as a convenience while the user has
    // not picked a destination explicitly; both roles remain
    // user-changeable afterwards.
    if (object != nil && offerable && !self.destinationChosenByUser &&
        (object.capabilities.canErase ||
         [object isKindOfClass:[DUZFSPool class]])) {
        self.resolvedDestination = object;
        _destinationField.stringValue = object.displayName ?: @"";
    } else if (!self.destinationChosenByUser) {
        // A destination left over from an earlier selection would be
        // overwritten although the user is looking at something else.
        self.resolvedDestination = nil;
        _destinationField.stringValue = @"";
    }
    [self updateEnabledStates:capabilities];
}

- (void)setSourceObject:(DUStorageObject *)object
{
    if (object == nil) {
        return;
    }
    self.resolvedSource = object;
    _sourceField.stringValue = object.displayName ?: @"";
    [self updateEnabledStates:nil];
}

- (void)setControlsEnabled:(BOOL)enabled
{
    self.operationRunning = !enabled;
    [self updateEnabledStates:nil];
}

- (void)updateEnabledStates:(DUStorageCapabilities *)capabilities
{
    // The sidebar-selection capabilities are irrelevant here (they used to
    // grey the button whenever a partition without canRestore was merely
    // highlighted); what matters is the chosen pair: the source must be
    // restorable and the two roles must differ by identity.
    (void)capabilities;
    BOOL hasBoth = self.resolvedSource != nil &&
        self.resolvedDestination != nil;
    BOOL distinct = hasBoth &&
        ![self.resolvedSource.identifier
             isEqualToString:self.resolvedDestination.identifier];
    BOOL restorable = self.resolvedSource == nil ||
        self.resolvedSource.capabilities.canRestore;
    _restoreButton.enabled = !self.operationRunning && hasBoth && distinct &&
        restorable;
    [self updateRestoreTitle];
}

// A pool is not overwritten, so the button says what happens instead.
- (void)updateRestoreTitle
{
    NSString *title =
        [self.resolvedDestination isKindOfClass:[DUZFSPool class]]
            ? NSLocalizedString(@"Restore as New Volume", nil)
            : NSLocalizedString(@"Restore", nil);
    if ([title isEqualToString:_restoreButton.title]) {
        return;
    }
    _restoreButton.title = title;
    [_restoreButton sizeToFit];
    NSRect frame = _restoreButton.frame;
    frame.size.width = MAX(METRICS_BUTTON_MIN_WIDTH, NSWidth(frame));
    frame.size.height = METRICS_BUTTON_HEIGHT;
    _restoreButton.frame = frame;
    [self relayout];
    [self.view setNeedsDisplay:YES];
}

// Ejected pools and locked volumes cannot be read or written; a pool is only
// a destination, and only for a ZFS volume.
- (BOOL)canOffer:(DUStorageObject *)object asDestination:(BOOL)forDestination
{
    if ([object isKindOfClass:[DUZFSPool class]]) {
        return forDestination && ((DUZFSPool *)object).imported &&
            [self.resolvedSource isKindOfClass:[DUZFSVolume class]];
    }
    if ([object isKindOfClass:[DUZFSVolume class]]) {
        return !((DUZFSVolume *)object).locked;
    }
    if ([object isKindOfClass:[DUDiskImage class]] ||
        [object isKindOfClass:[DUStorageVolume class]]) {
        return YES;
    }
    if ([object isKindOfClass:[DUStorageDevice class]]) {
        DUStorageDevice *device = (DUStorageDevice *)object;
        return !device.optical && device.capacityBytes > 0;
    }
    return forDestination && [object isKindOfClass:[DUPartition class]];
}

// ZFS copies volumes with their snapshots, which only another pool can take.
- (NSString *)problemWithSource:(DUStorageObject *)source
                    destination:(DUStorageObject *)destination
{
    BOOL fromZFS = [source isKindOfClass:[DUZFSVolume class]];
    BOOL toZFS = [destination isKindOfClass:[DUZFSVolume class]] ||
        [destination isKindOfClass:[DUZFSPool class]];
    if (fromZFS && !toZFS) {
        return NSLocalizedString(@"A ZFS volume can only be restored to a "
                                 @"ZFS volume or a pool.", nil);
    }
    if (!fromZFS && toZFS) {
        return NSLocalizedString(@"Only a ZFS volume can be restored to a "
                                 @"ZFS volume or a pool.", nil);
    }
    return nil;
}

// The object as the latest rescan knows it. A saved one may by now stand for
// another disk at the same device node, so what has gone is not used; a
// transient image file is not in the model at all.
- (DUStorageObject *)currentVersionOf:(DUStorageObject *)object
{
    if ([object isKindOfClass:[DUDiskImage class]] &&
        [object.identifier isEqualToString:object.backendPath]) {
        return object;
    }
    return [self.storageManager objectForIdentifier:object.identifier];
}

- (void)relayout
{
    [self layoutForWidth:NSWidth(self.view.frame)
                  height:NSHeight(self.view.frame)];
}

#pragma mark - Choosers

// Device/image picker listing everything from the current snapshot that
// could serve as source (images, volumes) or destination (writable).
- (DUStorageObject *)pickObject:(BOOL)forDestination
{
    NSMutableArray<DUStorageObject *> *candidates = [NSMutableArray array];
    for (DUStorageObject *root in self.storageManager.currentObjects) {
        for (DUStorageObject *object in [root flattenObjects]) {
            if ([self canOffer:object asDestination:forDestination]) {
                [candidates addObject:object];
            }
        }
    }

    NSPopUpButton *picker =
        [[NSPopUpButton alloc] initWithFrame:NSMakeRect(20, 50, 360, 26)];
    for (DUStorageObject *candidate in candidates) {
        NSString *title = candidate.displayName ?: @"";
        if ([candidate isKindOfClass:[DUZFSPool class]]) {
            title = [NSString stringWithFormat:
                NSLocalizedString(@"New volume in \"%@\"", nil), title];
        } else if (candidate.backendPath.length > 0) {
            title = [NSString stringWithFormat:@"%@ (%@)", title,
                                               candidate.backendPath];
        }
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title
                                                      action:nil
                                               keyEquivalent:@""];
        item.representedObject = candidate.identifier;
        [picker.menu addItem:item];
    }
    if (picker.itemArray.count == 0 && forDestination) {
        // No writable destination exists. Source mode continues so the
        // "Image File..." route stays available on bare systems.
        return nil;
    }

    // Plain modal panel: GNUstep NSAlert lacks accessory views.
    NSPanel *panel = [[NSPanel alloc]
        initWithContentRect:NSMakeRect(0, 0, 460, 110)
                      styleMask:NSTitledWindowMask
                        backing:NSBackingStoreBuffered
                          defer:NO];
    panel.title = forDestination
        ? NSLocalizedString(@"Choose Restore Destination", nil)
        : NSLocalizedString(@"Choose Restore Source", nil);
    CGFloat panelWidth = NSWidth(panel.frame);
    NSView *content = panel.contentView;
    picker.frame =
        NSMakeRect(METRICS_CONTENT_SIDE_MARGIN,
                   METRICS_CONTENT_BOTTOM_MARGIN +
                       METRICS_BUTTON_HEIGHT + METRICS_SPACE_16,
                   panelWidth - 2 * METRICS_CONTENT_SIDE_MARGIN, 26);
    [content addSubview:picker];
    NSButton *selectButton = [[NSButton alloc]
        initWithFrame:NSMakeRect(panelWidth - METRICS_CONTENT_SIDE_MARGIN -
                                     100,
                                 METRICS_CONTENT_BOTTOM_MARGIN, 100,
                                 METRICS_BUTTON_HEIGHT)];
    selectButton.title = NSLocalizedString(@"Select", nil);
    selectButton.bezelStyle = NSRoundedBezelStyle;
    selectButton.keyEquivalent = @"\r";
    [content addSubview:selectButton];
    NSButton *cancelButton = [[NSButton alloc]
        initWithFrame:NSMakeRect(panelWidth - METRICS_CONTENT_SIDE_MARGIN -
                                     100 -
                                     METRICS_BUTTON_HORIZ_INTERSPACE -
                                     100,
                                 METRICS_CONTENT_BOTTOM_MARGIN, 100,
                                 METRICS_BUTTON_HEIGHT)];
    cancelButton.title = NSLocalizedString(@"Cancel", nil);
    cancelButton.bezelStyle = NSRoundedBezelStyle;
    [content addSubview:cancelButton];

    // Source mode gains a direct route to arbitrary image files; the
    // destination must remain a model object with a device node.
    NSButton *imageFileButton = nil;
    if (!forDestination) {
        imageFileButton = [[NSButton alloc]
            initWithFrame:NSMakeRect(METRICS_CONTENT_SIDE_MARGIN,
                                     METRICS_CONTENT_BOTTOM_MARGIN, 120,
                                     METRICS_BUTTON_HEIGHT)];
        [imageFileButton setTitle:NSLocalizedString(@"Image File...", nil)];
        imageFileButton.bezelStyle = NSRoundedBezelStyle;
        [imageFileButton sizeToFit];
        [content addSubview:imageFileButton];
    }

    ModalPickerContext context;
    context.picker = picker;
    context.done = NO;
    context.filePath = nil;
    objc_setAssociatedObject(selectButton, "duCtx",
                             [NSValue valueWithPointer:&context],
                             OBJC_ASSOCIATION_RETAIN);
    objc_setAssociatedObject(cancelButton, "duCtx",
                             [NSValue valueWithPointer:&context],
                             OBJC_ASSOCIATION_RETAIN);
    if (imageFileButton != nil) {
        objc_setAssociatedObject(imageFileButton, "duCtx",
                                 [NSValue valueWithPointer:&context],
                                 OBJC_ASSOCIATION_RETAIN);
        [imageFileButton setTarget:self];
        [imageFileButton setAction:@selector(pickerImageFileClicked:)];
    }
    [selectButton setTarget:self];
    [selectButton setAction:@selector(pickerSelected:)];
    [cancelButton setTarget:self];
    [cancelButton setAction:@selector(pickerCancelled:)];

    [panel center];
    [NSApp runModalForWindow:panel];
    [panel orderOut:nil];

    if (!context.done) {
        return nil;
    }
    if (context.filePath.length > 0) {
        return [self transientImageForPath:context.filePath];
    }
    NSString *identifier = picker.selectedItem.representedObject;
    return [self.storageManager objectForIdentifier:identifier];
}

// Wraps an arbitrary image file as a restore-capable source. The object is
// transient (never part of the model snapshot); the backend only needs its
// backendPath to stream bytes from.
- (DUDiskImage *)transientImageForPath:(NSString *)path
{
    NSDictionary *attributes =
        [[NSFileManager defaultManager] attributesOfItemAtPath:path
                                                          error:NULL];
    if (attributes == nil) {
        return nil;
    }

    DUDiskImage *image =
        [[DUDiskImage alloc] initWithIdentifier:path];
    image.displayName = path.lastPathComponent;
    image.path = path;
    image.backendPath = path;
    image.sizeBytes = attributes.fileSize;
    image.readOnly = YES;

    DUStorageCapabilities *capabilities =
        [DUStorageCapabilities capabilitiesWithAll:NO];
    capabilities.canRestore = YES;
    image.capabilities = capabilities;
    return image;
}

- (void)chooseSource:(id)sender
{
    (void)sender;
    DUStorageObject *picked = [self pickObject:NO];
    if (picked == nil) {
        return;
    }
    self.resolvedSource = picked;
    _sourceField.stringValue = picked.displayName ?: @"";
    [self updateEnabledStates:nil];
}

- (void)chooseDestination:(id)sender
{
    (void)sender;
    DUStorageObject *picked = [self pickObject:YES];
    if (picked == nil) {
        return;
    }
    self.resolvedDestination = picked;
    self.destinationChosenByUser = YES;
    _destinationField.stringValue = picked.displayName ?: @"";
    [self updateEnabledStates:nil];
}

// Dropped file onto the Source field: wrap it as a transient restore-capable
// image, exactly like the chooser's "Image File..." route.
- (void)sourceDroppedFileAtURL:(NSURL *)url
{
    if (url == nil) {
        return;
    }
    DUDiskImage *image = [self transientImageForPath:[url path]];
    if (image == nil) {
        return;
    }
    [self setSourceObject:image];
}

// Shared state for the modal picker panel buttons.
typedef struct {
    NSPopUpButton *picker;
    BOOL done;
    // Set by the "Image File..." button: a file path outside the model.
    NSString *filePath;
} ModalPickerContext;

- (void)pickerSelected:(id)sender
{
    (void)sender;
    NSValue *boxed = objc_getAssociatedObject(sender, "duCtx");
    if (boxed != nil) {
        ModalPickerContext *context = (ModalPickerContext *)boxed.pointerValue;
        context->done = YES;
    }
    [NSApp stopModal];
}

- (void)pickerCancelled:(id)sender
{
    (void)sender;
    NSValue *boxed = objc_getAssociatedObject(sender, "duCtx");
    if (boxed != nil) {
        ModalPickerContext *context = (ModalPickerContext *)boxed.pointerValue;
        context->done = NO;
    }
    [NSApp stopModal];
}

// Source mode only: pick an arbitrary image file from disk instead of an
// object from the model snapshot. The path rides out of the modal session
// in the context; pickObject wraps it in a transient DUDiskImage.
- (void)pickerImageFileClicked:(id)sender
{
    (void)sender;
    NSValue *boxed = objc_getAssociatedObject(sender, "duCtx");
    if (boxed == nil) {
        return;
    }
    ModalPickerContext *context = (ModalPickerContext *)boxed.pointerValue;

    NSOpenPanel *openPanel = [NSOpenPanel openPanel];
    openPanel.canChooseFiles = YES;
    openPanel.canChooseDirectories = NO;
    openPanel.allowsMultipleSelection = NO;
    // No type filter: image files come with every extension there is
    // (.img, .iso, .dmg, .gz, ...) and rejecting one would be wrong.
    openPanel.directoryURL =
        [NSURL fileURLWithPath:[@"~/Documents"
            stringByExpandingTildeInPath]];
    if ([openPanel runModal] != NSOKButton) {
        return;
    }
    context->filePath = openPanel.URL.path;
    context->done = YES;
    [NSApp stopModal];
}

#pragma mark - Action

- (void)restoreClicked:(id)sender
{
    (void)sender;
    if (self.resolvedSource == nil || self.resolvedDestination == nil ||
        self.operationRunning) {
        return;
    }
    DUStorageObject *source = [self currentVersionOf:self.resolvedSource];
    DUStorageObject *destination =
        [self currentVersionOf:self.resolvedDestination];
    if (source == nil || destination == nil) {
        NSRunAlertPanel(NSLocalizedString(@"Restore", nil), @"%@",
                        NSLocalizedString(@"OK", nil), nil, nil,
                        NSLocalizedString(@"The source or destination is no "
                                          @"longer there. Choose it again.",
                                          nil));
        return;
    }
    self.resolvedSource = source;
    self.resolvedDestination = destination;
    NSString *problem =
        [self problemWithSource:source destination:destination];
    if (problem == nil && ![self canOffer:destination asDestination:YES]) {
        problem = NSLocalizedString(@"The destination cannot be written to "
                                    @"now.", nil);
    }
    if (problem != nil) {
        NSRunAlertPanel(NSLocalizedString(@"Restore", nil), @"%@",
                        NSLocalizedString(@"OK", nil), nil, nil, problem);
        return;
    }
    // An ejected disk on either side is started first, one at a time, so
    // the size checks and the confirmation see the real disk.
    BOOL sourceAsleep = [self.storageManager objectNeedsWake:source];
    if (sourceAsleep || [self.storageManager objectNeedsWake:destination]) {
        [self.logView appendLine:NSLocalizedString(@"Starting the disk...", nil)];
        [self.storageManager wakeObject:sourceAsleep ? source : destination
                             completion:^(DUStorageObject *fresh,
                                          NSError *error) {
            if (fresh == nil) {
                [self.logView appendLine:error.localizedDescription ?: @""];
                return;
            }
            if (sourceAsleep) {
                self.resolvedSource = fresh;
            } else {
                self.resolvedDestination = fresh;
            }
            [self restoreClicked:sender];
        }];
        return;
    }

    if ([[NSUserDefaults standardUserDefaults]
            boolForKey:kDefaultsConfirmDestructive]) {
        NSString *message = [NSString stringWithFormat:
            NSLocalizedString(
                @"Restoring will overwrite all data on \"%@\". Continue?",
                nil),
            destination.displayName ?: @""];
        if ([destination isKindOfClass:[DUZFSPool class]]) {
            message = [NSString stringWithFormat:
                NSLocalizedString(@"A new volume with the contents of \"%@\" "
                                  @"will be made in the pool \"%@\". "
                                  @"Continue?", nil),
                source.displayName ?: @"", destination.displayName ?: @""];
        }
        NSInteger choice = NSRunAlertPanel(
            NSLocalizedString(@"Restore", nil),
            @"%@",
            NSLocalizedString(@"Cancel", nil),
            NSLocalizedString(@"Restore", nil),
            nil, message);
        if (choice != NSAlertAlternateReturn) {
            return;
        }
    }

    NSDictionary *options = @{
        @"eraseDestination" :
            @(_eraseDestinationCheck.state == NSOnState),
        @"skipChecksum" : @(_skipChecksumCheck.state == NSOnState),
    };

    NSError *error = nil;
    [self.logView clear];
    [self.logView appendLine:[NSString stringWithFormat:
        NSLocalizedString(@"Restoring %@ to %@...", nil),
        source.displayName ?: @"",
        destination.displayName ?: @""]];
    self.operationRunning = YES;
    [self updateEnabledStates:nil];

    id<DUStorageBackend> backend = self.storageManager.backend;
    DURestoreOperation *operation =
        [[DURestoreOperation alloc] initWithBackend:backend
                                             source:source
                                        destination:destination
                                            options:options];
    if (![self.storageManager.operationManager startOperation:operation
                                                        error:&error]) {
        self.operationRunning = NO;
        [self updateEnabledStates:nil];
        [self.logView appendLine:error.localizedDescription ?: @""];
    }
}

- (void)operationDidFinish:(NSNotification *)note
{
    DUOperation *operation = note.userInfo[kDUUserInfoOperationKey];
    if (![operation isKindOfClass:[DURestoreOperation class]]) {
        return;
    }
    DURestoreOperation *restoreOperation =
        (DURestoreOperation *)operation;
    // By identifier: a rescan during the restore replaces the instance.
    if ([restoreOperation.source.identifier
            isEqualToString:self.resolvedSource.identifier]) {
        [self operationFinished:note.userInfo[kDUUserInfoErrorKey]];
    }
}

- (void)operationFinished:(NSError *)error
{
    __strong typeof(self) strongSelf = self;
    if (strongSelf == nil) {
        return;
    }
    strongSelf.operationRunning = NO;
    [strongSelf updateEnabledStates:nil];
    if (error == nil) {
        [strongSelf.logView appendLine:NSLocalizedString(
                                            @"Restore completed successfully.", nil)];
    } else {
        [strongSelf.logView appendLine:NSLocalizedString(
                                            @"Restore failed.", nil)];
        [strongSelf.logView appendLine:error.localizedDescription ?: @""];
        NSString *detail = DUErrorBackendDetail(error);
        if (detail.length > 0) {
            [strongSelf.logView appendLine:detail];
        }
    }
}

@end
