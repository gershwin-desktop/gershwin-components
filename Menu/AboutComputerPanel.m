/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AboutComputerPanel.h"
#import "AboutComputerInfo.h"

/* Escape closes it, as it has no buttons to cancel with. */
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
@end

@implementation AboutComputerPanelController
{
    NSWindow *_window;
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
static const CGFloat RowsTop = 210;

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
    const CGFloat width = 340;
    _window = [[AboutComputerWindow alloc]
        initWithContentRect:NSMakeRect(0, 0, width, 420)
                  styleMask:NSTitledWindowMask | NSClosableWindowMask
                    backing:NSBackingStoreBuffered
                      defer:YES];
    [_window setReleasedWhenClosed:NO];
    [_window setDelegate:self];
    [_window setTitle:NSLocalizedString(@"About This Computer", nil)];
    NSView *content = [_window contentView];

    NSImageView *imageView = [[NSImageView alloc] initWithFrame:NSMakeRect((width - 128) / 2, 290, 128, 128)];
    [imageView setImage:[NSImage imageNamed:@"NSComputer"]];
    [content addSubview:imageView];

    _manufacturerField = Label(NSMakeRect(20, 262, width - 40, 20),
                               [NSFont systemFontOfSize:12], NSCenterTextAlignment);
    [content addSubview:_manufacturerField];
    _modelField = Label(NSMakeRect(20, 238, width - 40, 24),
                        [NSFont boldSystemFontOfSize:18], NSCenterTextAlignment);
    [content addSubview:_modelField];

    NSArray *rows = @[
        @[NSLocalizedString(@"Model", nil), AboutModelNumberKey],
        @[NSLocalizedString(@"Processor", nil), AboutProcessorKey],
        @[NSLocalizedString(@"Memory", nil), AboutMemoryKey],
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
    CGFloat valueX = 20 + labelWidth + 6;
    NSMutableArray *rowViews = [NSMutableArray array];
    for (NSArray *row in rows) {
        NSTextField *label = Label(NSMakeRect(20, 0, labelWidth, RowHeight),
                                   labelFont, NSRightTextAlignment);
        [label setStringValue:[row[0] stringByAppendingString:@":"]];
        [content addSubview:label];
        NSTextField *value = Label(NSMakeRect(valueX, 0, width - 14 - valueX, RowHeight),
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
        NSButton *moreInfo = [[NSButton alloc] initWithFrame:NSMakeRect((width - 100) / 2, 20, 100, 24)];
        [moreInfo setTitle:NSLocalizedString(@"More Info...", nil)];
        [moreInfo setBezelStyle:NSRoundedBezelStyle];
        [moreInfo setTarget:self];
        [moreInfo setAction:@selector(moreInfo:)];
        [content addSubview:moreInfo];
    }
    [_window center];
}

- (void)showPanel:(id)sender
{
    (void)sender;
    if (_window == nil) {
        [self createWindow];
    }
    /* Read again each time: memory, the kernel or the system may have
     * changed since the window was last open. */
    NSDictionary *info = AboutComputerCurrentInfo();
    [_manufacturerField setStringValue:Shown(info[AboutManufacturerKey])];
    NSString *model = Shown(info[AboutModelKey]);
    [_modelField setFont:ModelFont(model, NSWidth([_modelField frame]))];
    [_modelField setStringValue:model];
    /* Rows grow with their values; each label stays level with the first
     * line of its value. */
    CGFloat top = RowsTop;
    for (NSArray *row in _rows) {
        NSTextField *label = row[1];
        NSTextField *value = row[2];
        [value setStringValue:Shown(info[row[0]])];
        NSRect frame = [value frame];
        CGFloat height = RowHeight;
        CGFloat lineHeight = TextHeight(@"X", [value font], NSWidth(frame));
        CGFloat textHeight = TextHeight([value stringValue], [value font], NSWidth(frame));
        if (textHeight > lineHeight) {
            height += textHeight - lineHeight;
        }
        [value setFrame:NSMakeRect(NSMinX(frame), top - height, NSWidth(frame), height)];
        NSRect labelFrame = [label frame];
        [label setFrame:NSMakeRect(NSMinX(labelFrame), top - RowHeight,
                                   NSWidth(labelFrame), RowHeight)];
        top -= height;
    }
    [[_window contentView] setNeedsDisplay:YES];
    /* Menu is never the active application by itself. */
    [NSApp activateIgnoringOtherApps:YES];
    [_window makeKeyAndOrderFront:nil];
}

- (void)moreInfo:(id)sender
{
    (void)sender;
    if (_systemProfilerPath) {
        [[NSWorkspace sharedWorkspace] launchApplication:_systemProfilerPath];
    }
}

@end
