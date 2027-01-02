/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUEraseViewController.h"

#import <objc/runtime.h>

#import "AppearanceMetrics.h"
#import "DUErrors.h"
#import "DUOperation.h"
#import "DUOperationLogView.h"
#import "DUPaneView.h"
#import "DUOperationManager.h"
#import "DUEraseOperation.h"
#import "DUParsing.h"
#import "DUStorageBackend.h"
#import "DUStorageCapabilities.h"
#import "DUStorageManager.h"
#import "DUStorageObject.h"
#import "DUNotifications.h"
#import "DUFATFormat.h"
#import "DUPartition.h"
#import "DUStorageVolume.h"
#import "DUStorageDevice.h"
#import "DUPartitionTableParser.h"
#import "DUPasswordPanel.h"
#import "DUZFSAction.h"
#import "DUZFSPool.h"
#import "DUZFSVolume.h"

static NSString * const kDefaultsConfirmDestructive =
    @"DUConfirmDestructiveOperations";

@interface DUEraseViewController ()
@property (nonatomic, strong) DUStorageManager *storageManager;
@property (nonatomic, strong) DUOperationLogView *logView;
@property (nonatomic, strong, readwrite) NSView *view;

@property (nonatomic, strong) NSTextField *nameLabel;
@property (nonatomic, strong) NSTextField *nameField;
@property (nonatomic, strong) NSTextField *formatLabel;
@property (nonatomic, strong) NSPopUpButton *formatPopup;
@property (nonatomic, strong) NSButton *securityOptionsButton;
@property (nonatomic, strong) NSButton *eraseButton;

@property (nonatomic, weak) DUStorageObject *currentObject;
// Every rescan replaces the model objects, so the weak reference above goes
// nil while the user still looks at the same disk; the identifier tells a
// refresh of that disk apart from a selection of another one.
@property (nonatomic, copy) NSString *currentIdentifier;
// The name this pane filled in itself; anything else in the field was typed
// by the user and must survive a refresh.
@property (nonatomic, copy) NSString *prefilledName;
// The label the selection has now, before the chosen format has its say.
@property (nonatomic, copy) NSString *currentLabel;
@property (nonatomic, copy) NSString *selectedSecurityMethod;
@property (nonatomic, assign) BOOL operationRunning;
@property (nonatomic, strong) NSArray<NSButton *> *pendingSecurityRadios;
@end

@implementation DUEraseViewController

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

    // DUPaneView re-runs the layout whenever the tab view resizes us.
    CGFloat width = 400.0;
    DUPaneView *pane = [[DUPaneView alloc]
        initWithFrame:NSMakeRect(0, 0, width, 180)];
    pane.layoutOwner = self;
    pane.layoutSelector = @selector(relayout);
    _view = pane;
    _view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;

    _nameLabel = [self label:NSLocalizedString(@"Name:", nil)];
    _nameField = [[NSTextField alloc] initWithFrame:
        NSMakeRect(0, 0, width - 2 * METRICS_CONTENT_SIDE_MARGIN - 90,
                   METRICS_TEXT_INPUT_FIELD_HEIGHT)];

    _formatLabel = [self label:NSLocalizedString(@"Format:", nil)];
    _formatPopup = [[NSPopUpButton alloc] initWithFrame:
        NSMakeRect(0, 0, width - 2 * METRICS_CONTENT_SIDE_MARGIN - 90, METRICS_BUTTON_HEIGHT)];
    [_formatPopup setTarget:self];
    [_formatPopup setAction:@selector(formatChanged:)];

    _securityOptionsButton = [[NSButton alloc] initWithFrame:NSZeroRect];
    _securityOptionsButton.title =
        NSLocalizedString(@"Security Options...", nil);
    _securityOptionsButton.bezelStyle = NSRoundedBezelStyle;
    _securityOptionsButton.font = METRICS_FONT_SYSTEM_REGULAR_13;
    [_securityOptionsButton sizeToFit];
    {
        NSRect frame = _securityOptionsButton.frame;
        frame.size.width = MAX(METRICS_BUTTON_MIN_WIDTH, NSWidth(frame));
        frame.size.height = METRICS_BUTTON_HEIGHT;
        _securityOptionsButton.frame = frame;
    }

    [_securityOptionsButton setTarget:self];
    [_securityOptionsButton setAction:@selector(showSecurityOptions:)];

    _eraseButton = [[NSButton alloc] initWithFrame:NSZeroRect];
    _eraseButton.title = NSLocalizedString(@"Erase", nil);
    _eraseButton.bezelStyle = NSRoundedBezelStyle;
    _eraseButton.font = METRICS_FONT_SYSTEM_REGULAR_13;
    [_eraseButton sizeToFit];
    {
        NSRect frame = _eraseButton.frame;
        frame.size.width = MAX(METRICS_BUTTON_MIN_WIDTH, NSWidth(frame));
        frame.size.height = METRICS_BUTTON_HEIGHT;
        _eraseButton.frame = frame;
    }

    [_eraseButton setTarget:self];
    [_eraseButton setAction:@selector(eraseClicked:)];
    _eraseButton.keyEquivalent = @"\r";

    for (NSView *subview in @[ _nameLabel, _nameField, _formatLabel,
                               _formatPopup, _securityOptionsButton,
                               _eraseButton ]) {
        [_view addSubview:subview];
    }
    [self layoutForWidth:NSWidth(_view.frame) height:NSHeight(_view.frame)];

    // Operation feedback reaches this pane through notifications; the
    // operation itself owns the worker thread.
    [[NSNotificationCenter defaultCenter]
        addObserver:self
           selector:@selector(operationDidUpdate:)
               name:DUOperationDidUpdateNotification
             object:nil];
    [[NSNotificationCenter defaultCenter]
        addObserver:self
           selector:@selector(operationDidFinish:)
               name:DUOperationDidFinishNotification
             object:nil];
    /* Same class of bug as the Restore tab: an erase that FAILS posts
     * DidFail, which this controller did not observe, so the Erase button
     * stayed disabled and the log never said why. */
    [[NSNotificationCenter defaultCenter]
        addObserver:self
           selector:@selector(operationDidFinish:)
               name:DUOperationDidFailNotification
             object:nil];
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

