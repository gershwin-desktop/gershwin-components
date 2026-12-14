/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AboutComputerPanel.h"
#import "AboutComputerInfo.h"
#import "MenuCloseKey.h"

/* Escape closes it, as it has no buttons to cancel with, and so does
 * Command-W, as any window. */
@interface AboutComputerWindow : NSWindow
@end

@implementation AboutComputerWindow
- (void)keyDown:(NSEvent *)event
{
    NSString *characters = [event characters];
    if ([characters length] > 0 && [characters characterAtIndex:0] == 0x1B) {
        [self performClose:nil];
        return;
    }
    [super keyDown:event];
}

- (BOOL)performKeyEquivalent:(NSEvent *)event
{
    if (MenuEventClosesWindow(event)) {
        [self performClose:nil];
        return YES;
    }
    return [super performKeyEquivalent:event];
}
@end

/* The headline answers a click, as a text field without editing does not. */
@interface AboutClickableField : NSTextField
@end

@implementation AboutClickableField
- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
    (void)event;
    return YES;
}

- (void)mouseDown:(NSEvent *)event
{
    (void)event;
    [self sendAction:[self action] to:[self target]];
}
@end

@implementation AboutComputerPanelController
{
    NSString *_modelText;
    NSString *_serialText;
    BOOL _showsSerial;
    BOOL _serialKnown;
    BOOL _askedForSerial;
    NSTask *_serialTask;
    NSPipe *_serialPipe;
    NSWindow *_window;
    NSImageView *_imageView;
    NSButton *_moreInfoButton;
    NSTextField *_manufacturerField;
    NSTextField *_modelField;
    /* Each row: its key, label and value field, top to bottom. */
    NSArray *_rows;
    NSString *_systemProfilerPath;
}

+ (instancetype)sharedController
{
    static AboutComputerPanelController *shared = nil;
    if (shared == nil) {
        shared = [[AboutComputerPanelController alloc] init];
    }
    return shared;
}

static NSTextField *Label(NSRect frame, NSFont *font, NSTextAlignment alignment)
{
    NSTextField *field = [[NSTextField alloc] initWithFrame:frame];
    [field setEditable:NO];
    [field setSelectable:NO];
    [field setBezeled:NO];
    [field setBordered:NO];
    [field setDrawsBackground:NO];
    [field setFont:font];
    [field setAlignment:alignment];
    return field;
}

/* System Profiler as an installed application, else on PATH. */
static NSString *FindSystemProfiler(void)
{
    NSString *path = [[NSWorkspace sharedWorkspace] fullPathForApplication:@"SystemProfiler"];
    if (path) {
        return path;
    }
    NSString *envPath = [[NSProcessInfo processInfo] environment][@"PATH"];
    for (NSString *dir in [envPath componentsSeparatedByString:@":"]) {
        NSString *candidate = [dir stringByAppendingPathComponent:@"SystemProfiler"];
        if ([[NSFileManager defaultManager] isExecutableFileAtPath:candidate]) {
            return candidate;
        }
    }
    return nil;
}

/* What the panel shows for a value: never an empty line, and the word
 * for a value the system does not tell in the user's language. */
static const CGFloat RowHeight = 18;
/* The serial number root read for us, kept for the rest of the session. */
static NSString *RootSerial = nil;

static const CGFloat PanelWidth = 300;
static const CGFloat Margin = 20;
static const CGFloat IconSize = 80;

/* The height of text set in a column of the given width; the text field
 * cell itself measures only one line. */
static CGFloat TextHeight(NSString *text, NSFont *font, CGFloat width)
{
    NSTextStorage *storage = [[NSTextStorage alloc]
        initWithString:text attributes:@{NSFontAttributeName: font}];
    NSLayoutManager *layout = [[NSLayoutManager alloc] init];
    NSTextContainer *container = [[NSTextContainer alloc]
        initWithContainerSize:NSMakeSize(width, 10000)];
    [container setLineFragmentPadding:2];
    [layout addTextContainer:container];
    [storage addLayoutManager:layout];
    [layout glyphRangeForTextContainer:container];
    return ceil(NSHeight([layout usedRectForTextContainer:container]));
}

