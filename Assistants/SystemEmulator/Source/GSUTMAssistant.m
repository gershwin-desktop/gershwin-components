#import "GSUTMAssistant.h"
#import "GSUTMConfiguration.h"
#import "GSUTMMainWindowController.h"
#import "GSAssistantFramework.h"
#import <AppearanceMetrics.h>

@interface GSUTMAssistant () <GSAssistantWindowDelegate>
{
    GSUTMMainWindowController *_owner;
    GSUTMConfiguration *_config;
    BOOL _isEditing;
    /* Step 0 - Name */
    NSTextField *_nameField;
    NSTextField *_nameError;
    NSPopUpButton *_archPopup;
    GSAssistantStep *_nameStep;
    /* Step 1 - System */
    NSTextField *_memField;
    NSTextField *_memError;
    NSPopUpButton *_cpuPopup;
    NSPopUpButton *_targetPopup;
    GSAssistantStep *_sysStep;
    /* Step 0 - Images */
    NSTextField *_diskField;
    NSTextField *_cdField;
    NSTextField *_storageError;
    GSAssistantStep *_imagesStep;
    /* Step 2 - Storage */
    /* Step 3 - Devices */
    NSPopUpButton *_netPopup;
    NSButton *_netCheck;
    NSPopUpButton *_soundPopup;
    NSButton *_soundCheck;
    NSPopUpButton *_linuxDisplayPopup;
    GSAssistantStep *_devicesStep;
    /* Step 4 - Summary */
    NSArray *_summaryValues;
    GSAssistantStep *_summaryStep;
}
@end

@implementation GSUTMAssistant

- (instancetype)initWithOwner:(GSUTMMainWindowController *)owner
{
    self = [super init];
    if (self) {
        _owner = owner;
        _config = [[GSUTMConfiguration alloc] init];
    }
    return self;
}

- (void)editConfiguration:(GSUTMConfiguration *)config
{
    [_config release];
    _config = [config retain];
    _isEditing = YES;
    [self runNewVMAssistant];
}

- (void)runNewVMAssistant
{
    NSArray *steps = @[
        [self _imagesStep],
        [self _nameStep],
        [self _systemStep],
        [self _devicesStep],
        [self _summaryStep],
    ];

    GSAssistantWindow *assistant = [[GSAssistantWindow alloc]
        initWithLayoutStyle:GSAssistantLayoutStyleInstaller
                     title:_isEditing ? NSLocalizedString(@"Edit Configuration", nil) : NSLocalizedString(@"New Virtual Machine", nil)
                      icon:nil
                     steps:steps];
    assistant.delegate = self;
    assistant.showsSidebar = YES;
    assistant.showsStepIndicators = YES;
    assistant.allowsCancel = YES;
    // A secondary window: closing it must leave the application running
    assistant.terminatesApplicationOnClose = NO;
    [assistant showWindow:nil];
    /* The delegate is set after init, which is when the initial step was shown;
       re-show it so the preload callback fires. */
    [assistant showCurrentStep];
}

#pragma mark - Validation Helpers

- (void)_updateNameValidation
{
    NSString *name = [_nameField stringValue];
    BOOL valid = ([name length] > 0);
    if (valid) {
        [_nameError setStringValue:@""];
    } else {
        [_nameError setStringValue:NSLocalizedString(@"Enter a name for the virtual machine.", nil)];
    }
    _nameStep.canProceed = valid;
    [_nameStep.assistantWindow updateNavigationButtons];
}

- (void)_updateMemoryValidation
{
    NSInteger val = [_memField integerValue];
    BOOL valid = (val >= 64 && val <= 1048576);
    if (valid) {
        [_memError setStringValue:@""];
    } else {
        [_memError setStringValue:NSLocalizedString(@"Enter a size from 64 to 1048576 MB.", nil)];
    }
    _sysStep.canProceed = valid;
    [_sysStep.assistantWindow updateNavigationButtons];
}