// First Aid and the others work on the same object, and their end must not be
// reported as an erase.
- (BOOL)isOwnOperation:(NSNotification *)note
{
    DUStorageObject *target = note.userInfo[kDUUserInfoObjectKey];
    // By identifier: a rescan during the erase replaces the instance.
    return [note.userInfo[kDUUserInfoOperationKey]
               isKindOfClass:[DUEraseOperation class]] && target != nil &&
        [target.identifier isEqualToString:self.currentIdentifier];
}

- (void)operationDidUpdate:(NSNotification *)note
{
    if ([self isOwnOperation:note]) {
        NSString *message = [note.userInfo[kDUUserInfoOperationKey] message];
        [self.logView appendLine:message ?: @""];
    }
}

- (void)operationDidFinish:(NSNotification *)note
{
    if ([self isOwnOperation:note]) {
        [self operationFinished:note.userInfo[kDUUserInfoErrorKey]];
    }
}

- (NSTextField *)label:(NSString *)text
{
    NSTextField *label =
        [[NSTextField alloc] initWithFrame:NSZeroRect];
    label.editable = NO;
    label.bezeled = NO;
    label.drawsBackground = NO;
    label.stringValue = text;
    label.font = METRICS_FONT_SYSTEM_REGULAR_13;
    [label sizeToFit];
    return label;
}

// The form starts at the top of the pane; the buttons sit on the bottom
// row, Erase as the default button in the lower right corner.
- (void)layoutForWidth:(CGFloat)width height:(CGFloat)height
{
    CGFloat side = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat bottom = METRICS_CONTENT_BOTTOM_MARGIN;
    CGFloat fieldX = side +
        DUWidestLabelWidth(@[ _nameLabel, _formatLabel ]) + METRICS_SPACE_8;
    CGFloat fieldWidth = width - side - fieldX;

    CGFloat nameY = height - METRICS_CONTENT_TOP_MARGIN -
        METRICS_TEXT_INPUT_FIELD_HEIGHT;
    _nameField.frame = NSMakeRect(fieldX, nameY, fieldWidth,
                                  METRICS_TEXT_INPUT_FIELD_HEIGHT);
    DUPlaceLabelBeforeControl(_nameLabel, _nameField);

    CGFloat formatY = nameY - METRICS_SPACE_12 - METRICS_BUTTON_HEIGHT;
    _formatPopup.frame = NSMakeRect(fieldX, formatY, fieldWidth,
                                    METRICS_BUTTON_HEIGHT);
    DUPlaceLabelBeforeControl(_formatLabel, _formatPopup);

    [_eraseButton setFrameOrigin:
        NSMakePoint(width - side - NSWidth(_eraseButton.frame), bottom)];
    [_securityOptionsButton setFrameOrigin:NSMakePoint(side, bottom)];
}