/* The largest size, down to a small one, at which a long model name
 * still fits on its one line. */
static NSFont *ModelFont(NSString *text, CGFloat width)
{
    NSFont *font = nil;
    for (CGFloat size = 18; size >= 10; size -= 1) {
        font = [NSFont boldSystemFontOfSize:size];
        if ([text sizeWithAttributes:@{NSFontAttributeName: font}].width + 4 <= width) {
            break;
        }
    }
    return font;
}

static NSString *Shown(NSString *value)
{
    if ([value length] == 0 || [value isEqualToString:@"Unknown"]) {
        return NSLocalizedString(@"Unknown", nil);
    }
    return value;
}

- (void)createWindow
{
    _window = [[AboutComputerWindow alloc]
        initWithContentRect:NSMakeRect(0, 0, PanelWidth, 400)
                  styleMask:NSTitledWindowMask | NSClosableWindowMask
                    backing:NSBackingStoreBuffered
                      defer:YES];
    [_window setReleasedWhenClosed:NO];
    [_window setDelegate:self];
    [_window setTitle:NSLocalizedString(@"About This Computer", nil)];
    NSView *content = [_window contentView];

    _imageView = [[NSImageView alloc] initWithFrame:NSMakeRect(0, 0, IconSize, IconSize)];
    [_imageView setImageScaling:NSImageScaleProportionallyUpOrDown];
    [_imageView setImage:[NSImage imageNamed:@"NSComputer"]];
    [content addSubview:_imageView];

    /* The model is the panel's headline; its maker goes quietly below. */
    _modelField = [[AboutClickableField alloc]
        initWithFrame:NSMakeRect(Margin, 0, PanelWidth - 2 * Margin, 26)];
    [_modelField setEditable:NO];
    [_modelField setSelectable:NO];
    [_modelField setBezeled:NO];
    [_modelField setBordered:NO];
    [_modelField setDrawsBackground:NO];
    [_modelField setAlignment:NSCenterTextAlignment];
    [_modelField setTarget:self];
    [_modelField setAction:@selector(toggleHeadline:)];
    [content addSubview:_modelField];
    _manufacturerField = Label(NSMakeRect(Margin, 0, PanelWidth - 2 * Margin, 16),
                               [NSFont systemFontOfSize:11], NSCenterTextAlignment);
    [_manufacturerField setTextColor:[NSColor darkGrayColor]];
    [content addSubview:_manufacturerField];

    NSArray *rows = @[
        @[NSLocalizedString(@"Model", nil), AboutModelNumberKey],
        @[NSLocalizedString(@"Processor", nil), AboutProcessorKey],
        @[NSLocalizedString(@"Memory", nil), AboutMemoryKey],
        @[NSLocalizedString(@"Startup Disk", nil), AboutStartupDiskKey],
        @[NSLocalizedString(@"OS", nil), AboutOSKey],
        @[NSLocalizedString(@"Kernel", nil), AboutKernelKey],
        @[NSLocalizedString(@"X11 Server", nil), AboutDisplayServerKey],
    ];
    /* The labels' column is as wide as the longest label in the user's
     * language, so none is cut off; the values take the rest. */
    NSFont *labelFont = [NSFont boldSystemFontOfSize:11];
    NSDictionary *labelAttributes = @{NSFontAttributeName: labelFont};
    CGFloat labelWidth = 0;
    for (NSArray *row in rows) {
        NSString *text = [row[0] stringByAppendingString:@":"];
        labelWidth = MAX(labelWidth, ceil([text sizeWithAttributes:labelAttributes].width) + 6);
    }
    CGFloat valueX = Margin + labelWidth + 4;
    NSMutableArray *rowViews = [NSMutableArray array];
    for (NSArray *row in rows) {
        NSTextField *label = Label(NSMakeRect(Margin, 0, labelWidth, RowHeight),
                                   labelFont, NSRightTextAlignment);
        [label setStringValue:[row[0] stringByAppendingString:@":"]];
        [content addSubview:label];
        NSTextField *value = Label(NSMakeRect(valueX, 0, PanelWidth - Margin - valueX, RowHeight),
                                   [NSFont systemFontOfSize:11], NSLeftTextAlignment);
        /* A value too long for one line goes on in the next ones. */
        [[value cell] setWraps:YES];
        [[value cell] setLineBreakMode:NSLineBreakByWordWrapping];
        [content addSubview:value];
        [rowViews addObject:@[row[1], label, value]];
    }
    _rows = rowViews;

    _systemProfilerPath = FindSystemProfiler();
    if (_systemProfilerPath) {
        _moreInfoButton = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 110, 24)];
        [_moreInfoButton setTitle:NSLocalizedString(@"More Info...", nil)];
        [_moreInfoButton setBezelStyle:NSRoundedBezelStyle];
        [_moreInfoButton setTarget:self];
        [_moreInfoButton setAction:@selector(moreInfo:)];
        [content addSubview:_moreInfoButton];
    }
}

