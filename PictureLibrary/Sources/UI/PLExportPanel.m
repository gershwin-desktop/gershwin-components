/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLExportPanel.h"
#import "PLExporter.h"
#import "PLFormat.h"
#import "PLLayout.h"
#import "AppearanceMetrics.h"

static NSString *const kFormatKey = @"PictureLibraryExportFormat";
static NSString *const kSizeKey = @"PictureLibraryExportSize";
static NSString *const kNamesKey = @"PictureLibraryExportNames";

static const CGFloat kWidth = 420;
static const CGFloat kLabelWidth = 90;
static const CGFloat kPopUpWidth = 220;

/// The longer side of each size offered; 0 keeps the full size.
static const NSUInteger kSides[] = {0, 2048, 1280, 640};

@interface PLExportPanelButtons : NSObject
@end

@implementation PLExportPanelButtons
- (void)end:(id)sender
{
    [NSApp stopModalWithCode:[sender tag]];
}
@end

@implementation PLExportPanel

+ (PLExportOptions *)runForCount:(NSUInteger)count over:(NSWindow *)window
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    PLFormView *v = [[PLFormView alloc] initWithWidth:kWidth margin:METRICS_CONTENT_SIDE_MARGIN];
    v.y = METRICS_CONTENT_TOP_MARGIN;
    v.labelWidth = kLabelWidth;
    NSTextField *heading = PLMakeLabel([NSString stringWithFormat:@"Export %@ as:", PLPhotoCount(count)],
                                       METRICS_FONT_SYSTEM_BOLD_13);
    [v addView:heading x:0];
    [v addSpace:METRICS_SPACE_16];

    NSPopUpButton *format = PLMakePopUp(@[@"JPEG", @"PNG"], kPopUpWidth, nil, NULL);
    [format selectItemAtIndex:[d integerForKey:kFormatKey] == 1 ? 1 : 0];
    [v addLabel:@"Format:" controls:@[format]];
    [v addSpace:METRICS_SPACE_8];
    NSPopUpButton *size = PLMakePopUp(@[@"Full Size", @"Large (2048 pixels)", @"Medium (1280 pixels)",
                                        @"Small (640 pixels)"], kPopUpWidth, nil, NULL);
    NSInteger sizeChoice = [d integerForKey:kSizeKey];
    [size selectItemAtIndex:sizeChoice >= 0 && sizeChoice < 4 ? sizeChoice : 0];
    [v addLabel:@"Size:" controls:@[size]];
    [v addNote:@"The longer side. Smaller photos keep their size." x:kLabelWidth + METRICS_SPACE_8];
    [v addSpace:METRICS_SPACE_8];
    NSPopUpButton *names = PLMakePopUp(@[@"Names of the files", @"Titles of the photos"], kPopUpWidth, nil, NULL);
    [names selectItemAtIndex:[d integerForKey:kNamesKey] == 1 ? 1 : 0];
    [v addLabel:@"File names:" controls:@[names]];
    [v addNote:@"The edits are applied: rotation, crop and colors." x:0];
    [v addSpace:METRICS_SPACE_16 + METRICS_BUTTON_HEIGHT + METRICS_CONTENT_BOTTOM_MARGIN
               - METRICS_CONTENT_SIDE_MARGIN];
    CGFloat height = [v finish];

    NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, kWidth, height)
                                                styleMask:NSTitledWindowMask backing:NSBackingStoreBuffered
                                                    defer:NO];
    [panel setTitle:@"Export"];
    [panel setContentView:v];
    PLExportPanelButtons *target = [[PLExportPanelButtons alloc] init];
    NSButton *cancel = PLMakePushButton(@"Cancel", target, @selector(end:));
    [cancel setTag:NSModalResponseCancel];
    [cancel setKeyEquivalent:@"\e"];
    NSButton *ok = PLMakePushButton(@"Export...", target, @selector(end:));
    [ok setTag:NSModalResponseOK];
    [ok setKeyEquivalent:@"\r"];
    // The form is flipped; the buttons go in a plain view along its bottom
    NSView *buttons = [[NSView alloc] initWithFrame:NSMakeRect(0, height - METRICS_BUTTON_HEIGHT
                                                               - METRICS_CONTENT_BOTTOM_MARGIN - METRICS_SPACE_8,
                                                               kWidth, METRICS_BUTTON_HEIGHT
                                                               + METRICS_CONTENT_BOTTOM_MARGIN + METRICS_SPACE_8)];
    [buttons addSubview:cancel];
    [buttons addSubview:ok];
    PLPlaceButtonsAtLowerRight(@[cancel, ok], kWidth);
    [v addSubview:buttons];

    NSRect parent = window ? [window frame] : [[NSScreen mainScreen] visibleFrame];
    [panel setFrameOrigin:NSMakePoint(NSMidX(parent) - kWidth / 2,
                                      NSMaxY(parent) - METRICS_ICON_SIDE - NSHeight([panel frame]))];
    NSInteger answer = [NSApp runModalForWindow:panel];
    [panel orderOut:nil];
    (void)target;
    if (answer != NSModalResponseOK) {
        return nil;
    }
    [d setInteger:[format indexOfSelectedItem] forKey:kFormatKey];
    [d setInteger:[size indexOfSelectedItem] forKey:kSizeKey];
    [d setInteger:[names indexOfSelectedItem] forKey:kNamesKey];
    PLExportOptions *options = [[PLExportOptions alloc] init];
    options.png = [format indexOfSelectedItem] == 1;
    options.maxSide = kSides[MAX(0, MIN(3, [size indexOfSelectedItem]))];
    options.namesFromTitles = [names indexOfSelectedItem] == 1;
    return options;
}

@end
