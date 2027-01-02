/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PaneL10n.h"
#import "EnergyController.h"
#import "AppearanceMetrics.h"
#import "CPUGovernorBackend.h"
#import "EnergyBackend.h"
#import "EnergyPMSet.h"
#import <dispatch/dispatch.h>

static NSString *const kEnergyDomain = @"EnergyPreferences";
/* The level a battery is charged up to until the user moves the slider: a
 * battery held at a full charge all day is what wears a lithium cell out,
 * and 80% is the limit every other desktop offers. */
static const int kDefaultChargeLimit = 80;

@interface EnergyController ()
- (NSString *)readGovernor;
- (NSArray *)availableGovernors;
- (BOOL)writeGovernor:(NSString *)gov;
- (BOOL)readPreventSleep;
- (BOOL)writePreventSleep:(BOOL)enable;
- (void)applyAllSettings;
- (void)updateStatus:(NSString *)message;
- (void)showBatteryInfo:(NSDictionary *)batt;
- (void)stopInhibitor;
- (void)applicationWillTerminate:(NSNotification *)notification;
- (void)refreshChargeLimit:(NSNumber *)saved;
- (void)persistChargeLimit:(int)percent;

/* Layout helpers (HIG group boxes and rows). */
- (NSBox *)groupBoxWithTitle:(NSString *)title frame:(NSRect)frame inView:(NSView *)parent;
- (NSTextField *)labelWithText:(NSString *)text frame:(NSRect)frame alignment:(NSTextAlignment)align;
- (CGFloat)measuredWidthOfText:(NSString *)text;
- (CGFloat)labelColumnWidthFor:(NSArray<NSString *> *)labels;
- (void)addCheckbox:(NSButton *)checkbox toBox:(NSBox *)box y:(CGFloat)y width:(CGFloat)w;
- (NSTextField *)addInfoLabel:(NSTextField *)label
                        toBox:(NSBox *)box
                        frame:(NSRect)frame
                    alignment:(NSTextAlignment)alignment;
- (NSTextField *)addPopUpRowWithLabel:(NSString *)label
                                popup:(NSPopUpButton *)popup
                                toBox:(NSBox *)box
                                    y:(CGFloat)y
                                width:(CGFloat)w
                               labelW:(CGFloat)labelW;
- (NSTextField *)addSliderRowWithLabel:(NSString *)label
                                 slider:(NSSlider *)slider
                                  value:(NSTextField *)value
                                  toBox:(NSBox *)box
                                      y:(CGFloat)y
                                  width:(CGFloat)w
                                 labelW:(CGFloat)labelW;
@end

/* The pane view. When the host window gives us a width (which is not the
   560px base we built at), re-lay out the group boxes so the left/right
   margins to the window edge stay symmetric. */
@interface EnergyMainView : NSView
{
    EnergyController *_layoutOwner;
}
@end

@implementation EnergyMainView
- (void)setFrameSize:(NSSize)newSize
{
    [super setFrameSize:newSize];
    [_layoutOwner relayoutWithWidth:newSize.width];
}
- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    if ([self window] && [self superview]) {
        /* The host window does not necessarily size the pane view to its
           content area; make it fill the box content and re-lay out so the
           left/right margins stay symmetric.  GNUstep's setFrame: bypasses
           setFrameSize:, so re-lay out explicitly here. */
        [self setFrame:[[self superview] bounds]];
        [_layoutOwner relayoutWithWidth:[self bounds].size.width];
    }
}
- (void)setLayoutOwner:(EnergyController *)owner
{
    _layoutOwner = owner;
}
@end

@implementation EnergyController

- (id)init
{
    self = [super init];
    if (self) {
        isRefreshing = YES;
        hddSleepState = NO;
        wakeNetworkState = NO;
        powerFailState = NO;
        /* The host does not release its panes when it quits, so dealloc never
           runs and the sleep inhibitor would otherwise outlive the app. */
        [[NSNotificationCenter defaultCenter]
            addObserver:self
               selector:@selector(applicationWillTerminate:)
                   name:NSApplicationWillTerminateNotification
                 object:nil];
    }
    return self;
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
    (void)notification;
    [self stopInhibitor];
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self stopInhibitor];
    [mainView release];
    [powerBox release];
    [displayBox release];
    [powerMgmtBox release];
    [sourceLabel release];
    [batteryPercentLabel release];
    [chargeLimitSlider release];
    [chargeLimitTitleLabel release];
    [chargeLimitLabel release];
    [governorPopUp release];
    [governorTitleLabel release];
    [brightnessSlider release];
    [brightnessTitleLabel release];
    [brightnessLabel release];
    [blankPopUp release];
    [preventSleepCheckbox release];
    [hddSleepCheckbox release];
    [wakeNetworkCheckbox release];
    [powerFailCheckbox release];
    [statusLabel release];
    [super dealloc];
}

#pragma mark - UI

