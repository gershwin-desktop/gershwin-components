/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBAboutPanel.h"
#import "AboutComputerInfo.h"
#import "MenuCloseKey.h"

#include <stdlib.h>

static const CGFloat PanelWidth = 300;
static const CGFloat Margin = 20;
static const CGFloat IconSize = 80;
static const CGFloat RowHeight = 18;
static const CGFloat ModelHeight = 26;
static const CGFloat MakerHeight = 16;
static const CGFloat ButtonHeight = 24;

/* Serial numbers root read for us, kept for the session: they do not
   change while Menu runs. */
static NSString *RootSerial = nil;

static NSString *L(NSString *key)
{
    return NSLocalizedString(key, nil);
}

/* Escape closes it, as it has no button to cancel with; Command-W as any
   window of Menu (Q399). */
@interface MBAboutWindow : NSWindow
@end

@implementation MBAboutWindow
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

/* The headline answers a click, which a text field without editing does
   not. */
@interface MBAboutHeadline : NSTextField
@end

@implementation MBAboutHeadline
- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
    return YES;
}

- (void)mouseDown:(NSEvent *)event
{
    [self sendAction:[self action] to:[self target]];
}
@end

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

static NSString *FindSystemProfiler(void)
{
    NSString *path = [[NSWorkspace sharedWorkspace] fullPathForApplication:@"SystemProfiler"];
    if (path != nil) {
        return path;
    }
    NSString *searchPath = [[NSProcessInfo processInfo] environment][@"PATH"];
    for (NSString *dir in [searchPath componentsSeparatedByString:@":"]) {
        NSString *candidate = [dir stringByAppendingPathComponent:@"SystemProfiler"];
        if ([[NSFileManager defaultManager] isExecutableFileAtPath:candidate]) {
            return candidate;
        }
    }
    return nil;
}

/* The height of text set in a column of width; the cell measures one line
   only. */
static CGFloat TextHeight(NSString *text, NSFont *font, CGFloat width)
{
    NSTextStorage *storage = [[NSTextStorage alloc] initWithString:text
                                                        attributes:@{ NSFontAttributeName: font }];
    NSLayoutManager *layout = [[NSLayoutManager alloc] init];
    NSTextContainer *container = [[NSTextContainer alloc] initWithContainerSize:NSMakeSize(width, 10000)];
    [container setLineFragmentPadding:2];
    [layout addTextContainer:container];
    [storage addLayoutManager:layout];
    [layout glyphRangeForTextContainer:container];
    return ceil(NSHeight([layout usedRectForTextContainer:container]));
}

/* A long model name shrinks, down to 10 points, to stay on one line (Q420). */
static NSFont *HeadlineFont(NSString *text, CGFloat width)
{
    NSFont *font = nil;
    for (CGFloat size = 18; size >= 10; size -= 1) {
        font = [NSFont boldSystemFontOfSize:size];
        if ([text sizeWithAttributes:@{ NSFontAttributeName: font }].width + 4 <= width) {
            break;
        }
    }
    return font;
}

/* Never an empty line: what the system does not tell is "Unknown" in the
   user's language (Q419). */
static NSString *Shown(NSString *value)
{
    if ([value length] == 0 || [value isEqualToString:@"Unknown"]) {
        return L(@"Unknown");
    }
    return value;
}

@implementation MBAboutPanel
{
    NSString *_profilerPath;
    NSImageView *_imageView;
    NSArray *_keys;
    NSString *_modelText;
    NSString *_serialText;
    BOOL _showsSerial;
    BOOL _serialKnown;
    BOOL _askedForSerial;
    NSTask *_serialTask;
    NSPipe *_serialPipe;
}

+ (instancetype)sharedPanel
{
    static MBAboutPanel *shared = nil;
    if (shared == nil) {
        shared = [[MBAboutPanel alloc] initWithSystemProfiler:FindSystemProfiler()];
    }
    return shared;
}

- (instancetype)initWithSystemProfiler:(NSString *)profilerPath
{
    self = [super init];
    if (self != nil) {
        _profilerPath = [profilerPath copy];
    }
    return self;
}