/* Stacks everything from the top down and makes the window just as tall,
 * since how many lines the values take is known only now. */
- (void)layOut
{
    CGFloat rowsHeight = 0;
    NSMutableArray *heights = [NSMutableArray array];
    for (NSArray *row in _rows) {
        NSTextField *value = row[2];
        CGFloat width = NSWidth([value frame]);
        CGFloat height = RowHeight;
        CGFloat lineHeight = TextHeight(@"X", [value font], width);
        CGFloat textHeight = TextHeight([value stringValue], [value font], width);
        if (textHeight > lineHeight) {
            height += textHeight - lineHeight;
        }
        [heights addObject:@(height)];
        rowsHeight += height;
    }
    CGFloat total = 14 + IconSize + 6 + 26 + 16 + 18 + rowsHeight + 20;
    if (_moreInfoButton) {
        total += 24 + 18;
    }

    NSRect frame = [_window frame];
    NSRect contentRect = [_window contentRectForFrameRect:frame];
    CGFloat top = NSMaxY(frame);
    contentRect.size.height = total;
    frame = [_window frameRectForContentRect:contentRect];
    frame.origin.y = top - NSHeight(frame);
    [_window setFrame:frame display:NO];

    CGFloat y = total - 14 - IconSize;
    [_imageView setFrame:NSMakeRect((PanelWidth - IconSize) / 2, y, IconSize, IconSize)];
    y -= 6 + 26;
    [_modelField setFrameOrigin:NSMakePoint(Margin, y)];
    y -= 16;
    [_manufacturerField setFrameOrigin:NSMakePoint(Margin, y)];
    y -= 18;
    /* Each label stays level with the first line of its value. */
    for (NSUInteger i = 0; i < [_rows count]; i++) {
        NSTextField *label = _rows[i][1];
        NSTextField *value = _rows[i][2];
        CGFloat height = [heights[i] doubleValue];
        NSRect valueFrame = [value frame];
        [value setFrame:NSMakeRect(NSMinX(valueFrame), y - height, NSWidth(valueFrame), height)];
        [label setFrameOrigin:NSMakePoint(Margin, y - RowHeight)];
        y -= height;
    }
    if (_moreInfoButton) {
        y -= 18 + 24;
        [_moreInfoButton setFrameOrigin:NSMakePoint((PanelWidth - NSWidth([_moreInfoButton frame])) / 2, y)];
    }
    [[_window contentView] setNeedsDisplay:YES];
}