- (void)relayout
{
    [self layoutForWidth:NSWidth(self.view.frame)
                  height:NSHeight(self.view.frame)];
}

#pragma mark - Selection state

- (void)refreshForObject:(DUStorageObject *)object
            capabilities:(DUStorageCapabilities *)capabilities
{
    BOOL sameObject = object != nil &&
        [object.identifier isEqualToString:self.currentIdentifier];
    NSString *chosenFormat =
        sameObject ? _formatPopup.selectedItem.representedObject : nil;
    BOOL nameEdited = sameObject &&
        ![_nameField.stringValue isEqualToString:self.prefilledName ?: @""];

    self.currentObject = object;
    self.currentIdentifier = object.identifier;

    [_formatPopup removeAllItems];
    if (object != nil) {
        NSArray<NSDictionary *> *formats =
            [self.storageManager supportedFormatsForObject:object];
        // Unavailable filesystems stay visible but greyed out so the user
        // sees what this machine lacks the tools for; the menu must not
        // auto-enable them.
        _formatPopup.menu.autoenablesItems = NO;
        NSInteger firstEnabled = -1;
        unsigned long long targetBytes = 0;
        if ([object isKindOfClass:[DUStorageDevice class]]) {
            targetBytes = ((DUStorageDevice *)object).capacityBytes;
        } else if ([object isKindOfClass:[DUPartition class]]) {
            targetBytes = ((DUPartition *)object).sizeBytes;
        } else if ([object isKindOfClass:[DUStorageVolume class]]) {
            targetBytes = ((DUStorageVolume *)object).capacityBytes;
        }
        for (NSDictionary *format in formats) {
            NSMenuItem *item = [[NSMenuItem alloc]
                initWithTitle:format[kDUFormatDisplayNameKey]
                       action:nil
                keyEquivalent:@""];
            item.representedObject = format[kDUFormatIdentifierKey];
            // FAT16 is greyed out for a target it cannot hold, like a
            // filesystem whose tool is missing.
            item.enabled = [format[kDUFormatCanFormatKey] boolValue] &&
                [DUFATFormat descriptor:format allowsBytes:targetBytes];
            // As items the popup makes itself: without this the check mark is
            // drawn over the start of the title.
            item.onStateImage = nil;
            [_formatPopup.menu addItem:item];
            if ([item isEnabled] && firstEnabled < 0) {
                firstEnabled = (NSInteger)_formatPopup.itemArray.count - 1;
            }
        }
        // The default applies only when the user's choice is gone, e.g.
        // because the tool for that filesystem disappeared.
        // A choice made as "vfat" before FAT32 and FAT16 were told apart.
        chosenFormat = [DUFATFormat canonicalIdentifier:chosenFormat];
        // Erasing an encrypted volume must not silently give up encryption.
        if (chosenFormat == nil && [object isKindOfClass:[DUZFSVolume class]] &&
            ((DUZFSVolume *)object).encrypted) {
            chosenFormat = kDUZFSEncryptedFormat;
        }
        NSInteger chosen = chosenFormat != nil
            ? [_formatPopup indexOfItemWithRepresentedObject:chosenFormat]
            : -1;
        if (chosen >= 0 && [[_formatPopup itemAtIndex:chosen] isEnabled]) {
            [_formatPopup selectItemAtIndex:chosen];
        } else if (firstEnabled >= 0) {
            [_formatPopup selectItemAtIndex:firstEnabled];
        }

        self.currentLabel = [self labelOfObject:object];
        if (!nameEdited) {
            [self fillInName];
        }
    } else {
        self.currentLabel = @"";
        self.prefilledName = @"";
        _nameField.stringValue = @"";
    }

    _securityOptionsButton.enabled =
        self.storageManager.eraseSecurityOptions.count > 0 &&
        object != nil;
    [self updateEnabledStates:capabilities];
}