- (void)_preloadFields
{
    if (_config.baseURL) [_config resolveDrivePathsWithBaseURL:_config.baseURL];
    if (_nameField) {
        [_nameField setStringValue:_config.name ?: NSLocalizedString(@"My VM", nil)];
    }
    if (_archPopup) {
        if ([_config.architecture isEqualToString:@"aarch64"])
            [_archPopup selectItemAtIndex:1];
    }
    if (_memField) [_memField setStringValue:[NSString stringWithFormat:@"%lu", (unsigned long)_config.memorySize]];
    if (_cpuPopup) {
        int cores = (int)_config.cpuCount;
        if (cores < 1) cores = 1;
        if (cores > 16) cores = 16;
        [_cpuPopup selectItemAtIndex:cores - 1];
    }
    if (_targetPopup) {
        if ([_config.target isEqualToString:@"pc"]) [_targetPopup selectItemAtIndex:1];
        else if ([_config.target isEqualToString:@"virt"]) [_targetPopup selectItemAtIndex:2];
    }
    if (_diskField) [_diskField setStringValue:_config.diskImagePath ?: @""];
    if (_cdField) [_cdField setStringValue:_config.cdromImagePath ?: @""];
    if (_netPopup) {
        NSString *card = _config.networkCard;
        NSArray *items = @[@"rtl8139", @"e1000", @"virtio-net-pci", @"ne2k_pci"];
        NSUInteger idx = [items indexOfObject:card];
        if (idx != NSNotFound) [_netPopup selectItemAtIndex:idx];
    }
    if (_netCheck) [_netCheck setState:_config.networkEnabled ? NSOnState : NSOffState];
    if (_soundPopup) {
        NSString *card = _config.soundCard;
        NSArray *items = @[@"ac97", @"hda", @"sb16"];
        NSUInteger idx = [items indexOfObject:card];
        if (idx != NSNotFound) [_soundPopup selectItemAtIndex:idx];
    }
    if (_soundCheck) [_soundCheck setState:_config.soundEnabled ? NSOnState : NSOffState];
    if (_linuxDisplayPopup) {
        NSString *card = _config.linuxHostDisplayCard;
        NSArray *items = [_linuxDisplayPopup itemTitles];
        for (NSUInteger i = 0; i < [items count]; i++) {
            NSString *title = items[i];
            NSRange rec = [title rangeOfString:@" (recommended)"];
            if (rec.location != NSNotFound)
                title = [title substringToIndex:rec.location];
            if ([title isEqualToString:card]) {
                [_linuxDisplayPopup selectItemAtIndex:i];
                break;
            }
        }
    }
}

- (void)_updateStorageValidation
{
    NSString *diskPath = [_diskField stringValue];
    NSString *cdPath = [_cdField stringValue];
    BOOL hasDisk = ([diskPath length] > 0);
    BOOL hasCd = ([cdPath length] > 0);

    if (!hasDisk && !hasCd) {
        [_storageError setStringValue:NSLocalizedString(@"At least one of Hard Disk or CDROM must be provided.", nil)];
    } else {
        [_storageError setStringValue:@""];
    }
    _imagesStep.canProceed = (hasDisk || hasCd);
    [_imagesStep.assistantWindow updateNavigationButtons];
}

- (void)_textChanged:(NSNotification *)note
{
    NSTextField *field = [note object];
    if (field == _nameField) [self _updateNameValidation];
    if (field == _memField) [self _updateMemoryValidation];
    if (field == _diskField || field == _cdField) {
        [self _updateStorageValidation];
        /* Guess name and architecture from the disk path */
        if (field == _diskField && [[_diskField stringValue] length] > 0) {
            NSString *guessed = [self _guessNameFromPath:[_diskField stringValue]];
            if ([guessed length] > 0 && _nameField) {
                [_nameField setStringValue:guessed];
                [self _updateNameValidation];
            }
            if (_archPopup) {
                NSString *arch = [self _guessArchFromPath:[_diskField stringValue]];
                [_archPopup selectItemAtIndex:[arch isEqualToString:@"aarch64"] ? 1 : 0];
            }
        }
    }
}

#pragma mark - Guessing