- (NSView *)createMainView
{
    if (mainView) {
        return mainView;
    }
    const CGFloat winW = 560, winH = 440;
    const CGFloat sideMargin = METRICS_CONTENT_SIDE_MARGIN;      /* 24 */
    const CGFloat topMargin = METRICS_CONTENT_TOP_MARGIN;        /* 15 */
    const CGFloat boxGap = METRICS_SPACE_8;                      /* between group boxes */
    const CGFloat rowH = METRICS_TEXT_INPUT_FIELD_HEIGHT;        /* 22 */
    const CGFloat infoRowH = 20;          /* read-only text line */
    const CGFloat rowGap = METRICS_SPACE_8;
    const CGFloat checkboxRowH = METRICS_RADIO_BUTTON_LINE_SPACING; /* 20 */
    const CGFloat boxTitleInset = 14.0;
    /* Group-box heights sized to their content (title inset + rows +
       16px inner margin top and bottom). */
    const CGFloat powerBoxH = 126;      /* source, charge level, limit, governor */
    const CGFloat displayBoxH = 98;     /* brightness slider, blank popup */
    const CGFloat powerMgmtBoxH = 126;  /* 4 checkboxes */

    /* One label column for every row in the pane, as wide as the widest
       label in it: the controls then line up down the whole pane, and a
       longer translation widens the column instead of being clipped. */
    const CGFloat labelW = [self labelColumnWidthFor:@[PPLocalizedString(@"Charge battery up to:"),
                                                        PPLocalizedString(@"Processor Performance:"),
                                                        PPLocalizedString(@"Brightness:"),
                                                        PPLocalizedString(@"Screen blanks:")]];

    mainView = [[EnergyMainView alloc] initWithFrame:NSMakeRect(0, 0, winW, winH)];
    [(EnergyMainView *)mainView setLayoutOwner:self];
    [mainView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    CGFloat contentW = winW - 2 * sideMargin;
    CGFloat boxW = contentW;

    CGFloat y = winH - topMargin;

    /* ---- Power group box ---- */
    powerBox = [self groupBoxWithTitle:PPLocalizedString(@"Power")
                                frame:NSMakeRect(sideMargin, y - powerBoxH, boxW, powerBoxH)
                               inView:mainView];
    {
        /* The power source and the charge level share one row: both are
           read-only text, and the row the charge level used to need on its
           own is the one the charge limit now has. */
        CGFloat by = powerBoxH - boxTitleInset - METRICS_SPACE_16 - infoRowH;
        sourceLabel = [self labelWithText:@""
                                    frame:NSZeroRect
                                alignment:NSTextAlignmentLeft];
        batteryPercentLabel = [self labelWithText:@""
                                            frame:NSZeroRect
                                        alignment:NSTextAlignmentRight];
        /* Room for the widest value the label will ever hold. */
        CGFloat batteryW = [self measuredWidthOfText:PPLocalizedString(@"Battery Charge: 100%")];
        [self addInfoLabel:sourceLabel
                    toBox:powerBox
                    frame:NSMakeRect(METRICS_SPACE_16, by,
                                     boxW - 2 * METRICS_SPACE_16 - rowGap - batteryW,
                                     infoRowH)
                alignment:NSTextAlignmentLeft];
        [self addInfoLabel:batteryPercentLabel
                    toBox:powerBox
                    frame:NSMakeRect(boxW - METRICS_SPACE_16 - batteryW, by,
                                     batteryW, infoRowH)
                alignment:NSTextAlignmentRight];

        by -= rowGap + rowH;
        chargeLimitSlider = [[NSSlider alloc] initWithFrame:NSZeroRect];
        chargeLimitLabel = [[NSTextField alloc] initWithFrame:NSZeroRect];
        chargeLimitTitleLabel =
            [self addSliderRowWithLabel:PPLocalizedString(@"Charge battery up to:")
                                 slider:chargeLimitSlider
                                  value:chargeLimitLabel
                                  toBox:powerBox
                                      y:by
                                  width:boxW
                                 labelW:labelW];
        /* The start threshold has to sit below the end threshold, and the
           backend puts it a fixed number of points down, so the slider only
           offers steps that leave room for it. */
        [chargeLimitSlider setMinValue:[EnergyBackend minimumChargeLimitPercent]];
        [chargeLimitSlider setMaxValue:[EnergyBackend maximumChargeLimitPercent]];
        [chargeLimitSlider setFloatValue:kDefaultChargeLimit];
        [chargeLimitSlider setNumberOfTickMarks:11];
        [chargeLimitSlider setAllowsTickMarkValuesOnly:YES];
        [chargeLimitSlider setContinuous:YES];
        [chargeLimitSlider setTarget:self];
        [chargeLimitSlider setAction:@selector(settingChanged:)];
        [chargeLimitLabel setStringValue:
            [NSString stringWithFormat:@"%d%%", kDefaultChargeLimit]];

        by -= rowGap + rowH;
        governorPopUp = [[NSPopUpButton alloc] initWithFrame:NSZeroRect];
        governorTitleLabel =
            [self addPopUpRowWithLabel:PPLocalizedString(@"Processor Performance:")
                                 popup:governorPopUp
                                 toBox:powerBox
                                     y:by
                                 width:boxW
                                labelW:labelW];
    }
    y -= powerBoxH + boxGap;

    /* ---- Display group box ---- */
    displayBox = [self groupBoxWithTitle:PPLocalizedString(@"Display")
                                  frame:NSMakeRect(sideMargin, y - displayBoxH, boxW, displayBoxH)
                                 inView:mainView];
    {
        CGFloat by = displayBoxH - boxTitleInset - METRICS_SPACE_16 - rowH;
        brightnessSlider = [[NSSlider alloc] initWithFrame:NSZeroRect];
        brightnessLabel = [[NSTextField alloc] initWithFrame:NSZeroRect];
        brightnessTitleLabel =
            [self addSliderRowWithLabel:PPLocalizedString(@"Brightness:")
                                 slider:brightnessSlider
                                  value:brightnessLabel
                                  toBox:displayBox
                                      y:by
                                  width:boxW
                                 labelW:labelW];
        [brightnessSlider setMinValue:1];
        [brightnessSlider setMaxValue:100];
        [brightnessSlider setFloatValue:100];
        [brightnessSlider setNumberOfTickMarks:11];
        [brightnessSlider setAllowsTickMarkValuesOnly:NO];
        [brightnessSlider setContinuous:YES];
        [brightnessSlider setTarget:self];
        [brightnessSlider setAction:@selector(settingChanged:)];
        [brightnessLabel setStringValue:@"100%"];

        by -= rowGap + rowH;
        blankPopUp = [[NSPopUpButton alloc] initWithFrame:NSZeroRect];
        [[self addPopUpRowWithLabel:PPLocalizedString(@"Screen blanks:")
                             popup:blankPopUp
                             toBox:displayBox
                                 y:by
                             width:boxW
                            labelW:labelW] release];
        for (NSNumber *seconds in [EnergyBackend screenBlankChoices]) {
            [blankPopUp addItemWithTitle:[EnergyBackend titleForScreenBlankSeconds:[seconds intValue]]];
        }
    }
    y -= displayBoxH + boxGap;

    /* ---- Power Management group box ---- */
    powerMgmtBox = [self groupBoxWithTitle:PPLocalizedString(@"Power Management")
                                    frame:NSMakeRect(sideMargin, y - powerMgmtBoxH, boxW, powerMgmtBoxH)
                                   inView:mainView];
    {
        CGFloat by = powerMgmtBoxH - boxTitleInset - METRICS_SPACE_16 - checkboxRowH;
        [self addCheckbox:preventSleepCheckbox =
                   [[NSButton alloc] initWithFrame:NSZeroRect]
                    toBox:powerMgmtBox y:by width:boxW];
        [preventSleepCheckbox setButtonType:NSSwitchButton];
        [preventSleepCheckbox setTitle:PPLocalizedString(@"Prevent computer from sleeping when display is off")];
        by -= checkboxRowH;

        [self addCheckbox:hddSleepCheckbox =
                   [[NSButton alloc] initWithFrame:NSZeroRect]
                    toBox:powerMgmtBox y:by width:boxW];
        [hddSleepCheckbox setButtonType:NSSwitchButton];
        [hddSleepCheckbox setTitle:PPLocalizedString(@"Put hard disks to sleep when possible")];
        by -= checkboxRowH;

        [self addCheckbox:wakeNetworkCheckbox =
                   [[NSButton alloc] initWithFrame:NSZeroRect]
                    toBox:powerMgmtBox y:by width:boxW];
        [wakeNetworkCheckbox setButtonType:NSSwitchButton];
        [wakeNetworkCheckbox setTitle:PPLocalizedString(@"Wake for network access")];
        by -= checkboxRowH;

        [self addCheckbox:powerFailCheckbox =
                   [[NSButton alloc] initWithFrame:NSZeroRect]
                    toBox:powerMgmtBox y:by width:boxW];
        [powerFailCheckbox setButtonType:NSSwitchButton];
        [powerFailCheckbox setTitle:PPLocalizedString(@"Start up automatically after a power failure")];
    }

    /* Status label right under the last box: the host shows the pane down
       to the margin below it, and an empty line takes no room. */
    statusLabel = [self labelWithText:@""
                                frame:NSMakeRect(sideMargin,
                                                NSMinY([powerMgmtBox frame]) - 18,
                                                contentW, 18)
                              alignment:NSTextAlignmentLeft];
    [statusLabel setFont:[NSFont systemFontOfSize:10]];
    [statusLabel setAutoresizingMask:(NSViewWidthSizable | NSViewMaxYMargin)];
    [mainView addSubview:statusLabel];

    return mainView;
}

/* Re-lay out the group boxes for the given view width, keeping the
   left and right margins equal. Called whenever the host resizes the
   pane view. */
- (void)relayoutWithWidth:(CGFloat)width
{
    const CGFloat sideMargin = METRICS_CONTENT_SIDE_MARGIN;  /* 24 */
    NSRect f;

    if (powerBox) {
        f = [powerBox frame];
        f.origin.x = sideMargin;
        f.size.width = width - 2 * sideMargin;
        [powerBox setFrame:f];
    }
    if (displayBox) {
        f = [displayBox frame];
        f.origin.x = sideMargin;
        f.size.width = width - 2 * sideMargin;
        [displayBox setFrame:f];
    }
    if (powerMgmtBox) {
        f = [powerMgmtBox frame];
        f.origin.x = sideMargin;
        f.size.width = width - 2 * sideMargin;
        [powerMgmtBox setFrame:f];
    }
    if (statusLabel) {
        f = [statusLabel frame];
        f.origin.x = sideMargin;
        f.size.width = width - 2 * sideMargin;
        [statusLabel setFrame:f];
    }
}

/* Build a titled group box, top-anchored. Width is managed by
   relayoutWithWidth: so margins stay symmetric. Builders return retained
   objects so they can go straight into ivars that dealloc releases;
   callers that do not keep one release it themselves. */
- (NSBox *)groupBoxWithTitle:(NSString *)title frame:(NSRect)frame inView:(NSView *)parent
{
    NSBox *box = [[NSBox alloc] initWithFrame:frame];
    [box setTitle:title];
    [box setBoxType:NSBoxPrimary];
    [box setTitlePosition:NSAtTop];
    [box setBorderType:NSBezelBorder];
    [box setAutoresizingMask:NSViewMinYMargin];
    [parent addSubview:box];
    return box;
}

/* A plain read-only label. */
- (NSTextField *)labelWithText:(NSString *)text frame:(NSRect)frame alignment:(NSTextAlignment)align
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:frame];
    [label setStringValue:text ?: @""];
    [label setBezeled:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setDrawsBackground:NO];
    [label setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [label setAlignment:align];
    return label;
}