// Prefill with the volume's current name; users usually keep it. The rows
// of disks and partitions carry their size in the name, which is no part of
// it, and a whole disk's name describes the hardware, not a volume.
- (NSString *)labelOfObject:(DUStorageObject *)object
{
    NSString *untitled = NSLocalizedString(@"Untitled", nil);
    if (object.type == DUStorageObjectTypeDevice) {
        return untitled;
    }
    if (object.pool != nil) {
        return object.pool.poolName;
    }
    NSString *name = object.displayName ?: @"";
    if ([object isKindOfClass:[DUZFSVolume class]]) {
        return name;
    }
    unsigned long long bytes = 0;
    NSString *unlabeled = nil;
    if ([object isKindOfClass:[DUPartition class]]) {
        bytes = ((DUPartition *)object).sizeBytes;
        unlabeled = NSLocalizedString(@"Partition", @"partition without label");
    } else if ([object isKindOfClass:[DUStorageVolume class]]) {
        DUStorageVolume *volume = (DUStorageVolume *)object;
        bytes = volume.capacityBytes;
        NSString *type = volume.filesystemVariant ?: volume.filesystemType;
        unlabeled = type.length > 0
            ? [DUPartitionTableParser filesystemDisplayName:type] : nil;
    }
    NSString *size = [DUParsing humanReadableSizeFromBytes:bytes];
    NSString *suffix = [NSString stringWithFormat:@" (%@)", size];
    if (![name hasSuffix:suffix]) {
        return name;
    }
    NSString *bare =
        [name substringToIndex:name.length - suffix.length];
    NSString *unlabeledRow = [NSString stringWithFormat:
        NSLocalizedString(@"Partition (%@)", @"partition, size"), size];
    if ([name isEqualToString:unlabeledRow] ||
        [bare isEqualToString:unlabeled]) {
        return untitled;
    }
    return bare;
}

- (BOOL)isZFSFormatChosen
{
    NSString *format = _formatPopup.selectedItem.representedObject;
    return [format isEqualToString:kDUZFSFormat] ||
        [format isEqualToString:kDUZFSEncryptedFormat];
}

// A new pool is named like its volume, so its rules are the stricter ones.
- (NSString *)problemWithZFSName:(NSString *)name
{
    return [DUZFSAction problemWithName:name
        forPool:![self.currentObject isKindOfClass:[DUZFSVolume class]]];
}

- (void)fillInName
{
    NSString *name = self.currentLabel ?: @"";
    if ([self isZFSFormatChosen] && [self problemWithZFSName:name] != nil) {
        name = NSLocalizedString(@"Untitled", nil);
    }
    self.prefilledName = name;
    _nameField.stringValue = name;
}

- (void)setControlsEnabled:(BOOL)enabled
{
    self.operationRunning = !enabled;
    [self updateEnabledStates:nil];
}

- (void)updateEnabledStates:(DUStorageCapabilities *)capabilities
{
    BOOL hasFormat = _formatPopup.selectedItem != nil &&
        _formatPopup.selectedItem.representedObject != nil;
    // A format change or the end of an operation passes none: the selection's
    // own still count, or the button would come alive for an object that
    // cannot be erased.
    BOOL erasable = capabilities != nil
        ? capabilities.canErase : self.currentObject.capabilities.canErase;
    _eraseButton.enabled = self.currentObject != nil && !self.operationRunning &&
        hasFormat && erasable;
}

#pragma mark - Actions

- (void)formatChanged:(id)sender
{
    (void)sender;
    if (self.currentObject != nil &&
        [_nameField.stringValue isEqualToString:self.prefilledName ?: @""]) {
        [self fillInName];
    }
    [self updateEnabledStates:nil];
}