- (NSString *)_guessNameFromPath:(NSString *)path
{
    NSString *file = [[path lastPathComponent] stringByDeletingPathExtension];
    /* Remove common extensions like .img, .iso, .qcow2, .raw */
    NSString *ext = [[path pathExtension] lowercaseString];
    if ([ext isEqualToString:@"img"] || [ext isEqualToString:@"iso"] ||
        [ext isEqualToString:@"qcow2"] || [ext isEqualToString:@"raw"]) {
        file = [[file stringByDeletingPathExtension] length] > 0 ?
                [file stringByDeletingPathExtension] : file;
    }
    /* Clean up common patterns */
    file = [file stringByReplacingOccurrencesOfString:@"_" withString:@" "];
    file = [file stringByReplacingOccurrencesOfString:@"-" withString:@" "];
    /* Title case */
    if ([file length] > 0) {
        file = [file stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    }
    return file;
}

- (NSString *)_guessArchFromPath:(NSString *)path
{
    NSString *lower = [[path lastPathComponent] lowercaseString];
    if ([lower containsString:@"arm64"] || [lower containsString:@"aarch64"] ||
        [lower containsString:@"raspi"] || [lower containsString:@"raspberry"] ||
        [lower containsString:@"m1"] || [lower containsString:@"apple silicon"]) {
        return @"aarch64";
    }
    return @"x86_64";
}

/* Every page is a column of rows across the assistant card: a right-aligned
 * label, then the control 8 points after it.  Labels sit 3 points lower
 * than their control so the texts share a baseline. */
static const CGFloat SEPageWidth = 378.0;
static const CGFloat SELabelWidth = 92.0;
static const CGFloat SEControlX = 92.0 + METRICS_SPACE_8;
static const CGFloat SERowHeight = METRICS_TEXT_INPUT_FIELD_HEIGHT;
static const CGFloat SERowGap = 12.0;
static const CGFloat SELabelDrop = 3.0;
static const CGFloat SEErrorHeight = 14.0;

#pragma mark - Step 0: Select Images

- (GSAssistantStep *)_imagesStep
{
    // Browse... sits at the right edge of each row
    const CGFloat buttonX = SEPageWidth - METRICS_BUTTON_MIN_WIDTH;
    const CGFloat fieldWidth = buttonX - METRICS_SPACE_8 - SEControlX;
    NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, SEPageWidth, 2 * SERowHeight + SERowGap)];

    CGFloat y = SERowHeight + SERowGap;
    [self _label:NSLocalizedString(@"Disk Image:", nil) x:0 y:y - SELabelDrop w:SELabelWidth in:v];
    _diskField = [self _field:NSMakeRect(SEControlX, y, fieldWidth, SERowHeight) placeholder:NSLocalizedString(@"Disk path", nil)];
    [v addSubview:_diskField];
    [v addSubview:[self _btnWithTitle:NSLocalizedString(@"Browse...", nil)
                                frame:NSMakeRect(buttonX, y + 1, METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT)
                               action:@selector(_browseDisk)]];

    y = 0;
    [self _label:NSLocalizedString(@"Install Media:", nil) x:0 y:y - SELabelDrop w:SELabelWidth in:v];
    _cdField = [self _field:NSMakeRect(SEControlX, y, fieldWidth, SERowHeight) placeholder:NSLocalizedString(@"ISO path", nil)];
    [v addSubview:_cdField];
    [v addSubview:[self _btnWithTitle:NSLocalizedString(@"Browse...", nil)
                                frame:NSMakeRect(buttonX, y + 1, METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT)
                               action:@selector(_browseCdrom)]];

    /* Observe changes for guessing */
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(_textChanged:)
                                                 name:NSControlTextDidChangeNotification
                                               object:_diskField];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(_textChanged:)
                                                 name:NSControlTextDidChangeNotification
                                               object:_cdField];

    GSAssistantStep *s = [[GSAssistantStep alloc] initWithTitle:NSLocalizedString(@"Select Images", nil)
                                                   description:NSLocalizedString(@"Choose a disk image and optional install media.", nil)
                                                          view:v];
    s.canProceed = NO;
    _imagesStep = s;
    return s;
}

#pragma mark - Step 1: Name and Architecture