- (void)createWindow
{
    _window = [[MBAboutWindow alloc] initWithContentRect:NSMakeRect(0, 0, PanelWidth, 400)
                                               styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                 backing:NSBackingStoreBuffered
                                                   defer:YES];
    [_window setReleasedWhenClosed:NO];
    [_window setDelegate:self];
    [_window setTitle:L(@"About This Computer")];
    NSView *content = [_window contentView];

    _imageView = [[NSImageView alloc] initWithFrame:NSMakeRect(0, 0, IconSize, IconSize)];
    [_imageView setImageScaling:NSImageScaleProportionallyUpOrDown];
    [_imageView setImage:[NSImage imageNamed:@"NSComputer"]];
    [content addSubview:_imageView];

    /* The model is the headline; its maker goes quietly below. */
    _modelField = [[MBAboutHeadline alloc] initWithFrame:NSMakeRect(Margin, 0, PanelWidth - 2 * Margin,
                                                                    ModelHeight)];
    [_modelField setEditable:NO];
    [_modelField setSelectable:NO];
    [_modelField setBezeled:NO];
    [_modelField setBordered:NO];
    [_modelField setDrawsBackground:NO];
    [_modelField setAlignment:NSCenterTextAlignment];
    [_modelField setTarget:self];
    [_modelField setAction:@selector(toggleHeadline:)];
    [content addSubview:_modelField];
    _manufacturerField = Label(NSMakeRect(Margin, 0, PanelWidth - 2 * Margin, MakerHeight),
                               [NSFont systemFontOfSize:11], NSCenterTextAlignment);
    [_manufacturerField setTextColor:[NSColor darkGrayColor]];
    [content addSubview:_manufacturerField];

    NSArray *titles = @[ L(@"Model"), L(@"Processor"), L(@"Memory"), L(@"Startup Disk"), L(@"OS"),
                         L(@"Kernel"), L(@"X11 Server") ];
    _keys = @[ AboutModelNumberKey, AboutProcessorKey, AboutMemoryKey, AboutStartupDiskKey, AboutOSKey,
               AboutKernelKey, AboutDisplayServerKey ];
    /* The labels' column is as wide as the longest label in the user's
       language, so none is cut off (Q420); the values take the rest. */
    NSFont *labelFont = [NSFont boldSystemFontOfSize:11];
    CGFloat labelWidth = 0;
    for (NSString *title in titles) {
        NSString *text = [title stringByAppendingString:@":"];
        labelWidth = MAX(labelWidth, ceil([text sizeWithAttributes:@{ NSFontAttributeName: labelFont }].width) + 6);
    }
    CGFloat valueX = Margin + labelWidth + 4;
    NSMutableArray *labels = [NSMutableArray array];
    NSMutableArray *values = [NSMutableArray array];
    for (NSString *title in titles) {
        NSTextField *label = Label(NSMakeRect(Margin, 0, labelWidth, RowHeight), labelFont,
                                   NSRightTextAlignment);
        [label setStringValue:[title stringByAppendingString:@":"]];
        [content addSubview:label];
        NSTextField *value = Label(NSMakeRect(valueX, 0, PanelWidth - Margin - valueX, RowHeight),
                                   [NSFont systemFontOfSize:11], NSLeftTextAlignment);
        /* A value too long for its line goes on in the next ones. */
        [[value cell] setWraps:YES];
        [[value cell] setLineBreakMode:NSLineBreakByWordWrapping];
        [content addSubview:value];
        [labels addObject:label];
        [values addObject:value];
    }
    _labelFields = labels;
    _valueFields = values;

    if (_profilerPath != nil) {
        _moreInfoButton = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 110, ButtonHeight)];
        [_moreInfoButton setTitle:L(@"More Info...")];
        [_moreInfoButton setBezelStyle:NSRoundedBezelStyle];
        [_moreInfoButton setTarget:self];
        [_moreInfoButton setAction:@selector(moreInfo:)];
        [content addSubview:_moreInfoButton];
    }
}

/* Stacks everything from the top down and makes the window just as tall,
   since how many lines the values take is known only now. */