- (void)showPanel:(id)sender
{
    (void)sender;
    BOOL first = (_window == nil);
    if (first) {
        [self createWindow];
    }
    /* Read again each time: memory, the kernel or the system may have
     * changed since the window was last open. */
    NSDictionary *info = AboutComputerCurrentInfo();
    _modelText = Shown(info[AboutModelKey]);
    NSString *serial = info[AboutSerialNumberKey] ?: RootSerial;
    _serialKnown = (serial != nil);
    [self setSerial:serial];
    _showsSerial = NO;
    _askedForSerial = NO;
    [self showHeadline];
    [_manufacturerField setStringValue:Shown(info[AboutManufacturerKey])];
    for (NSArray *row in _rows) {
        [row[2] setStringValue:Shown(info[row[0]])];
    }
    [self layOut];
    if (first) {
        [_window center];
    }
    /* Menu is never the active application by itself. */
    [NSApp activateIgnoringOtherApps:YES];
    [_window makeKeyAndOrderFront:nil];
}

- (void)setSerial:(NSString *)serial
{
    _serialText = [NSString stringWithFormat:@"%@ %@",
        NSLocalizedString(@"Serial Number", nil), Shown(serial)];
}

/* The serial is the firmware's secret on most PCs: only root may read it.
 * The first time it is to be shown, sudo -A asks for the password through
 * the askpass helper, the only way sudo can ask without a terminal.  The
 * menu bar keeps working meanwhile; the answer arrives with the task's end. */
- (void)askForRootSerial
{
    NSArray *command = AboutSerialNumberRootCommand();
    NSString *sudo = AboutSudoPath();
    if (command == nil || sudo == nil || _serialTask != nil) {
        return;
    }
    if (getenv("SUDO_ASKPASS") == NULL) {
        NSString *helper = @"/System/Library/Tools/SudoAskPass";
        if ([[NSFileManager defaultManager] isExecutableFileAtPath:helper]) {
            setenv("SUDO_ASKPASS", [helper fileSystemRepresentation], 1);
        }
    }
    _serialPipe = [NSPipe pipe];
    _serialTask = [[NSTask alloc] init];
    [_serialTask setLaunchPath:sudo];
    [_serialTask setArguments:[@[@"-A"] arrayByAddingObjectsFromArray:command]];
    [_serialTask setStandardOutput:_serialPipe];
    [_serialTask setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(rootSerialTaskEnded:)
                                                 name:NSTaskDidTerminateNotification
                                               object:_serialTask];
    @try {
        [_serialTask launch];
    } @catch (NSException *e) {
        (void)e;
        [[NSNotificationCenter defaultCenter] removeObserver:self
                                                        name:NSTaskDidTerminateNotification
                                                      object:_serialTask];
        _serialTask = nil;
        _serialPipe = nil;
    }
}

- (void)rootSerialTaskEnded:(NSNotification *)notification
{
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:NSTaskDidTerminateNotification
                                                  object:[notification object]];
    NSData *data = [[_serialPipe fileHandleForReading] readDataToEndOfFile];
    int status = [_serialTask terminationStatus];
    _serialTask = nil;
    _serialPipe = nil;
    if (status != 0) {
        /* Cancelled or refused: Unknown stays, and the next click on the
         * model does not ask again until the panel is opened again. */
        return;
    }
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSString *serial = AboutUsableSerial(text);
    if (serial == nil) {
        return;
    }
    /* The serial does not change while Menu runs; ask only once. */
    RootSerial = serial;
    _serialKnown = YES;
    [self setSerial:serial];
    [self showHeadline];
}

- (void)showHeadline
{
    NSString *text = _showsSerial ? _serialText : _modelText;
    [_modelField setFont:ModelFont(text, NSWidth([_modelField frame]))];
    [_modelField setStringValue:text];
}

/* A click on the model shows the serial number, the next one the model. */
- (void)toggleHeadline:(id)sender
{
    (void)sender;
    _showsSerial = !_showsSerial;
    [self showHeadline];
    if (_showsSerial && !_serialKnown && !_askedForSerial) {
        _askedForSerial = YES;
        [self askForRootSerial];
    }
}

- (void)moreInfo:(id)sender
{
    (void)sender;
    if (_systemProfilerPath) {
        [[NSWorkspace sharedWorkspace] launchApplication:_systemProfilerPath];
    }
}

@end