- (GSAssistantStep *)_nameStep
{
    // Name, the line for its error, then the architecture
    const CGFloat controlWidth = SEPageWidth - SEControlX;
    const CGFloat archY = 0;
    const CGFloat errorY = archY + SERowHeight + METRICS_SPACE_8;
    const CGFloat nameY = errorY + SEErrorHeight + 2;
    NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, SEPageWidth, nameY + SERowHeight)];

    [self _label:NSLocalizedString(@"Name:", nil) x:0 y:nameY - SELabelDrop w:SELabelWidth in:v];
    _nameField = [self _field:NSMakeRect(SEControlX, nameY, controlWidth, SERowHeight) placeholder:NSLocalizedString(@"e.g. Windows 10", nil)];
    [_nameField setStringValue:NSLocalizedString(@"My VM", nil)];
    [v addSubview:_nameField];

    _nameError = [self _errorLabel:NSMakeRect(SEControlX, errorY, controlWidth, SEErrorHeight)];
    [v addSubview:_nameError];

    [self _label:NSLocalizedString(@"Architecture:", nil) x:0 y:archY - SELabelDrop w:SELabelWidth in:v];
    _archPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(SEControlX, archY, 140, SERowHeight) pullsDown:NO];
    [_archPopup addItemsWithTitles:@[@"x86_64", @"aarch64"]];
    [v addSubview:_archPopup];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(_textChanged:)
                                                 name:NSControlTextDidChangeNotification
                                               object:_nameField];

    _nameStep = [[GSAssistantStep alloc] initWithTitle:NSLocalizedString(@"Name and Architecture", nil)
                                           description:NSLocalizedString(@"Review or change the detected name and architecture.", nil)
                                                  view:v];
    _nameStep.canProceed = YES;
    return _nameStep;
}

#pragma mark - Step 1: System

- (GSAssistantStep *)_systemStep
{
    // Memory with the line for its error, then cores and machine type
    const CGFloat machineY = 0;
    const CGFloat cpuY = machineY + SERowHeight + SERowGap;
    const CGFloat errorY = cpuY + SERowHeight + METRICS_SPACE_8;
    const CGFloat memY = errorY + SEErrorHeight + 2;
    NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, SEPageWidth, memY + SERowHeight)];

    [self _label:NSLocalizedString(@"Memory:", nil) x:0 y:memY - SELabelDrop w:SELabelWidth in:v];
    _memField = [self _field:NSMakeRect(SEControlX, memY, 80, SERowHeight) placeholder:@"512"];
    [_memField setStringValue:@"2048"];
    [v addSubview:_memField];
    NSTextField *unit = [self _label:@"MB" x:SEControlX + 80 + METRICS_SPACE_8 y:memY - SELabelDrop w:40 in:v];
    [unit setAlignment:NSLeftTextAlignment];

    _memError = [self _errorLabel:NSMakeRect(SEControlX, errorY, SEPageWidth - SEControlX, SEErrorHeight)];
    [v addSubview:_memError];

    [self _label:NSLocalizedString(@"CPU Cores:", nil) x:0 y:cpuY - SELabelDrop w:SELabelWidth in:v];
    _cpuPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(SEControlX, cpuY, 80, SERowHeight) pullsDown:NO];
    for (int i = 1; i <= 16; i++) {
        [_cpuPopup addItemWithTitle:[NSString stringWithFormat:@"%d", i]];
    }
    [_cpuPopup selectItemAtIndex:1]; /* 2 cores default */
    [v addSubview:_cpuPopup];

    [self _label:NSLocalizedString(@"Machine:", nil) x:0 y:machineY - SELabelDrop w:SELabelWidth in:v];
    _targetPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(SEControlX, machineY, SEPageWidth - SEControlX, SERowHeight) pullsDown:NO];
    [_targetPopup addItemsWithTitles:@[NSLocalizedString(@"q35 (modern, recommended)", nil), NSLocalizedString(@"pc (legacy)", nil), NSLocalizedString(@"virt (ARM)", nil)]];
    [v addSubview:_targetPopup];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(_textChanged:)
                                                 name:NSControlTextDidChangeNotification
                                               object:_memField];

    _sysStep = [[GSAssistantStep alloc] initWithTitle:NSLocalizedString(@"System", nil)
                                           description:NSLocalizedString(@"Configure memory and CPU.", nil)
                                                  view:v];
    _sysStep.canProceed = YES;
    return _sysStep;
}

#pragma mark - Step 3: Devices

