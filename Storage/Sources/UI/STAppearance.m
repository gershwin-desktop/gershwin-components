/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "STAppearance.h"
#include "STLayout.h"

CGFloat GSWScaleFactorValue = 0;

void STKindRGB(st_kind kind, double rgb[3])
{
    /* Soft, slightly muted colors that read well side by side and that
     * the cushion shading lightens and darkens without turning garish. */
    static const double colors[ST_KIND_COUNT][3] = {
        { 0.45, 0.63, 0.88 }, /* documents: blue */
        { 0.53, 0.77, 0.50 }, /* pictures: green */
        { 0.70, 0.57, 0.86 }, /* music: lavender */
        { 0.95, 0.64, 0.40 }, /* movies: apricot */
        { 0.40, 0.74, 0.74 }, /* applications: teal */
        { 0.91, 0.80, 0.42 }, /* archives and disk images: sand */
        { 0.70, 0.72, 0.75 }, /* other: gray */
    };
    st_kind k = kind < ST_KIND_COUNT ? kind : ST_KIND_OTHER;
    rgb[0] = colors[k][0];
    rgb[1] = colors[k][1];
    rgb[2] = colors[k][2];
}

NSColor *STKindColor(st_kind kind)
{
    double rgb[3];
    STKindRGB(kind, rgb);
    return [NSColor colorWithCalibratedRed:rgb[0] green:rgb[1] blue:rgb[2] alpha:1.0];
}

NSString *STKindName(st_kind kind)
{
    switch (kind) {
    case ST_KIND_DOCUMENTS:
        return NSLocalizedString(@"Documents", @"kind");
    case ST_KIND_PICTURES:
        return NSLocalizedString(@"Pictures", @"kind");
    case ST_KIND_MUSIC:
        return NSLocalizedString(@"Music", @"kind");
    case ST_KIND_MOVIES:
        return NSLocalizedString(@"Movies", @"kind");
    case ST_KIND_APPS:
        return NSLocalizedString(@"Applications", @"kind");
    case ST_KIND_ARCHIVES:
        return NSLocalizedString(@"Archives and disk images", @"kind");
    default:
        return NSLocalizedString(@"Other", @"kind");
    }
}

NSColor *STFolderColor(void)
{
    return [NSColor colorWithCalibratedRed:0.38 green:0.56 blue:0.82 alpha:1.0];
}

NSColor *STFreeColor(void)
{
    return [NSColor colorWithCalibratedWhite:0.98 alpha:1.0];
}

NSColor *STRestColor(void)
{
    /* darker than the gray of Other, so the two read apart side by side */
    return [NSColor colorWithCalibratedWhite:0.58 alpha:1.0];
}

NSColor *STBarTrackColor(void)
{
    return [NSColor colorWithCalibratedWhite:0.88 alpha:1.0];
}

NSColor *STBarEdgeColor(void)
{
    return [NSColor colorWithCalibratedWhite:0.0 alpha:0.15];
}

NSColor *STBarShineColor(void)
{
    /* as on the classic progress bars: light, so the kind's color still
     * reads through it */
    return [NSColor colorWithCalibratedWhite:1.0 alpha:0.25];
}

NSColor *STTreemapHoverColor(void)
{
    /* nearly opaque white stands out on every kind's color and on the
     * cushion shading's dark edges alike */
    return [NSColor colorWithCalibratedWhite:1.0 alpha:0.9];
}

NSColor *STSidebarColor(void)
{
    return [NSColor colorWithCalibratedRed:0.91 green:0.93 blue:0.96 alpha:1.0];
}

NSColor *STCardColor(void)
{
    return [NSColor colorWithCalibratedWhite:1.0 alpha:0.92];
}

NSColor *STCardEdgeColor(void)
{
    return [NSColor colorWithCalibratedWhite:0.0 alpha:0.12];
}

NSColor *STDividerColor(void)
{
    return [NSColor colorWithCalibratedWhite:0.78 alpha:1.0];
}

NSColor *STQuietTextColor(void)
{
    return [NSColor colorWithCalibratedWhite:0.40 alpha:1.0];
}

static NSImage *bundleImage(NSString *name)
{
    NSString *path = [[NSBundle mainBundle] pathForResource:name ofType:@"png"];
    return path ? [[NSImage alloc] initWithContentsOfFile:path] : nil;
}

NSImage *STDiskIcon(void)
{
    static NSImage *icon;
    if (icon == nil) {
        icon = bundleImage(@"Disk") ?: [NSImage imageNamed:@"NSApplicationIcon"];
    }
    return icon;
}

NSImage *STHomeIcon(void)
{
    static NSImage *icon;
    if (icon == nil) {
        icon = [[NSWorkspace sharedWorkspace] iconForFile:NSHomeDirectory()];
    }
    return icon;
}

NSImage *STTrashIcon(void)
{
    static NSImage *icon;
    if (icon == nil) {
        icon = [[NSImage imageNamed:@"common_RecyclerFull"] copy] ?: [[NSImage imageNamed:@"common_Folder"] copy];
        [icon setSize:NSMakeSize(ST_LIST_ICON_SIDE, ST_LIST_ICON_SIDE)];
    }
    return icon;
}

NSImage *STIconForItem(NSString *name, BOOL isFolder)
{
    static NSMutableDictionary *cache;
    if (cache == nil) {
        cache = [NSMutableDictionary dictionary];
    }
    NSString *ext = [[name pathExtension] lowercaseString];
    NSString *key = isFolder ? ([ext isEqual:@"app"] ? @"/app" : @"/") : ext;
    NSImage *icon = cache[key];
    if (icon == nil) {
        NSWorkspace *ws = [NSWorkspace sharedWorkspace];
        if (isFolder && ![ext isEqual:@"app"]) {
            icon = [NSImage imageNamed:@"common_Folder"];
        } else {
            icon = [ws iconForFileType:isFolder ? @"app" : ext];
        }
        if (icon == nil) {
            icon = [NSImage imageNamed:@"NSApplicationIcon"];
        }
        icon = [icon copy];
        [icon setSize:NSMakeSize(ST_LIST_ICON_SIDE, ST_LIST_ICON_SIDE)];
        cache[key] = icon;
    }
    return icon;
}

NSTextField *STLabel(NSString *text, NSFont *font)
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:NSZeroRect];
    [label setStringValue:text ?: @""];
    [label setFont:font];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setBezeled:NO];
    [label setBordered:NO];
    [label setDrawsBackground:NO];
    [label sizeToFit];
    return label;
}

NSButton *STButton(NSString *title, id target, SEL action)
{
    NSButton *button = [[NSButton alloc] initWithFrame:NSZeroRect];
    [button setTitle:title];
    [button setBezelStyle:NSRoundedBezelStyle];
    [button setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [button setTarget:target];
    [button setAction:action];
    /* measured from the title itself, so every button keeps the same
     * room around its words whatever the cell adds of its own */
    CGFloat titleWidth = [title sizeWithAttributes:@{ NSFontAttributeName : METRICS_FONT_SYSTEM_REGULAR_13 }].width;
    [button setFrameSize:NSMakeSize(st_button_width(titleWidth, ST_BUTTON_TITLE_MARGIN, METRICS_BUTTON_MIN_WIDTH),
                                    METRICS_BUTTON_HEIGHT)];
    return button;
}