/* Position a checkbox in the top-left of a group box's content area.
   Width-flexible so it tracks the box. */
- (void)addCheckbox:(NSButton *)checkbox toBox:(NSBox *)box y:(CGFloat)y width:(CGFloat)w
{
    [checkbox setFrame:NSMakeRect(METRICS_SPACE_16, y, w - 2 * METRICS_SPACE_16, 18)];
    [checkbox setAutoresizingMask:NSViewWidthSizable];
    [checkbox setTarget:self];
    [checkbox setAction:@selector(settingChanged:)];
    [box addSubview:checkbox];
}

/* The width a text needs at the size the pane labels use, so a column
   sized for the text is never a guess and a longer translation shows in
   full instead of being clipped. */
- (CGFloat)measuredWidthOfText:(NSString *)text
{
    NSTextField *probe = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 1000, 20)];
    [probe setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [probe setBezeled:NO];
    [probe setEditable:NO];
    [probe setDrawsBackground:NO];
    [probe setStringValue:(text ?: @"")];
    CGFloat width = [[probe cell] cellSize].width;
    [probe release];
    return width;
}

/* The label column every row in the pane shares: as wide as the widest
   label it holds, and never narrower than the column the pane was laid out
   with, so the controls line up down the whole pane. */
- (CGFloat)labelColumnWidthFor:(NSArray<NSString *> *)labels
{
    const CGFloat minimum = 110.0;
    CGFloat widest = minimum;
    for (NSString *text in labels) {
        /* A couple of points of slack, so a label whose last glyph is a
           bearing edge is not shaved. */
        widest = MAX(widest, [self measuredWidthOfText:text] + 4.0);
    }
    return widest;
}