- (GSAssistantStep *)_devicesStep
{
    /* Network and sound each have a model and an Enabled checkbox after
     * it; the display card takes the full row. */
    const CGFloat popupWidth = 180.0;
    const CGFloat checkX = SEControlX + popupWidth + METRICS_SPACE_8;
    const CGFloat displayY = 0;
    const CGFloat soundY = displayY + SERowHeight + SERowGap;
    const CGFloat netY = soundY + SERowHeight + SERowGap;
    NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, SEPageWidth, netY + SERowHeight)];

    [self _label:NSLocalizedString(@"Network:", nil) x:0 y:netY - SELabelDrop w:SELabelWidth in:v];
    _netPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(SEControlX, netY, popupWidth, SERowHeight) pullsDown:NO];
    [_netPopup addItemsWithTitles:@[@"rtl8139", @"e1000", @"virtio-net-pci", @"ne2k_pci"]];
    [v addSubview:_netPopup];

    _netCheck = [[NSButton alloc] initWithFrame:NSMakeRect(checkX, netY + 2, SEPageWidth - checkX, 18)];
    [_netCheck setButtonType:NSSwitchButton];
    [_netCheck setTitle:NSLocalizedString(@"Enabled", nil)];
    [_netCheck setState:NSOnState];
    [v addSubview:_netCheck];

    [self _label:NSLocalizedString(@"Sound:", nil) x:0 y:soundY - SELabelDrop w:SELabelWidth in:v];
    _soundPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(SEControlX, soundY, popupWidth, SERowHeight) pullsDown:NO];
    [_soundPopup addItemsWithTitles:@[@"ac97", @"hda", @"sb16"]];
    [v addSubview:_soundPopup];

    _soundCheck = [[NSButton alloc] initWithFrame:NSMakeRect(checkX, soundY + 2, SEPageWidth - checkX, 18)];
    [_soundCheck setButtonType:NSSwitchButton];
    [_soundCheck setTitle:NSLocalizedString(@"Enabled", nil)];
    [_soundCheck setState:NSOnState];
    [v addSubview:_soundCheck];

    [self _label:NSLocalizedString(@"Display:", nil) x:0 y:displayY - SELabelDrop w:SELabelWidth in:v];
    _linuxDisplayPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(SEControlX, displayY, SEPageWidth - SEControlX, SERowHeight) pullsDown:NO];
    [_linuxDisplayPopup addItemsWithTitles:@[
        @"virtio-vga (recommended)",
        @"virtio-ramfb",
        @"virtio-gpu-pci",
        @"vmware-svga",
        @"VGA",
        @"cirrus-vga"]];
    [v addSubview:_linuxDisplayPopup];

    _devicesStep = [[GSAssistantStep alloc] initWithTitle:NSLocalizedString(@"Devices", nil)
                                              description:NSLocalizedString(@"Configure network, sound and the display card for Linux guests.", nil)
                                                     view:v];
    _devicesStep.canProceed = YES;
    return _devicesStep;
}

#pragma mark - Step 4: Summary