- (void)layOut
{
    NSMutableArray *heights = [NSMutableArray array];
    CGFloat rowsHeight = 0;
    for (NSTextField *value in _valueFields) {
        CGFloat width = NSWidth([value frame]);
        CGFloat extra = TextHeight([value stringValue], [value font], width)
                        - TextHeight(@"X", [value font], width);
        CGFloat height = RowHeight + MAX(extra, 0);
        [heights addObject:@(height)];
        rowsHeight += height;
    }
    CGFloat total = 14 + IconSize + 6 + ModelHeight + MakerHeight + 18 + rowsHeight + 20;
    if (_moreInfoButton != nil) {
        total += ButtonHeight + 18;
    }
    NSRect frame = [_window frame];
    CGFloat top = NSMaxY(frame);
    NSRect contentRect = [_window contentRectForFrameRect:frame];
    contentRect.size.height = total;
    frame = [_window frameRectForContentRect:contentRect];
    frame.origin.y = top - NSHeight(frame);
    [_window setFrame:frame display:NO];

    CGFloat y = total - 14 - IconSize;
    [_imageView setFrame:NSMakeRect((PanelWidth - IconSize) / 2, y, IconSize, IconSize)];
    y -= 6 + ModelHeight;
    [_modelField setFrameOrigin:NSMakePoint(Margin, y)];
    y -= MakerHeight;
    [_manufacturerField setFrameOrigin:NSMakePoint(Margin, y)];
    y -= 18;
    /* Each label stays level with the first line of its value. */
    for (NSUInteger i = 0; i < [_valueFields count]; i++) {
        NSTextField *value = _valueFields[i];
        CGFloat height = [heights[i] doubleValue];
        [value setFrame:NSMakeRect(NSMinX([value frame]), y - height, NSWidth([value frame]), height)];
        [_labelFields[i] setFrameOrigin:NSMakePoint(Margin, y - RowHeight)];
        y -= height;
    }
    if (_moreInfoButton != nil) {
        y -= 18 + ButtonHeight;
        [_moreInfoButton setFrameOrigin:NSMakePoint((PanelWidth - NSWidth([_moreInfoButton frame])) / 2, y)];
    }
    [[_window contentView] setNeedsDisplay:YES];
}

- (void)showPanel:(id)sender
{
    [self showInfo:AboutComputerCurrentInfo()];
}

- (void)showInfo:(NSDictionary *)info
{
    BOOL first = (_window == nil);
    if (first) {
        [self createWindow];
    }
    _modelText = Shown(info[AboutModelKey]);
    NSString *serial = info[AboutSerialNumberKey] ?: RootSerial;
    _serialKnown = (serial != nil);
    [self setSerial:serial];
    _showsSerial = NO;
    _askedForSerial = NO;
    [self showHeadline];
    [_manufacturerField setStringValue:Shown(info[AboutManufacturerKey])];
    for (NSUInteger i = 0; i < [_keys count]; i++) {
        [_valueFields[i] setStringValue:Shown(info[_keys[i]])];
    }
    [self layOut];
    if (first) {
        [_window center];
    }
    /* Menu is never the active program by itself (Q423). */
    [NSApp activateIgnoringOtherApps:YES];
    [_window makeKeyAndOrderFront:nil];
}

- (void)setSerial:(NSString *)serial
{
    _serialText = [NSString stringWithFormat:@"%@ %@", L(@"Serial Number"), Shown(serial)];
}

- (void)showHeadline
{
    NSString *text = _showsSerial ? _serialText : _modelText;
    [_modelField setFont:HeadlineFont(text, NSWidth([_modelField frame]))];
    [_modelField setStringValue:text];
}

/* A click on the model shows the serial number, the next the model. */
- (void)toggleHeadline:(id)sender
{
    _showsSerial = !_showsSerial;
    [self showHeadline];
    if (_showsSerial && !_serialKnown && !_askedForSerial) {
        _askedForSerial = YES;
        [self askForRootSerial];
    }
}

/* Only root may read the serial on most PCs.  sudo -A asks for the
   password through the askpass helper, the only way it can ask without a
   terminal; the bar keeps working meanwhile, the answer comes with the
   task's end on the main run loop. */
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
    [_serialTask setArguments:[@[ @"-A" ] arrayByAddingObjectsFromArray:command]];
    [_serialTask setStandardOutput:_serialPipe];
    [_serialTask setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(rootSerialEnded:)
                                                 name:NSTaskDidTerminateNotification object:_serialTask];
    @try {
        [_serialTask launch];
    } @catch (NSException *e) {
        [[NSNotificationCenter defaultCenter] removeObserver:self name:NSTaskDidTerminateNotification
                                                      object:_serialTask];
        _serialTask = nil;
        _serialPipe = nil;
    }
}

- (void)rootSerialEnded:(NSNotification *)notification
{
    [[NSNotificationCenter defaultCenter] removeObserver:self name:NSTaskDidTerminateNotification
                                                  object:[notification object]];
    NSData *data = [[_serialPipe fileHandleForReading] readDataToEndOfFile];
    int status = [_serialTask terminationStatus];
    _serialTask = nil;
    _serialPipe = nil;
    /* Cancelled or refused: Unknown stays, and is not asked again until
       the panel opens again. */
    NSString *serial = status == 0
        ? AboutUsableSerial([[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding])
        : nil;
    if (serial == nil) {
        return;
    }
    RootSerial = serial;
    _serialKnown = YES;
    [self setSerial:serial];
    [self showHeadline];
}

- (void)moreInfo:(id)sender
{
    if (_profilerPath != nil) {
        [[NSWorkspace sharedWorkspace] launchApplication:_profilerPath];
    }
}

@end