- (void)showSecurityOptions:(id)sender
{
    (void)sender;
    NSArray<NSDictionary *> *options =
        [self.storageManager eraseSecurityOptions];

    // Room for the radios, a group gap and the Done button, inside the
    // standard window margins
    CGFloat panelWidth = 320;
    CGFloat radiosHeight = options.count > 0
        ? (CGFloat)(options.count - 1) * METRICS_RADIO_BUTTON_LINE_SPACING +
              METRICS_RADIO_BUTTON_SIZE
        : 0;
    CGFloat panelHeight = METRICS_CONTENT_TOP_MARGIN + radiosHeight +
                          METRICS_SPACE_20 + METRICS_BUTTON_HEIGHT +
                          METRICS_CONTENT_BOTTOM_MARGIN;
    NSPanel *panel = [[NSPanel alloc]
        initWithContentRect:NSMakeRect(0, 0, panelWidth, panelHeight)
                  styleMask:NSTitledWindowMask
                    backing:NSBackingStoreBuffered
                      defer:NO];
    panel.title = NSLocalizedString(@"Erase Security Options", nil);

    NSView *content = panel.contentView;
    NSMutableArray<NSButton *> *radios = [NSMutableArray array];
    CGFloat y = NSHeight(content.frame) - METRICS_CONTENT_TOP_MARGIN -
                METRICS_RADIO_BUTTON_SIZE;
    for (NSDictionary *option in options) {
        NSString *method = option[kDUEraseSecurityMethodKey];
        NSButton *radio = [[NSButton alloc]
            initWithFrame:NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y,
                                     panelWidth -
                                         2 * METRICS_CONTENT_SIDE_MARGIN,
                                     METRICS_RADIO_BUTTON_SIZE)];
        radio.buttonType = NSRadioButton;
        radio.font = METRICS_FONT_SYSTEM_REGULAR_13;
        radio.title =
            [method isEqualToString:kDUEraseMethodZerosKey]
                ? NSLocalizedString(@"Overwrite with zeros", nil)
                : NSLocalizedString(@"Standard erase", nil);
        objc_setAssociatedObject(radio, "duMethod", method, OBJC_ASSOCIATION_COPY);
        if ([method isEqualToString:self.selectedSecurityMethod] ||
            (self.selectedSecurityMethod.length == 0 &&
             radios.count == 0)) {
            radio.state = NSOnState;
        }
        [radio setTarget:self];
        [radio setAction:@selector(securityRadioChosen:)];
        [content addSubview:radio];
        [radios addObject:radio];
        y -= METRICS_RADIO_BUTTON_LINE_SPACING;
    }

    NSButton *okButton = [[NSButton alloc] initWithFrame:NSZeroRect];
    okButton.title = NSLocalizedString(@"Done", nil);
    okButton.bezelStyle = NSRoundedBezelStyle;
    okButton.font = METRICS_FONT_SYSTEM_REGULAR_13;
    [okButton sizeToFit];
    // sizeToFit alone made it narrower and taller than a push button
    CGFloat okWidth = MAX(METRICS_BUTTON_MIN_WIDTH, NSWidth(okButton.frame));
    okButton.frame = NSMakeRect(
        panelWidth - METRICS_CONTENT_SIDE_MARGIN - okWidth,
        METRICS_CONTENT_BOTTOM_MARGIN, okWidth, METRICS_BUTTON_HEIGHT);
    okButton.keyEquivalent = @"\r";
    [okButton setTarget:self];
    [okButton setAction:@selector(securityDialogDone:)];
    [content addSubview:okButton];

    _pendingSecurityRadios = radios;
    NSApp = [NSApplication sharedApplication];
    [panel center];
    [NSApp runModalForWindow:panel];

    for (NSButton *radio in radios) {
        if (radio.state == NSOnState) {
            self.selectedSecurityMethod = objc_getAssociatedObject(radio, "duMethod");
            break;
        }
    }
    [panel orderOut:nil];
    _pendingSecurityRadios = nil;
}

// Radio buttons only exclude each other inside one NSMatrix; these sit
// loose in a view, so without this both stayed on and the first one always
// won, which made the zero overwrite impossible to choose.
- (void)securityRadioChosen:(id)sender
{
    for (NSButton *radio in _pendingSecurityRadios) {
        radio.state = radio == sender ? NSOnState : NSOffState;
    }
}

- (void)securityDialogDone:(id)sender
{
    (void)sender;
    [NSApp stopModal];
}