- (GSAssistantStep *)_summaryStep
{
    /* One row per setting, grouped into machine, media and devices. The
     * values are filled in by -_buildSummary: each time the page is shown. */
    NSArray *groups = @[
        @[NSLocalizedString(@"Name:", nil), NSLocalizedString(@"Architecture:", nil), NSLocalizedString(@"Machine:", nil), NSLocalizedString(@"Memory:", nil), NSLocalizedString(@"CPUs:", nil)],
        @[NSLocalizedString(@"Disk:", nil), NSLocalizedString(@"Install Media:", nil)],
        @[NSLocalizedString(@"Network:", nil), NSLocalizedString(@"Sound:", nil), NSLocalizedString(@"Display:", nil)]];
    const CGFloat rowHeight = 18.0;
    const CGFloat rowGap = 4.0;
    CGFloat height = 0;
    for (NSArray *group in groups) {
        height += [group count] * rowHeight + ([group count] - 1) * rowGap;
    }
    height += ([groups count] - 1) * METRICS_SPACE_16;

    NSView *v = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, SEPageWidth, height)] autorelease];
    NSFont *valueFont = [NSFont userFixedPitchFontOfSize:11];
    NSMutableArray *values = [NSMutableArray array];
    CGFloat y = height - rowHeight;
    for (NSArray *group in groups) {
        for (NSString *title in group) {
            NSTextField *label = [self _label:title x:0 y:y w:SELabelWidth in:v];
            [label setFrameSize:NSMakeSize(SELabelWidth, rowHeight)];

            NSTextField *value = [[[NSTextField alloc] initWithFrame:
                NSMakeRect(SEControlX, y, SEPageWidth - SEControlX, rowHeight)] autorelease];
            [value setBezeled:NO];
            [value setEditable:NO];
            [value setSelectable:YES];
            [value setDrawsBackground:NO];
            [value setFont:valueFont];
            [[value cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
            [v addSubview:value];
            [values addObject:value];
            y -= rowHeight + rowGap;
        }
        y -= METRICS_SPACE_16 - rowGap;
    }
    [_summaryValues release];
    _summaryValues = [values copy];

    _summaryStep = [[GSAssistantStep alloc] initWithTitle:NSLocalizedString(@"Summary", nil)
                                              description:NSLocalizedString(@"Check the settings, then click Finish to create the virtual machine.", nil)
                                                     view:v];
    _summaryStep.canProceed = YES;
    return _summaryStep;
}

#pragma mark - Helpers

- (NSTextField *)_label:(NSString *)t x:(CGFloat)x y:(CGFloat)y w:(CGFloat)w in:(NSView *)parent
{
    NSTextField *l = [[NSTextField alloc] initWithFrame:NSMakeRect(x, y, w, 22)];
    [l setStringValue:t];
    [l setBezeled:NO];
    [l setEditable:NO];
    [l setDrawsBackground:NO];
    [l setAlignment:NSRightTextAlignment];
    [l setFont:[NSFont systemFontOfSize:12]];
    [parent addSubview:l];
    return l;
}

// Red one-line message under the control it is about
- (NSTextField *)_errorLabel:(NSRect)frame
{
    NSTextField *e = [[NSTextField alloc] initWithFrame:frame];
    [e setTextColor:[NSColor redColor]];
    [e setBezeled:NO];
    [e setEditable:NO];
    [e setSelectable:NO];
    [e setDrawsBackground:NO];
    [e setFont:[NSFont systemFontOfSize:10]];
    return e;
}

- (NSTextField *)_field:(NSRect)frame placeholder:(NSString *)ph
{
    NSTextField *f = [[NSTextField alloc] initWithFrame:frame];
    [f setBezeled:YES];
    [f setBordered:YES];
    [f setEditable:YES];
    [f setFont:[NSFont systemFontOfSize:12]];
    return f;
}

- (NSButton *)_btnWithTitle:(NSString *)t frame:(NSRect)frame action:(SEL)action
{
    NSButton *b = [[NSButton alloc] initWithFrame:frame];
    [b setTitle:t];
    [b setBezelStyle:NSRoundedBezelStyle];
    [b setTarget:self];
    [b setAction:action];
    return b;
}

- (void)_browseDisk
{
    NSOpenPanel *p = [NSOpenPanel openPanel];
    [p setTitle:NSLocalizedString(@"Select Disk Image", nil)];
    [p setAllowsMultipleSelection:NO];
    [p setCanChooseDirectories:NO];
    if ([p runModal] == NSOKButton) {
        [_diskField setStringValue:[[p URL] path]];
        [self _updateStorageValidation];
        /* Guess name and arch from path */
        NSString *guessed = [self _guessNameFromPath:[_diskField stringValue]];
        if ([guessed length] > 0 && _nameField) {
            [_nameField setStringValue:guessed];
            [self _updateNameValidation];
        }
        if (_archPopup) {
            NSString *arch = [self _guessArchFromPath:[_diskField stringValue]];
            [_archPopup selectItemAtIndex:[arch isEqualToString:@"aarch64"] ? 1 : 0];
        }
    }
}

- (void)_browseCdrom
{
    NSOpenPanel *p = [NSOpenPanel openPanel];
    [p setTitle:NSLocalizedString(@"Select CDROM Image", nil)];
    [p setAllowsMultipleSelection:NO];
    [p setCanChooseDirectories:NO];
    if ([p runModal] == NSOKButton) {
        [_cdField setStringValue:[[p URL] path]];
        [self _updateStorageValidation];
    }
}

#pragma mark - Delegate

- (void)_readValues
{
    if (_nameField && [[_nameField stringValue] length]) _config.name = [_nameField stringValue];
    if (_archPopup) _config.architecture = [[_archPopup titleOfSelectedItem] lowercaseString];
    if (_memField) _config.memorySize = (NSUInteger)[_memField integerValue];
    if (_cpuPopup) _config.cpuCount = (NSUInteger)[[_cpuPopup titleOfSelectedItem] integerValue];
    if (_targetPopup) {
        NSString *s = [_targetPopup titleOfSelectedItem];
        if ([s hasPrefix:@"q35"]) _config.target = @"q35";
        else if ([s hasPrefix:@"pc"]) _config.target = @"pc";
        else if ([s hasPrefix:@"virt"]) _config.target = @"virt";
    }
    if (_diskField && [[_diskField stringValue] length]) _config.diskImagePath = [_diskField stringValue];
    if (_cdField && [[_cdField stringValue] length]) _config.cdromImagePath = [_cdField stringValue];
    if (_netPopup) _config.networkCard = [[_netPopup titleOfSelectedItem] lowercaseString];
    if (_netCheck) _config.networkEnabled = (_netCheck.state == NSOnState);
    if (_soundPopup) _config.soundCard = [[_soundPopup titleOfSelectedItem] lowercaseString];
    if (_soundCheck) _config.soundEnabled = (_soundCheck.state == NSOnState);
    if (_linuxDisplayPopup) {
        NSString *card = [_linuxDisplayPopup titleOfSelectedItem];
        NSRange rec = [card rangeOfString:@" (recommended)"];
        if (rec.location != NSNotFound)
            card = [card substringToIndex:rec.location];
        _config.linuxHostDisplayCard = card;
    }
}

- (void)_buildSummary:(GSAssistantWindow *)window
{
    [self _readValues];
    NSString *none = NSLocalizedString(@"None", nil);
    NSArray *strings = @[
        _config.name ?: @"",
        _config.architecture ?: @"",
        _config.target ?: @"",
        [NSString stringWithFormat:NSLocalizedString(@"%lu MB", nil), (unsigned long)_config.memorySize],
        [NSString stringWithFormat:@"%lu", (unsigned long)_config.cpuCount],
        [_config.diskImagePath length] ? _config.diskImagePath : none,
        [_config.cdromImagePath length] ? _config.cdromImagePath : none,
        _config.networkEnabled ? _config.networkCard : NSLocalizedString(@"Off", nil),
        _config.soundEnabled ? _config.soundCard : NSLocalizedString(@"Off", nil),
        _config.linuxHostDisplayCard ?: @"virtio-vga"];
    NSUInteger i;
    for (i = 0; i < [strings count]; i++) {
        [[_summaryValues objectAtIndex:i] setStringValue:[strings objectAtIndex:i]];
    }
}

- (void)assistantWindow:(GSAssistantWindow *)window didShowStep:(id<GSAssistantStepProtocol>)step
{
    NSInteger idx = [window currentStepIndex];
    if (idx == 0) {
        /* Preload values when editing an existing config */
        if (_isEditing && _config && [_config.name length] > 0) {
            [self _preloadFields];
        }
        [self _updateStorageValidation];
        if ([[_diskField stringValue] length] > 0 || [[_cdField stringValue] length] > 0) {
            _imagesStep.canProceed = YES;
            [_imagesStep.assistantWindow updateNavigationButtons];
        }
    } else if (idx == 4) {
        [self _readValues];
        [self _buildSummary:window];
    }
}

- (void)assistantWindowDidFinish:(GSAssistantWindow *)window
{
    [self _readValues];

    /* Editing an existing VM: overwrite the bundle in place */
    if (_isEditing && _config.baseURL) {
        NSURL *plistURL = [_config.baseURL URLByAppendingPathComponent:@"config.plist"];
        [_config saveToURL:plistURL error:NULL];
        [_owner loadConfigFromURL:_config.baseURL];
        return;
    }

    NSSavePanel *panel = [NSSavePanel savePanel];
    [panel setTitle:NSLocalizedString(@"Save Virtual Machine", nil)];
    [panel setNameFieldStringValue:[_config.name stringByAppendingString:@".utm"]];
    [panel setCanCreateDirectories:YES];
    if ([panel runModal] != NSOKButton) return;

    NSURL *bundleURL = [panel URL];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtURL:bundleURL withIntermediateDirectories:YES attributes:nil error:NULL];
    [fm createDirectoryAtURL:[bundleURL URLByAppendingPathComponent:@"Images" isDirectory:YES]
 withIntermediateDirectories:YES attributes:nil error:NULL];

    [_config saveToURL:[bundleURL URLByAppendingPathComponent:@"config.plist"] error:NULL];

    /* Load the new bundle and start the VM after the modal loop ends */
    [_owner loadConfigFromURL:bundleURL];
    [_owner performSelector:@selector(startVM) withObject:nil afterDelay:0];
}

- (void)assistantWindowWillClose:(GSAssistantWindow *)window
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)assistantWindowDidCancel:(GSAssistantWindow *)window
{
}

@end