/* A read-only value in a group box row.  The caller gives it the room it
   should have: the rest of the row for a left-aligned value, its own
   measured width for a right-aligned one. */
- (NSTextField *)addInfoLabel:(NSTextField *)label
                        toBox:(NSBox *)box
                        frame:(NSRect)frame
                    alignment:(NSTextAlignment)alignment
{
    [label setFont:[NSFont systemFontOfSize:12]];
    [label setAlignment:alignment];
    [label setFrame:frame];
    /* Anchored to the right edge, the same way the value labels beside a
       slider are: the host resizes the box, and a right-anchored label has
       to follow the edge it is aligned to. */
    [label setAutoresizingMask:(alignment == NSTextAlignmentRight
                          ? NSViewMinXMargin
                          : NSViewWidthSizable)];
    [box addSubview:label];
    return label;
}

/* A label + pop-up row: label on the left (right aligned), pop-up
   stretching to fill the rest of the row.  Returns the label, which the
   caller keeps when it has to be greyed out with its control and releases
   when it does not. */
- (NSTextField *)addPopUpRowWithLabel:(NSString *)label
                                popup:(NSPopUpButton *)popup
                                toBox:(NSBox *)box
                                    y:(CGFloat)y
                                width:(CGFloat)w
                               labelW:(CGFloat)labelW
{
    const CGFloat pad = METRICS_SPACE_16;
    const CGFloat gap = METRICS_SPACE_8;
    const CGFloat popupW = w - 2 * pad - labelW - gap;

    NSTextField *labelField = [self labelWithText:label
                                            frame:NSMakeRect(pad, y + 1, labelW, 20)
                                        alignment:NSTextAlignmentRight];
    [labelField setAutoresizingMask:NSViewMaxXMargin];
    [box addSubview:labelField];

    [popup setFrame:NSMakeRect(pad + labelW + gap, y, popupW, 22)];
    [popup setAutoresizingMask:NSViewWidthSizable];
    [popup setTarget:self];
    [popup setAction:@selector(settingChanged:)];
    [box addSubview:popup];
    return labelField;
}

