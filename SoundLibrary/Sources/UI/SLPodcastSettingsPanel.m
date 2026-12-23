/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLPodcastSettingsPanel.h"
#import "SLLayout.h"
#import "SLPrompt.h"
#import "PodcastShowSettings.h"

static const CGFloat kPanelWidth = 500;
static const CGFloat kPopUpWidth = 170;
static const CGFloat kCountWidth = 44;

/// The days a played download may stay, as the menu offers them
static const NSUInteger kDeleteDays[] = {0, 1, 7, 30};

/// Lets the number of episodes be typed only while it counts
@interface SLPodcastSettingsTarget : NSObject
@property (nonatomic, strong) NSPopUpButton *keep;
@property (nonatomic, strong) NSTextField *count;
- (void)keepChosen:(id)sender;
@end

@implementation SLPodcastSettingsTarget
- (void)keepChosen:(id)sender
{
    [_count setEnabled:[_keep indexOfSelectedItem] == PodcastKeepLast];
}
@end

BOOL SLEditPodcastSettings(NSWindow *over, NSString *showName, PodcastShowSettings *settings)
{
    SLFormView *form = [[SLFormView alloc] initWithWidth:kPanelWidth margin:METRICS_CONTENT_SIDE_MARGIN];
    // The labels' column as wide as the longest label, which German makes
    // longer than English
    NSArray *labels = @[NSLocalizedString(@"Check for new episodes:", nil), NSLocalizedString(@"Download:", nil),
                        NSLocalizedString(@"Keep:", nil), NSLocalizedString(@"Delete played episodes:", nil)];
    CGFloat labelWidth = 0;
    for (NSString *text in labels) {
        labelWidth = MAX(labelWidth, NSWidth([SLMakeLabel(text, nil) frame]));
    }
    form.labelWidth = 2 * ceil(labelWidth / 2);
    form.y = METRICS_CONTENT_TOP_MARGIN;
    SLPodcastSettingsTarget *target = [[SLPodcastSettingsTarget alloc] init];

    NSPopUpButton *check = SLMakePopUp(@[NSLocalizedString(@"As in Preferences", nil), NSLocalizedString(@"Never", nil)],
                                       kPopUpWidth, nil, NULL);
    NSPopUpButton *download = SLMakePopUp(@[NSLocalizedString(@"As in Preferences", nil), NSLocalizedString(@"None", nil),
                                            NSLocalizedString(@"Most Recent", nil), NSLocalizedString(@"All New Episodes", nil)],
                                          kPopUpWidth, nil, NULL);
    NSPopUpButton *keep = SLMakePopUp(@[NSLocalizedString(@"All Episodes", nil), NSLocalizedString(@"Most Recent", nil),
                                        NSLocalizedString(@"Unplayed Episodes", nil)],
                                      kPopUpWidth, target, @selector(keepChosen:));
    NSPopUpButton *delete = SLMakePopUp(@[NSLocalizedString(@"Never", nil), NSLocalizedString(@"After a Day", nil),
                                          NSLocalizedString(@"After a Week", nil), NSLocalizedString(@"After a Month", nil)],
                                        kPopUpWidth, nil, NULL);
    // One column of pop-ups, all as wide as the widest title needs
    NSArray *popUps = @[check, download, keep, delete];
    CGFloat popUpWidth = kPopUpWidth;
    for (NSPopUpButton *popUp in popUps) {
        SLFitPopUpToTitles(popUp);
        popUpWidth = MAX(popUpWidth, NSWidth([popUp frame]));
    }
    for (NSPopUpButton *popUp in popUps) {
        [popUp setFrameSize:NSMakeSize(popUpWidth, METRICS_BUTTON_HEIGHT)];
    }

    [form addLabel:labels[0] controls:@[check]];
    [form addSpace:METRICS_SPACE_8];
    [form addLabel:labels[1] controls:@[download]];
    [form addSpace:METRICS_SPACE_8];
    NSTextField *count = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, kCountWidth, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    [count setAlignment:NSRightTextAlignment];
    [form addLabel:labels[2] controls:@[keep, count]];
    [form addNote:NSLocalizedString(@"Most Recent keeps the downloads of that many of the newest episodes.", nil)
                x:[form xOf:keep]];
    [form addSpace:METRICS_SPACE_8];
    [form addLabel:labels[3] controls:@[delete]];
    CGFloat formHeight = [form finish];

    [check selectItemAtIndex:[settings check]];
    [download selectItemAtIndex:[settings download]];
    [keep selectItemAtIndex:[settings keep]];
    [count setIntegerValue:(NSInteger)[settings keepCount]];
    NSInteger days = 0;
    for (NSInteger i = 0; i < 4; i++) {
        // A number of days the menu does not offer reads as the nearest shorter one
        if (kDeleteDays[i] <= [settings deletePlayedAfterDays]) {
            days = i;
        }
    }
    [delete selectItemAtIndex:days];
    target.keep = keep;
    target.count = count;
    [target keepChosen:nil];

    CGFloat height = formHeight + SLDialogButtonRowHeight();
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, kPanelWidth, height)
                                                styleMask:NSTitledWindowMask backing:NSBackingStoreBuffered defer:NO];
    [panel setTitle:[NSString stringWithFormat:NSLocalizedString(@"Settings for %@", nil), showName ?: @""]];
    [form setFrameOrigin:NSMakePoint(0, height - formHeight)];
    [[panel contentView] addSubview:form];
    if (!SLRunDialog(panel, over, NSLocalizedString(@"OK", nil))) {
        return NO;
    }
    [settings setCheck:(PodcastCheckMode)[check indexOfSelectedItem]];
    [settings setDownload:(PodcastDownloadMode)[download indexOfSelectedItem]];
    [settings setKeep:(PodcastKeepMode)[keep indexOfSelectedItem]];
    if ([count integerValue] > 0) {
        [settings setKeepCount:(NSUInteger)[count integerValue]];
    }
    [settings setDeletePlayedAfterDays:kDeleteDays[MAX(0, [delete indexOfSelectedItem])]];
    return YES;
}