- (void)eraseClicked:(id)sender
{
    (void)sender;
    DUStorageObject *object = self.currentObject;
    NSString *formatIdentifier = _formatPopup.selectedItem.representedObject;
    if (object == nil || formatIdentifier == nil || self.operationRunning) {
        return;
    }
    // Started before the confirmation, so it names the disk as it really is.
    if ([self.storageManager objectNeedsWake:object]) {
        [self.logView appendLine:NSLocalizedString(@"Starting the disk...", nil)];
        BOOL wasUnchecked = [object isKindOfClass:[DUStorageDevice class]] &&
            ((DUStorageDevice *)object).mediumUnchecked;
        [self.storageManager wakeObject:object
                             completion:^(DUStorageObject *fresh,
                                          NSError *error) {
            if (fresh == nil) {
                [self.logView appendLine:error.localizedDescription ?: @""];
                return;
            }
            self.currentObject = fresh;
            // It looked empty when the user chose to erase it.
            if (wasUnchecked && fresh.children.count > 0) {
                NSRunAlertPanel(
                    NSLocalizedString(@"Erase", nil), @"%@",
                    NSLocalizedString(@"OK", nil), nil, nil,
                    NSLocalizedString(@"This disk is not empty, it was only "
                                      @"ejected. Its contents are shown now. "
                                      @"Nothing was erased.", nil));
                return;
            }
            [self eraseClicked:sender];
        }];
        return;
    }

    if ([self isZFSFormatChosen]) {
        NSString *problem = [self problemWithZFSName:_nameField.stringValue];
        if (problem != nil) {
            NSRunAlertPanel(NSLocalizedString(@"Erase", nil), @"%@",
                            NSLocalizedString(@"OK", nil), nil, nil, problem);
            return;
        }
    }

    // Destructive confirmation identifying exactly what will be destroyed
    // (SPEC section 14.4); Cancel is the default button.
    if ([[NSUserDefaults standardUserDefaults]
            boolForKey:kDefaultsConfirmDestructive]) {
        NSString *message = [NSString stringWithFormat:
            NSLocalizedString(
                @"Erasing \"%@\" will destroy all data on it. The volume "
                @"will be recreated as \"%@\" in %@ format. Continue?",
                nil),
            object.displayName ?: @"",
            _nameField.stringValue,
            _formatPopup.titleOfSelectedItem];
        if ([object isKindOfClass:[DUZFSVolume class]]) {
            message = [NSString stringWithFormat:NSLocalizedString(
                @"Erasing \"%@\" destroys all its data, including the volumes "
                @"inside it and all of its snapshots. Continue?", nil),
                object.displayName ?: @""];
        }
        NSInteger choice = NSRunAlertPanel(
            NSLocalizedString(@"Erase", nil),
            @"%@",
            NSLocalizedString(@"Cancel", nil),
            NSLocalizedString(@"Erase", nil),
            nil, message);
        if (choice != NSAlertAlternateReturn) {
            return;
        }
    }

    NSMutableDictionary *options = [NSMutableDictionary dictionary];
    options[@"name"] = _nameField.stringValue;
    options[kDUFormatIdentifierKey] = formatIdentifier;
    if (self.selectedSecurityMethod.length > 0) {
        options[kDUEraseSecurityMethodKey] = self.selectedSecurityMethod;
    }
    if ([formatIdentifier isEqualToString:kDUZFSEncryptedFormat]) {
        NSString *password =
            [DUPasswordPanel newPasswordForVolumeNamed:_nameField.stringValue];
        if (password == nil) {
            return;
        }
        options[kDUZFSPasswordKey] = password;
    }

    NSError *error = nil;
    [self.logView clear];
    [self.logView appendLine:[NSString stringWithFormat:
        NSLocalizedString(@"Erasing %@...", nil),
        object.displayName ?: @""]];
    self.operationRunning = YES;

    id<DUStorageBackend> backend = self.storageManager.backend;
    DUEraseOperation *operation =
        [[DUEraseOperation alloc] initWithBackend:backend
                                           object:object
                                          options:options];
    BOOL started =
        [self.storageManager.operationManager startOperation:operation
                                                       error:&error];
    if (!started) {
        self.operationRunning = NO;
        [self.logView appendLine:error.localizedDescription ?: @""];
        return;
    }
    [self updateEnabledStates:nil];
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
                                            @"Erase completed successfully.", nil)];
    } else if (error.code == DUErrorCancelled) {
        [strongSelf.logView appendLine:NSLocalizedString(@"Cancelled.", nil)];
    } else {
        [strongSelf.logView appendLine:NSLocalizedString(
                                            @"Erase failed.", nil)];
        [strongSelf.logView appendLine:error.localizedDescription ?: @""];
        NSString *detail = DUErrorBackendDetail(error);
        if (detail.length > 0) {
            [strongSelf.logView appendLine:detail];
            NSLog(@"Erase failed: %@ - %@", error.localizedDescription, detail);
        }
    }
}

@end