/* A label + slider + value row in a group box: label on the left (right
   aligned), slider stretching, value label on the right.  Returns the
   label, like the pop-up row above. */
- (NSTextField *)addSliderRowWithLabel:(NSString *)label
                                 slider:(NSSlider *)slider
                                  value:(NSTextField *)value
                                  toBox:(NSBox *)box
                                      y:(CGFloat)y
                                  width:(CGFloat)w
                                 labelW:(CGFloat)labelW
{
    const CGFloat pad = METRICS_SPACE_16;
    const CGFloat valueW = 50;
    const CGFloat gap = METRICS_SPACE_8;
    const CGFloat sliderW = w - 2 * pad - labelW - valueW - 2 * gap;

    NSTextField *labelField = [self labelWithText:label
                                            frame:NSMakeRect(pad, y + 1, labelW, 20)
                                        alignment:NSTextAlignmentRight];
    [labelField setAutoresizingMask:NSViewMaxXMargin];
    [box addSubview:labelField];

    [slider setFrame:NSMakeRect(pad + labelW + gap, y, sliderW, 22)];
    [slider setAutoresizingMask:NSViewWidthSizable];
    [box addSubview:slider];

    [value setFrame:NSMakeRect(pad + labelW + gap + sliderW + gap, y, valueW, 20)];
    [value setAutoresizingMask:NSViewMinXMargin];
    [value setBezeled:NO];
    [value setEditable:NO];
    [value setSelectable:NO];
    [value setDrawsBackground:NO];
    [value setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [value setAlignment:NSTextAlignmentRight];
    [box addSubview:value];
    return labelField;
}

#pragma mark - Actions

- (IBAction)settingChanged:(id)sender
{
    (void)sender;
    if (isRefreshing) {
        return;
    }
    [self applyAllSettings];
}

/* powerd reports what it has in force, so its writes are waited for and
   checked; the tools used elsewhere give no answer worth waiting for. */
- (BOOL)performWrite:(BOOL (^)(void))write
{
    if ([EnergyPMSet isAvailable]) {
        return write();
    }
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
        write();
    });
    return YES;
}

- (void)applyAllSettings
{
    if (isRefreshing) {
        return;
    }
    BOOL powerdRefused = NO;
    // -- CPU Governor --
    NSString *gov = [[governorPopUp selectedItem] representedObject];
    if (gov != nil && ![gov isEqualToString:[self readGovernor]]) {
        [self writeGovernor:gov];
    }

    // -- Charge limit --
    // Only where the kernel can act on it; the row is greyed out elsewhere,
    // and its stale value is left where it is rather than pushed at a
    // driver that has no such threshold.
    BOOL chargeLimitFailed = NO;
    if (chargeLimitAvailable) {
        int limit = [chargeLimitSlider intValue];
        [chargeLimitLabel setStringValue:[NSString stringWithFormat:@"%d%%", limit]];
        if (limit != [EnergyBackend readChargeLimitPercent]) {
            chargeLimitFailed = ![EnergyBackend setChargeLimitPercent:limit];
        }
    }

    // -- Brightness --
    int brightness = (int)[brightnessSlider intValue];
    [brightnessLabel setStringValue:[NSString stringWithFormat:@"%d%%", brightness]];
    if (brightnessAvailable) {
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
            [EnergyBackend setBrightnessPercent:brightness];
        });
    }

    // -- Screen blank --
    NSInteger blankIndex = [blankPopUp indexOfSelectedItem];
    if (blankIndex >= 0) {
        /* A delay set elsewhere may lie between two choices; it must not be
           rounded to one because some other control was used. */
        if (blankIndex != (NSInteger)[EnergyBackend screenBlankChoiceIndexForSeconds:
                                         [EnergyBackend currentScreenBlankSeconds]]
            && ![EnergyBackend setScreenBlankSeconds:
                   [[[EnergyBackend screenBlankChoices] objectAtIndex:blankIndex] intValue]]
            && [EnergyPMSet isAvailable]) {
            powerdRefused = YES;
        }
        /* With powerd an unprevented system sleeps when the display does,
           so its sleep timer moves along with the display's. */
        if ([EnergyPMSet isAvailable] && [preventSleepCheckbox isEnabled]
            && [preventSleepCheckbox state] == NSControlStateValueOff) {
            [EnergyPMSet setSystemSleepPrevented:NO];
        }
    }

    // -- Prevent sleep --
    BOOL newPrevent = ([preventSleepCheckbox state] == NSControlStateValueOn);
    if (newPrevent != preventSleepState) {
        if (![self writePreventSleep:newPrevent]) {
            powerdRefused = YES;
        }
        preventSleepState = newPrevent;
    }

    // -- Hard disk sleep --
    BOOL newHdd = ([hddSleepCheckbox state] == NSControlStateValueOn);
    if (newHdd != hddSleepState) {
        hddSleepState = newHdd;
        if (![self performWrite:^BOOL { return [EnergyBackend setHddSleep:newHdd]; }]) {
            powerdRefused = YES;
        }
    }

    // -- Wake for network --
    BOOL newWake = ([wakeNetworkCheckbox state] == NSControlStateValueOn);
    if (newWake != wakeNetworkState) {
        wakeNetworkState = newWake;
        if (![self performWrite:^BOOL { return [EnergyBackend setWakeNetwork:newWake]; }]) {
            powerdRefused = YES;
        }
    }

    // -- Power failure restart --
    BOOL newPower = ([powerFailCheckbox state] == NSControlStateValueOn);
    if (newPower != powerFailState) {
        powerFailState = newPower;
        if (![self performWrite:^BOOL { return [EnergyBackend setPowerFail:newPower]; }]) {
            powerdRefused = YES;
        }
    }

    /* Show what is in force, not what was asked for, so a canceled password
       does not leave a control claiming otherwise. */
    if (powerdRefused) {
        [self refreshFromSystem];
    }

    // -- Persist --
    [self persistSettings];
    /* A refused write is worth saying out loud: the slider shows the value
       the user asked for while the machine kept the old one, and the next
       login would ask for the same refused write again. A change that took
       effect needs no comment; the controls already show it. */
    [self updateStatus:chargeLimitFailed
        ? PPLocalizedString(@"The battery charge limit could not be changed. You may not have permission.")
        : (powerdRefused
           ? PPLocalizedString(@"The setting could not be changed. You may not have permission.")
           : nil)];
}

- (void)refreshFromSystem
{
    isRefreshing = YES;

    // -- Power source / battery --
    [self showBatteryInfo:[EnergyBackend readBatteryInfo]];

    // -- CPU Governor --
    [governorPopUp removeAllItems];
    NSArray *govs = [self availableGovernors];
    [governorPopUp setEnabled:[govs count] > 0];
    [governorTitleLabel setEnabled:[govs count] > 0];
    for (NSString *gov in govs) {
        if ([gov length] > 0) {
            [governorPopUp addItemWithTitle:[CPUGovernorBackend titleForGovernor:gov]];
            [[governorPopUp lastItem] setRepresentedObject:gov];
        }
    }
    NSString *currentGov = [self readGovernor];
    if ([currentGov length] > 0) {
        NSInteger index = [governorPopUp indexOfItemWithRepresentedObject:currentGov];
        if (index >= 0) {
            [governorPopUp selectItemAtIndex:index];
        }
    }

    // -- Brightness --
    brightnessAvailable = [EnergyBackend brightnessAvailable];
    [brightnessSlider setEnabled:brightnessAvailable];
    [brightnessTitleLabel setEnabled:brightnessAvailable];
    [brightnessLabel setEnabled:brightnessAvailable];
    int pct = brightnessAvailable ? [EnergyBackend readBrightnessPercent] : 100;
    [brightnessSlider setIntValue:pct];
    [brightnessLabel setStringValue:[NSString stringWithFormat:@"%d%%", pct]];

    // -- Screen blank (read from xset, or powerd) --
    [blankPopUp selectItemAtIndex:
        [EnergyBackend screenBlankChoiceIndexForSeconds:[EnergyBackend currentScreenBlankSeconds]]];

    // -- Power Management --
    preventSleepState = [self readPreventSleep];
    [preventSleepCheckbox setState:preventSleepState ? NSControlStateValueOn : NSControlStateValueOff];
    /* A machine powerd cannot suspend (arm64, a VM without S3) never
       sleeps, so there is nothing to prevent. */
    [preventSleepCheckbox setEnabled:![EnergyPMSet isAvailable]
                                     || [EnergyPMSet systemSleepSupported]];
    /* powerd keeps its settings itself, system-wide; what it has in force
       is what the pane shows, not a per-user copy. */
    BOOL systemKeepsSettings = [EnergyPMSet isAvailable];
    hddSleepState = systemKeepsSettings && [EnergyBackend readHddSleep];
    wakeNetworkState = systemKeepsSettings && [EnergyBackend readWakeNetwork];
    powerFailState = systemKeepsSettings && [EnergyBackend readPowerFail];
    [hddSleepCheckbox setState:hddSleepState ? NSControlStateValueOn : NSControlStateValueOff];
    [wakeNetworkCheckbox setState:wakeNetworkState ? NSControlStateValueOn : NSControlStateValueOff];
    [powerFailCheckbox setState:powerFailState ? NSControlStateValueOn : NSControlStateValueOff];
    [hddSleepCheckbox setEnabled:[EnergyBackend hddSleepAvailable]];
    [wakeNetworkCheckbox setEnabled:[EnergyBackend wakeNetworkAvailable]];
    [powerFailCheckbox setEnabled:[EnergyBackend powerFailAvailable]];

    // -- Override with persisted user defaults --
    NSNumber *savedChargeLimit = nil;
    {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        NSDictionary *persisted = [defaults persistentDomainForName:kEnergyDomain];
        if (persisted) {
            NSNumber *val;

            savedChargeLimit = [persisted objectForKey:@"chargeLimit"];

            val = [persisted objectForKey:@"brightness"];
            if (val && brightnessAvailable) {
                [brightnessSlider setIntValue:[val intValue]];
                [brightnessLabel setStringValue:[NSString stringWithFormat:@"%d%%", [val intValue]]];
            }
            val = [persisted objectForKey:@"screenBlank"];
            if (val && !systemKeepsSettings) {
                [blankPopUp selectItemAtIndex:[val intValue]];
            }

            val = [persisted objectForKey:@"preventSleep"];
            if (val && !systemKeepsSettings) {
                BOOL on = [val boolValue];
                if (on != preventSleepState) {
                    preventSleepState = on;
                    [self writePreventSleep:on];
                }
                [preventSleepCheckbox setState:on ? NSControlStateValueOn : NSControlStateValueOff];
            }
            val = [persisted objectForKey:@"hddSleep"];
            if (val && !systemKeepsSettings) {
                hddSleepState = [val boolValue];
                [hddSleepCheckbox setState:hddSleepState ? NSControlStateValueOn : NSControlStateValueOff];
            }
            val = [persisted objectForKey:@"wakeNetwork"];
            if (val && !systemKeepsSettings) {
                wakeNetworkState = [val boolValue];
                [wakeNetworkCheckbox setState:wakeNetworkState ? NSControlStateValueOn : NSControlStateValueOff];
            }
            val = [persisted objectForKey:@"powerFail"];
            if (val && !systemKeepsSettings) {
                powerFailState = [val boolValue];
                [powerFailCheckbox setState:powerFailState ? NSControlStateValueOn : NSControlStateValueOff];
            }
        }
    }

    // -- Charge limit --
    [self refreshChargeLimit:savedChargeLimit];

    isRefreshing = NO;
}

- (void)refreshChargeLimit:(NSNumber *)saved
{
    /* Offered only where the kernel can act on it - Linux, and a battery
       whose driver exposes both charge thresholds.  Everywhere else the row
       is greyed out and nothing is written down, so the login-time apply
       has no key to act on either. */
    chargeLimitAvailable = [EnergyBackend chargeLimitAvailable];
    [chargeLimitSlider setEnabled:chargeLimitAvailable];
    [chargeLimitTitleLabel setEnabled:chargeLimitAvailable];
    [chargeLimitLabel setEnabled:chargeLimitAvailable];
    if (!chargeLimitAvailable) {
        return;
    }

    /* Nothing written down yet means the user has never been offered this
       row, so the pane's own default goes in now and is remembered; from
       then on the saved value is what the machine is put back to.  A limit
       that has drifted since (another tool changed it, a firmware update
       reset it) is put back too, the same way the sleep inhibitor is. */
    int wanted = (saved != nil) ? [saved intValue] : kDefaultChargeLimit;
    [chargeLimitSlider setIntValue:wanted];
    /* Read it back, so a value hand-edited into the defaults file outside
       the slider's range is shown and saved as the range allows. */
    wanted = [chargeLimitSlider intValue];
    [chargeLimitLabel setStringValue:[NSString stringWithFormat:@"%d%%", wanted]];
    if (wanted != [EnergyBackend readChargeLimitPercent]
        && [EnergyBackend setChargeLimitPercent:wanted]) {
        [self persistChargeLimit:wanted];
    }
}

/* One key, so remembering the default the first time the pane is opened
   does not also write down every other setting the user never touched. */
- (void)persistChargeLimit:(int)percent
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *domain =
        [[defaults persistentDomainForName:kEnergyDomain] mutableCopy];
    if (domain == nil) {
        domain = [NSMutableDictionary dictionary];
    }
    [domain setObject:[NSNumber numberWithInt:percent] forKey:@"chargeLimit"];
    [defaults setPersistentDomain:domain forName:kEnergyDomain];
    [defaults synchronize];
}

- (void)persistSettings
{
    NSMutableDictionary *domain = [NSMutableDictionary dictionary];
    NSString *governor = [[governorPopUp selectedItem] representedObject];
    if (governor != nil) {
        [domain setObject:governor forKey:@"governor"];
    }
    if (brightnessAvailable) {
        [domain setObject:[NSNumber numberWithInt:[brightnessSlider intValue]] forKey:@"brightness"];
    }
    [domain setObject:[NSNumber numberWithInt:[blankPopUp indexOfSelectedItem]] forKey:@"screenBlank"];
    [domain setObject:[NSNumber numberWithBool:([preventSleepCheckbox state] == NSControlStateValueOn)] forKey:@"preventSleep"];
    [domain setObject:[NSNumber numberWithBool:([hddSleepCheckbox state] == NSControlStateValueOn)] forKey:@"hddSleep"];
    [domain setObject:[NSNumber numberWithBool:([wakeNetworkCheckbox state] == NSControlStateValueOn)] forKey:@"wakeNetwork"];
    [domain setObject:[NSNumber numberWithBool:([powerFailCheckbox state] == NSControlStateValueOn)] forKey:@"powerFail"];
    /* Only where the kernel has the thresholds: a saved limit that could
       never be applied would have the login-time apply trying, and failing,
       on every login. */
    if (chargeLimitAvailable) {
        [domain setObject:[NSNumber numberWithInt:[chargeLimitSlider intValue]] forKey:@"chargeLimit"];
    }
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setPersistentDomain:domain forName:kEnergyDomain];
    [defaults synchronize];
}

- (void)updateStatus:(NSString *)message
{
    [statusLabel setStringValue:(message ? message : @"")];
}

#pragma mark - Platform Helpers

/* The governor list/read/write logic lives in CPUGovernorBackend.m in this
 * directory, built as libCPUGovernorBackend (Libraries/CPUGovernorBackend)
 * and linked by both this pane and the Battery menu extra, so the two never
 * show a different list or use a different privilege path for the same
 * setting. */
- (NSString *)readGovernor
{
    return [CPUGovernorBackend currentGovernor];
}

- (NSArray *)availableGovernors
{
    return [CPUGovernorBackend availableGovernors];
}

- (BOOL)writeGovernor:(NSString *)gov
{
    return [CPUGovernorBackend setGovernor:gov];
}

#pragma mark - Power Management

- (BOOL)readPreventSleep
{
    if ([EnergyPMSet isAvailable]) {
        return [EnergyPMSet systemSleepSupported] && [EnergyPMSet systemSleepPrevented];
    }
    return (inhibitTask != nil && [inhibitTask isRunning]);
}

- (BOOL)writePreventSleep:(BOOL)enable
{
    /* A setting powerd keeps, rather than a lock held only while this app
       runs. */
    if ([EnergyPMSet isAvailable]) {
        return [EnergyPMSet setSystemSleepPrevented:enable];
    }
#if defined(__linux__)
    if (enable) {
        if (inhibitTask && [inhibitTask isRunning]) return YES;
        [self stopInhibitor];
        inhibitTask = [[NSTask alloc] init];
        [inhibitTask setLaunchPath:@"/usr/bin/systemd-inhibit"];
        /* The lock lives as long as the inhibited command. cat blocks on a
           pipe whose only writer is this process (NSTask children close
           inherited descriptors), so it sees EOF and releases the lock even
           when the app crashes or is killed without a termination
           notification; the next launch then cannot stack a second one. */
        [inhibitTask setStandardInput:[NSPipe pipe]];
        [inhibitTask setArguments:[NSArray arrayWithObjects:
            @"--what=sleep",
            @"--who=EnergyPreferences",
            @"--why=User preference",
            @"cat", nil]];
        [inhibitTask launch];
    } else {
        [self stopInhibitor];
    }
    return YES;
#else
    return YES;
#endif
}

- (void)stopInhibitor
{
    if (inhibitTask == nil) {
        return;
    }
    if ([inhibitTask isRunning]) {
        [inhibitTask terminate];
    }
    [inhibitTask release];
    inhibitTask = nil;
}

#pragma mark - Polling

/* A machine without a battery shows nothing about one; the power source
   line names the adapter only when the system reports it. */
- (void)showBatteryInfo:(NSDictionary *)batt
{
    NSString *source = [batt objectForKey:@"source"];
    NSString *status = [batt objectForKey:@"status"];
    int percent = [[batt objectForKey:@"percent"] intValue];

    if ([source isEqualToString:@"AC"]) {
        NSString *text = PPLocalizedString(@"Power Source: Power Adapter");
        if (percent >= 0 && [status length] > 0) {
            text = [text stringByAppendingFormat:@" (%@)", status];
        }
        [sourceLabel setStringValue:text];
    } else if ([source isEqualToString:@"Battery"]) {
        [sourceLabel setStringValue:PPLocalizedString(@"Power Source: Battery")];
    } else {
        [sourceLabel setStringValue:@""];
    }

    if (percent >= 0) {
        [batteryPercentLabel setStringValue:
            [NSString stringWithFormat:PPLocalizedString(@"Battery Charge: %d%%"), percent]];
    } else {
        [batteryPercentLabel setStringValue:@""];
    }
}

- (void)pollBattery
{
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
        NSDictionary *batt = [EnergyBackend readBatteryInfo];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self showBatteryInfo:batt];
        });
    });
}

@end
