/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ScreenshotController.h"
#import "ScreenshotActionPanel.h"
#import "AppearanceMetrics.h"

/* The two class methods of the OnDemand bundle used to install ffmpeg.
 * Every GUI app loads that bundle at run time and the class is looked up
 * by name, so the build does not depend on its header. */
@protocol ScreenshotOnDemand
+ (NSArray *)missingPackagesFromPlistAtPath:(NSString *)plistPath;
+ (BOOL)installPackagesFromPlistAtPath:(NSString *)plistPath title:(NSString *)title;
@end

/* Height of a one-line label in the 13pt system font without clipping. */
static const CGFloat kLabelHeight = 17.0;
static const CGFloat kSmallLabelHeight = 14.0;
static const CGFloat kPopUpWidth = 160.0;
/* Wide enough that the status beside the buttons can name a saved file. */
static const CGFloat kMainWindowWidth = 560.0;
static const CGFloat kSpinnerSize = 16.0;
static const CGFloat kPreferencesWidth = 320.0;

/* The countdown cannot be interrupted, so only short delays are offered. */
static const int kDelayChoices[] = { 0, 5, 10 };
static const int kDelayChoiceCount = 3;

/* orderOut: reaches the X server only once the run loop flushes, and the
 * window manager and compositor then need to repaint what the window
 * covered; capturing earlier would include our own window. */
static const NSTimeInterval kWindowHideSettleDelay = 0.3;

/* Where the frame for a screen recording first appears, until the user
 * has placed one; pixels. */
static const CGFloat kDefaultRecordingWidth = 640.0;
static const CGFloat kDefaultRecordingHeight = 400.0;
static NSString * const kRecordingAreaKey = @"ScreenRecordingArea";
static const int kFramesPerSecondChoices[] = { 10, 15, 24, 30, 60 };
static const int kFramesPerSecondChoiceCount = 5;

/* GNUstep's NSWindow does not turn Escape into cancelOperation:, so the
 * window looks at the key before anything else does. */
@interface ScreenshotMainWindow : NSWindow
@end

@implementation ScreenshotMainWindow

- (void)sendEvent:(NSEvent *)event
{
    if ([event type] == NSKeyDown
        && [[event charactersIgnoringModifiers] isEqualToString:@"\033"]) {
        [self performClose:self];
        return;
    }
    [super sendEvent:event];
}

@end

@implementation ScreenshotController

- (void)dealloc
{
    [countdownTimer invalidate];
    [countdownTimer release];
    [recordingTimer invalidate];
    [recordingTimer release];
    [recorder cancel];
    [recorder release];
    [recordingFrame close];
    [recordingFrame release];
    [recordButton release];
    [framesPerSecondPopUp release];
    [sizePopUp release];
    [pointerCheckbox release];
    [soundCheckbox release];
    [windowsHiddenForCapture release];
    [capturedImage release];
    [capturedPNG release];
    [ocrTask release];
    [ocrInputPath release];
    [statusLabel release];
    [modePopUp release];
    [delayPopUp release];
    [captureButton release];
    [progressIndicator release];
    [frameCheckbox release];
    [shadowCheckbox release];
    [actionPanel release];
    [preferencesWindow release];
    [mainWindow release];
    [super dealloc];
}

#pragma mark - User interface

- (NSTextField *)labelWithString:(NSString *)string frame:(NSRect)frame
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:frame];
    [label setStringValue:string];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setBezeled:NO];
    [label setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    // Opaque, so changing text never leaves stale glyphs behind
    [label setDrawsBackground:YES];
    [label setBackgroundColor:[NSColor windowBackgroundColor]];
    return [label autorelease];
}

- (NSButton *)buttonWithTitle:(NSString *)title action:(SEL)action frame:(NSRect)frame
{
    NSButton *button = [[NSButton alloc] initWithFrame:frame];
    [button setTitle:title];
    [button setButtonType:NSMomentaryPushInButton];
    [button setBezelStyle:NSRoundedBezelStyle];
    [button setTarget:self];
    [button setAction:action];
    return [button autorelease];
}

- (NSButton *)checkboxWithTitle:(NSString *)title state:(BOOL)state
                         action:(SEL)action frame:(NSRect)frame
{
    NSButton *checkbox = [[NSButton alloc] initWithFrame:frame];
    [checkbox setButtonType:NSSwitchButton];
    [checkbox setTitle:title];
    [checkbox setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [checkbox setState:state ? NSOnState : NSOffState];
    [checkbox setTarget:self];
    [checkbox setAction:action];
    return [checkbox autorelease];
}

- (NSMenu *)addSubmenuWithTitle:(NSString *)title toMenu:(NSMenu *)menu
{
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:NULL keyEquivalent:@""];
    NSMenu *submenu = [[NSMenu alloc] initWithTitle:title];
    [item setSubmenu:submenu];
    [menu addItem:item];
    [item release];
    return [submenu autorelease];
}

- (void)createMainMenu
{
    NSMenu *mainMenu = [[NSMenu alloc] initWithTitle:@"Screenshot"];

    NSMenu *appMenu = [self addSubmenuWithTitle:@"Screenshot" toMenu:mainMenu];
    [appMenu addItemWithTitle:NSLocalizedString(@"About Screenshot", @"")
                       action:@selector(orderFrontStandardAboutPanel:)
                keyEquivalent:@""];
    [appMenu addItem:[NSMenuItem separatorItem]];
    // The controller is not in the responder chain, so target it directly
    [[appMenu addItemWithTitle:NSLocalizedString(@"Preferences...", @"")
                        action:@selector(showPreferences:)
                 keyEquivalent:@","] setTarget:self];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:NSLocalizedString(@"Hide Screenshot", @"")
                       action:@selector(hide:) keyEquivalent:@"h"];
    [appMenu addItemWithTitle:NSLocalizedString(@"Hide Others", @"")
                       action:@selector(hideOtherApplications:) keyEquivalent:@""];
    [appMenu addItemWithTitle:NSLocalizedString(@"Show All", @"")
                       action:@selector(unhideAllApplications:) keyEquivalent:@""];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:NSLocalizedString(@"Quit Screenshot", @"")
                       action:@selector(terminate:) keyEquivalent:@"q"];

    NSMenu *editMenu = [self addSubmenuWithTitle:NSLocalizedString(@"Edit", @"") toMenu:mainMenu];
    [editMenu addItemWithTitle:NSLocalizedString(@"Cut", @"") action:@selector(cut:) keyEquivalent:@"x"];
    [editMenu addItemWithTitle:NSLocalizedString(@"Copy", @"") action:@selector(copy:) keyEquivalent:@"c"];
    [editMenu addItemWithTitle:NSLocalizedString(@"Paste", @"") action:@selector(paste:) keyEquivalent:@"v"];
    [editMenu addItemWithTitle:NSLocalizedString(@"Select All", @"") action:@selector(selectAll:) keyEquivalent:@"a"];

    NSMenu *windowMenu = [self addSubmenuWithTitle:NSLocalizedString(@"Window", @"") toMenu:mainMenu];
    [windowMenu addItemWithTitle:NSLocalizedString(@"Minimize", @"")
                          action:@selector(performMiniaturize:) keyEquivalent:@"m"];
    [windowMenu addItemWithTitle:NSLocalizedString(@"Zoom", @"")
                          action:@selector(performZoom:) keyEquivalent:@""];
    [windowMenu addItemWithTitle:NSLocalizedString(@"Close", @"")
                          action:@selector(performClose:) keyEquivalent:@"w"];

    [NSApp setMainMenu:mainMenu];
    [NSApp setWindowsMenu:windowMenu];
    [mainMenu release];
}

- (NSTextField *)rightAlignedLabel:(NSString *)string
{
    NSTextField *label = [self labelWithString:string frame:NSZeroRect];
    [label setAlignment:NSRightTextAlignment];
    [label sizeToFit];
    return label;
}

- (NSButton *)sizedButtonWithTitle:(NSString *)title action:(SEL)action
{
    NSButton *button = [self buttonWithTitle:title action:action frame:NSZeroRect];
    [button setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [button sizeToFit];
    [button setFrameSize:NSMakeSize(MAX(METRICS_BUTTON_MIN_WIDTH, ceil(NSWidth([button frame]))),
                                    METRICS_BUTTON_HEIGHT)];
    return button;
}

- (NSPopUpButton *)plainPopUpWithFrame:(NSRect)frame
{
    NSPopUpButton *popUp = [[NSPopUpButton alloc] initWithFrame:frame pullsDown:NO];
    [popUp setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    return [popUp autorelease];
}

- (void)createMainWindow
{
    CGFloat width = kMainWindowWidth;
    CGFloat height = METRICS_CONTENT_TOP_MARGIN
                   + METRICS_BUTTON_HEIGHT + METRICS_SPACE_8 + METRICS_BUTTON_HEIGHT
                   + METRICS_SPACE_20 + METRICS_BUTTON_HEIGHT
                   + METRICS_CONTENT_BOTTOM_MARGIN;

    mainWindow = [[ScreenshotMainWindow alloc] initWithContentRect:NSMakeRect(0, 0, width, height)
                                                         styleMask:NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask
                                                           backing:NSBackingStoreBuffered
                                                             defer:NO];
    [mainWindow setTitle:NSLocalizedString(@"Screenshot", nil)];
    [mainWindow setDelegate:self];
    [mainWindow setReleasedWhenClosed:NO];
    // Capturing another application deactivates us; the window must stay
    [mainWindow setHidesOnDeactivate:NO];
    NSView *content = [mainWindow contentView];

    // Labels and pop-ups form one column block centered in the window
    NSTextField *modeLabel = [self rightAlignedLabel:NSLocalizedString(@"Capture:", @"")];
    NSTextField *delayLabel = [self rightAlignedLabel:NSLocalizedString(@"Delay:", @"")];
    CGFloat labelWidth = ceil(MAX(NSWidth([modeLabel frame]), NSWidth([delayLabel frame])));
    CGFloat labelX = floor((width - (labelWidth + METRICS_SPACE_8 + kPopUpWidth)) / 2);
    CGFloat popUpX = labelX + labelWidth + METRICS_SPACE_8;
    CGFloat labelOffset = floor((METRICS_BUTTON_HEIGHT - kLabelHeight) / 2);

    CGFloat y = height - METRICS_CONTENT_TOP_MARGIN - METRICS_BUTTON_HEIGHT;
    [modeLabel setFrame:NSMakeRect(labelX, y + labelOffset, labelWidth, kLabelHeight)];
    [content addSubview:modeLabel];
    modePopUp = [[self plainPopUpWithFrame:NSMakeRect(popUpX, y, kPopUpWidth, METRICS_BUTTON_HEIGHT)] retain];
    [modePopUp addItemWithTitle:NSLocalizedString(@"Window", @"")];
    [[modePopUp lastItem] setTag:ScreenshotModeWindow];
    [modePopUp addItemWithTitle:NSLocalizedString(@"Area", @"")];
    [[modePopUp lastItem] setTag:ScreenshotModeArea];
    [modePopUp addItemWithTitle:NSLocalizedString(@"Full Screen", @"")];
    [[modePopUp lastItem] setTag:ScreenshotModeScreen];
    [content addSubview:modePopUp];

    y -= METRICS_SPACE_8 + METRICS_BUTTON_HEIGHT;
    [delayLabel setFrame:NSMakeRect(labelX, y + labelOffset, labelWidth, kLabelHeight)];
    [content addSubview:delayLabel];
    delayPopUp = [[self plainPopUpWithFrame:NSMakeRect(popUpX, y, kPopUpWidth, METRICS_BUTTON_HEIGHT)] retain];
    for (int i = 0; i < kDelayChoiceCount; i++) {
        NSString *title = kDelayChoices[i] == 0
            ? NSLocalizedString(@"None", @"No delay before the screenshot")
            : [NSString stringWithFormat:NSLocalizedString(@"%d seconds", @""), kDelayChoices[i]];
        [delayPopUp addItemWithTitle:title];
        [[delayPopUp lastItem] setTag:kDelayChoices[i]];
    }
    [content addSubview:delayPopUp];

    // Default button lower right, the secondary action to its left
    y = METRICS_CONTENT_BOTTOM_MARGIN;
    captureButton = [[self sizedButtonWithTitle:NSLocalizedString(@"Take Screenshot", @"")
                                         action:@selector(takeScreenshot:)] retain];
    [captureButton setKeyEquivalent:@"\r"];
    [captureButton setFrameOrigin:NSMakePoint(width - METRICS_CONTENT_SIDE_MARGIN - NSWidth([captureButton frame]), y)];
    [content addSubview:captureButton];

    recordButton = [[self sizedButtonWithTitle:NSLocalizedString(@"Record Area...", @"")
                                        action:@selector(recordArea:)] retain];
    [recordButton setFrameOrigin:NSMakePoint(NSMinX([captureButton frame]) - METRICS_BUTTON_HORIZ_INTERSPACE
                                             - NSWidth([recordButton frame]), y)];
    [content addSubview:recordButton];

    // Progress of a countdown or capture shows at the lower left
    CGFloat left = METRICS_CONTENT_SIDE_MARGIN;
    progressIndicator = [[NSProgressIndicator alloc] initWithFrame:
        NSMakeRect(left, y + floor((METRICS_BUTTON_HEIGHT - kSpinnerSize) / 2),
                   kSpinnerSize, kSpinnerSize)];
    [progressIndicator setStyle:NSProgressIndicatorSpinningStyle];
    [progressIndicator setDisplayedWhenStopped:NO];
    [content addSubview:progressIndicator];

    CGFloat statusX = left + kSpinnerSize + METRICS_SPACE_8;
    statusLabel = [[self labelWithString:@""
                                   frame:NSMakeRect(statusX,
                                                    y + floor((METRICS_BUTTON_HEIGHT - kSmallLabelHeight) / 2),
                                                    NSMinX([recordButton frame]) - METRICS_SPACE_12 - statusX,
                                                    kSmallLabelHeight)] retain];
    [statusLabel setFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [statusLabel setTextColor:[NSColor darkGrayColor]];
    [[statusLabel cell] setLineBreakMode:NSLineBreakByTruncatingTail];
    [content addSubview:statusLabel];

    [mainWindow center];
}

- (void)createPreferencesWindow
{
    CGFloat width = kPreferencesWidth;
    CGFloat height = METRICS_CONTENT_TOP_MARGIN + kLabelHeight + METRICS_SPACE_8
                   + 2 * METRICS_RADIO_BUTTON_LINE_SPACING
                   + METRICS_SPACE_20 + kLabelHeight
                   + 2 * (METRICS_SPACE_8 + METRICS_BUTTON_HEIGHT)
                   + METRICS_SPACE_8 + 2 * METRICS_RADIO_BUTTON_LINE_SPACING
                   + METRICS_CONTENT_BOTTOM_MARGIN;
    CGFloat left = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat contentWidth = width - 2 * METRICS_CONTENT_SIDE_MARGIN;

    preferencesWindow = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, width, height)
                                                    styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                      backing:NSBackingStoreBuffered
                                                        defer:NO];
    [preferencesWindow setTitle:NSLocalizedString(@"Screenshot Preferences", @"")];
    [preferencesWindow setReleasedWhenClosed:NO];
    [preferencesWindow setHidesOnDeactivate:NO];
    NSView *content = [preferencesWindow contentView];

    CGFloat y = height - METRICS_CONTENT_TOP_MARGIN - kLabelHeight;
    NSTextField *hint = [self labelWithString:NSLocalizedString(@"These options apply to Window screenshots.", @"")
                                        frame:NSMakeRect(left, y, contentWidth, kLabelHeight)];
    [hint setFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [content addSubview:hint];

    y -= METRICS_SPACE_8 + METRICS_RADIO_BUTTON_LINE_SPACING;
    frameCheckbox = [[self checkboxWithTitle:NSLocalizedString(@"Include window title", @"")
                                      state:[ScreenshotPreferences includeWindowFrame]
                                     action:@selector(toggleIncludeFrame:)
                                      frame:NSMakeRect(left, y, contentWidth, METRICS_RADIO_BUTTON_SIZE)] retain];
    [content addSubview:frameCheckbox];

    y -= METRICS_RADIO_BUTTON_LINE_SPACING;
    shadowCheckbox = [[self checkboxWithTitle:NSLocalizedString(@"Include shadow", @"")
                                       state:[ScreenshotPreferences includeWindowShadow]
                                      action:@selector(toggleIncludeShadow:)
                                       frame:NSMakeRect(left, y, contentWidth, METRICS_RADIO_BUTTON_SIZE)] retain];
    [content addSubview:shadowCheckbox];

    [self addRecordingPreferencesTo:content below:y left:left width:contentWidth];

    [preferencesWindow center];
}

- (NSPopUpButton *)popUpWithTitles:(NSArray *)titles selected:(NSInteger)index frame:(NSRect)frame
{
    NSPopUpButton *popUp = [[NSPopUpButton alloc] initWithFrame:frame pullsDown:NO];
    [popUp addItemsWithTitles:titles];
    [popUp selectItemAtIndex:index];
    [popUp setTarget:self];
    [popUp setAction:@selector(recordingOptionChanged:)];
    return [popUp autorelease];
}

- (void)addRecordingPreferencesTo:(NSView *)content below:(CGFloat)top
                             left:(CGFloat)left width:(CGFloat)contentWidth
{
    ScreenRecordingOptions *options = [ScreenRecordingOptions optionsFromDefaults];

    CGFloat y = top - METRICS_SPACE_20 - kLabelHeight;
    NSTextField *hint = [self labelWithString:NSLocalizedString(@"These options apply to screen recordings.", @"")
                                        frame:NSMakeRect(left, y, contentWidth, kLabelHeight)];
    [hint setFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [content addSubview:hint];

    NSTextField *rateLabel = [self labelWithString:NSLocalizedString(@"Frames per second:", @"")
                                             frame:NSZeroRect];
    NSTextField *sizeLabel = [self labelWithString:NSLocalizedString(@"Size:", @"") frame:NSZeroRect];
    [rateLabel sizeToFit];
    [sizeLabel sizeToFit];
    [rateLabel setAlignment:NSRightTextAlignment];
    [sizeLabel setAlignment:NSRightTextAlignment];
    // Both pop-ups start where the longer label ends
    CGFloat labelWidth = ceil(MAX(NSWidth([rateLabel frame]), NSWidth([sizeLabel frame])));
    CGFloat popUpX = left + labelWidth + METRICS_SPACE_8;
    CGFloat popUpWidth = left + contentWidth - popUpX;
    CGFloat labelOffset = floor((METRICS_BUTTON_HEIGHT - kLabelHeight) / 2);

    NSMutableArray *rates = [NSMutableArray array];
    NSInteger rateIndex = 0;
    for (int i = 0; i < kFramesPerSecondChoiceCount; i++) {
        [rates addObject:[NSString stringWithFormat:@"%d", kFramesPerSecondChoices[i]]];
        if (kFramesPerSecondChoices[i] == [options framesPerSecond])
            rateIndex = i;
    }
    y -= METRICS_SPACE_8 + METRICS_BUTTON_HEIGHT;
    [rateLabel setFrame:NSMakeRect(left, y + labelOffset, labelWidth, kLabelHeight)];
    [content addSubview:rateLabel];
    framesPerSecondPopUp = [[self popUpWithTitles:rates selected:rateIndex
                                            frame:NSMakeRect(popUpX, y, popUpWidth, METRICS_BUTTON_HEIGHT)] retain];
    [content addSubview:framesPerSecondPopUp];

    y -= METRICS_SPACE_8 + METRICS_BUTTON_HEIGHT;
    [sizeLabel setFrame:NSMakeRect(left, y + labelOffset, labelWidth, kLabelHeight)];
    [content addSubview:sizeLabel];
    NSArray *sizes = [NSArray arrayWithObjects:NSLocalizedString(@"Full Size", @""),
                      NSLocalizedString(@"Half Size", @""), NSLocalizedString(@"One Third", @""), nil];
    sizePopUp = [[self popUpWithTitles:sizes selected:MAX(0, MIN(2, [options downscale] - 1))
                                 frame:NSMakeRect(popUpX, y, popUpWidth, METRICS_BUTTON_HEIGHT)] retain];
    [content addSubview:sizePopUp];

    y -= METRICS_SPACE_8 + METRICS_RADIO_BUTTON_LINE_SPACING;
    pointerCheckbox = [[self checkboxWithTitle:NSLocalizedString(@"Show the pointer", @"")
                                        state:[options showsPointer]
                                       action:@selector(recordingOptionChanged:)
                                        frame:NSMakeRect(left, y, contentWidth, METRICS_RADIO_BUTTON_SIZE)] retain];
    [content addSubview:pointerCheckbox];

    y -= METRICS_RADIO_BUTTON_LINE_SPACING;
    soundCheckbox = [[self checkboxWithTitle:NSLocalizedString(@"Record sound (WebM and MP4)", @"")
                                      state:[options recordsSound]
                                     action:@selector(recordingOptionChanged:)
                                      frame:NSMakeRect(left, y, contentWidth, METRICS_RADIO_BUTTON_SIZE)] retain];
    [content addSubview:soundCheckbox];
}

- (void)setStatus:(NSString *)status
{
    [statusLabel setStringValue:status];
    // The line is truncated when long; the tooltip shows all of it
    [statusLabel setToolTip:[status length] > 0 ? status : nil];
}

- (void)setBusy:(BOOL)busy
{
    [modePopUp setEnabled:!busy];
    [delayPopUp setEnabled:!busy];
    [captureButton setEnabled:!busy];
    [recordButton setEnabled:!busy];
    if (busy)
        [progressIndicator startAnimation:self];
    else
        [progressIndicator stopAnimation:self];
}

- (void)runAlertWithTitle:(NSString *)title message:(NSString *)message
{
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:title];
    [alert setInformativeText:message];
    [alert setAlertStyle:NSWarningAlertStyle];
    [alert runModal];
    [alert release];
}

#pragma mark - Application and window delegate

- (void)applicationWillFinishLaunching:(NSNotification *)notification
{
    [self createMainMenu];
    [self createMainWindow];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    [mainWindow makeKeyAndOrderFront:self];
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
    if ([ocrTask isRunning])
        [ocrTask terminate];
    [recorder cancel];
    if (ocrInputPath)
        [[NSFileManager defaultManager] removeItemAtPath:ocrInputPath error:NULL];
    x11_cleanup();
}

- (void)windowWillClose:(NSNotification *)notification
{
    [NSApp terminate:self];
}

#pragma mark - Actions

- (IBAction)takeScreenshot:(id)sender
{
    [self beginCaptureWithMode:(ScreenshotMode)[modePopUp selectedTag]];
}

- (IBAction)showPreferences:(id)sender
{
    if (!preferencesWindow)
        [self createPreferencesWindow];
    [preferencesWindow makeKeyAndOrderFront:self];
}

- (IBAction)toggleIncludeFrame:(id)sender
{
    [ScreenshotPreferences setIncludeWindowFrame:[sender state] == NSOnState];
}

- (IBAction)toggleIncludeShadow:(id)sender
{
    [ScreenshotPreferences setIncludeWindowShadow:[sender state] == NSOnState];
}

- (IBAction)recordingOptionChanged:(id)sender
{
    ScreenRecordingOptions *options = [ScreenRecordingOptions optionsFromDefaults];
    NSInteger rate = [framesPerSecondPopUp indexOfSelectedItem];
    if (rate >= 0 && rate < kFramesPerSecondChoiceCount)
        [options setFramesPerSecond:kFramesPerSecondChoices[rate]];
    [options setDownscale:(int)[sizePopUp indexOfSelectedItem] + 1];
    [options setShowsPointer:[pointerCheckbox state] == NSOnState];
    [options setRecordsSound:[soundCheckbox state] == NSOnState];
    [options saveToDefaults];
}

#pragma mark - Capture flow

- (int)delaySeconds
{
    return (int)[delayPopUp selectedTag];
}

- (void)beginCaptureWithMode:(ScreenshotMode)mode
{
    pendingMode = mode;
    remainingDelay = [self delaySeconds];
    [self setBusy:YES];

    if (remainingDelay == 0) {
        [self hideWindowsAndCapture];
        return;
    }

    // Out of the way at once: the delay is for setting up what is to be
    // captured, which the Screenshot window would otherwise cover
    [self hideWindows];
    [self showCountdown];
    countdownTimer = [[NSTimer timerWithTimeInterval:1.0
                                              target:self
                                            selector:@selector(countdownTick:)
                                            userInfo:nil
                                             repeats:YES] retain];
    // Keep counting while a menu is being tracked
    [[NSRunLoop currentRunLoop] addTimer:countdownTimer forMode:NSDefaultRunLoopMode];
    [[NSRunLoop currentRunLoop] addTimer:countdownTimer forMode:NSEventTrackingRunLoopMode];
}

- (void)showCountdown
{
    [self setStatus:[NSString stringWithFormat:
        NSLocalizedString(@"Screenshot in %d seconds...", @""), remainingDelay]];
}

- (void)countdownTick:(NSTimer *)timer
{
    remainingDelay--;
    if (remainingDelay > 0) {
        [self showCountdown];
        return;
    }
    [countdownTimer invalidate];
    [countdownTimer release];
    countdownTimer = nil;
    [self hideWindowsAndCapture];
}

// Hides the visible windows until the capture is done; a second call (the
// countdown hid them already) adds none
- (void)hideWindows
{
    NSMutableArray *visible = [NSMutableArray array];
    if ([mainWindow isVisible])
        [visible addObject:mainWindow];
    if ([preferencesWindow isVisible])
        [visible addObject:preferencesWindow];
    [visible makeObjectsPerformSelector:@selector(orderOut:) withObject:nil];
    if (windowsHiddenForCapture == nil)
        windowsHiddenForCapture = [visible retain];
    else
        [windowsHiddenForCapture addObjectsFromArray:visible];
}

- (void)hideWindowsAndCapture
{
    [self hideWindows];

    [self setStatus:NSLocalizedString(@"Taking screenshot...", @"")];
    [self performSelector:@selector(performCapture)
               withObject:nil
               afterDelay:kWindowHideSettleDelay];
}

- (void)restoreHiddenWindows
{
    [windowsHiddenForCapture makeObjectsPerformSelector:@selector(orderFront:) withObject:nil];
    [windowsHiddenForCapture release];
    windowsHiddenForCapture = nil;
    [NSApp activateIgnoringOtherApps:YES];
    [mainWindow makeKeyAndOrderFront:nil];
}

- (void)performCapture
{
    CaptureStatus status;
    NSBitmapImageRep *image = [ScreenshotCapture captureWithMode:pendingMode
                                                    includeFrame:[ScreenshotPreferences includeWindowFrame]
                                                   includeShadow:[ScreenshotPreferences includeWindowShadow]
                                                          status:&status];
    if (image)
        [ScreenshotCapture flashScreen];

    [self restoreHiddenWindows];
    [self setBusy:NO];

    if (status == CaptureStatusCancelled) {
        [self setStatus:NSLocalizedString(@"Screenshot canceled", @"")];
        return;
    }
    if (!image) {
        [self setStatus:NSLocalizedString(@"Failed to capture screenshot", @"")];
        [self runAlertWithTitle:NSLocalizedString(@"Screenshot Failed", @"")
                        message:[ScreenshotCapture messageForStatus:status]];
        return;
    }

    [capturedImage release];
    capturedImage = [image retain];
    [capturedPNG release];
    capturedPNG = nil;
    [self setStatus:[NSString stringWithFormat:
        NSLocalizedString(@"Screenshot captured (%d x %d)", @""),
        (int)[image pixelsWide], (int)[image pixelsHigh]]];
    [self offerCapturedImage];
}

- (void)offerCapturedImage
{
    // Kept for reuse: releasing the panel after each modal session crashed
    // the next capture once a save panel had been shown in between
    if (!actionPanel)
        actionPanel = [[ScreenshotActionPanel alloc] init];
    switch ([actionPanel runModal]) {
    case ScreenshotActionSave:
        [self saveCapturedImage];
        break;
    case ScreenshotActionCopy:
        [self copyCapturedImage];
        break;
    case ScreenshotActionRecognizeText:
        [self recognizeTextInCapturedImage];
        break;
    case ScreenshotActionCancel:
        [self setStatus:@""];
        break;
    }
}

#pragma mark - Using the captured image

- (NSData *)capturedPNG
{
    if (!capturedPNG)
        capturedPNG = [[ScreenshotCapture PNGDataForImageRep:capturedImage] retain];
    return capturedPNG;
}

- (void)saveCapturedImage
{
    NSString *defaultPath = [ScreenshotCapture defaultFilePath];
    NSSavePanel *panel = [NSSavePanel savePanel];
    [panel setAllowedFileTypes:[NSArray arrayWithObject:@"png"]];
    [panel setCanCreateDirectories:YES];
    if ([panel runModalForDirectory:[defaultPath stringByDeletingLastPathComponent]
                               file:[defaultPath lastPathComponent]] != NSOKButton) {
        [self setStatus:NSLocalizedString(@"Save canceled", @"")];
        return;
    }

    NSString *path = [panel filename];
    NSData *png = [self capturedPNG];
    NSError *error = nil;
    if (!png) {
        [self runAlertWithTitle:NSLocalizedString(@"Save Failed", @"")
                        message:NSLocalizedString(@"The screenshot could not be converted to PNG.", @"")];
        return;
    }
    if (![png writeToFile:path options:NSDataWritingAtomic error:&error]) {
        [self runAlertWithTitle:NSLocalizedString(@"Save Failed", @"")
                        message:[error localizedDescription]];
        return;
    }
    [self setStatus:[NSString stringWithFormat:NSLocalizedString(@"Saved to %@", @""),
                     [path lastPathComponent]]];
}

- (void)copyCapturedImage
{
    NSData *png = [self capturedPNG];
    NSPasteboard *pasteboard = [NSPasteboard generalPasteboard];
    [pasteboard declareTypes:[NSArray arrayWithObject:NSPasteboardTypePNG] owner:nil];
    if (!png || ![pasteboard setData:png forType:NSPasteboardTypePNG]) {
        [self runAlertWithTitle:NSLocalizedString(@"Copy Failed", @"")
                        message:NSLocalizedString(@"The screenshot could not be put on the clipboard.", @"")];
        return;
    }
    [self setStatus:NSLocalizedString(@"Screenshot copied to clipboard", @"")];
}

- (NSString *)pathForTool:(NSString *)name
{
    NSString *searchPath = [[[NSProcessInfo processInfo] environment] objectForKey:@"PATH"];
    for (NSString *directory in [searchPath componentsSeparatedByString:@":"]) {
        NSString *path = [directory stringByAppendingPathComponent:name];
        if ([[NSFileManager defaultManager] isExecutableFileAtPath:path])
            return path;
    }
    return nil;
}

- (void)recognizeTextInCapturedImage
{
    NSString *tesseract = [self pathForTool:@"tesseract"];
    if (!tesseract) {
        [self setStatus:NSLocalizedString(@"Text recognition needs tesseract", @"")];
        [self runAlertWithTitle:NSLocalizedString(@"Tesseract Not Found", @"")
                        message:NSLocalizedString(@"Install tesseract with your package manager:\n\n"
                                                  @"Debian/Ubuntu: sudo apt install tesseract-ocr\n"
                                                  @"Arch: sudo pacman -S tesseract\n"
                                                  @"FreeBSD: sudo pkg install tesseract\n"
                                                  @"OpenBSD: doas pkg_add tesseract", @"")];
        return;
    }

    NSData *png = [self capturedPNG];
    NSString *input = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"Screenshot-OCR-%@.png",
         [[NSProcessInfo processInfo] globallyUniqueString]]];
    if (!png || ![png writeToFile:input atomically:YES]) {
        [self runAlertWithTitle:NSLocalizedString(@"Text Recognition Failed", @"")
                        message:NSLocalizedString(@"The screenshot could not be written to a temporary file.", @"")];
        return;
    }

    NSPipe *output = [NSPipe pipe];
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:tesseract];
    [task setArguments:[NSArray arrayWithObjects:input, @"stdout", nil]];
    [task setStandardOutput:output];
    [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    @try {
        [task launch];
    } @catch (NSException *exception) {
        [task release];
        [[NSFileManager defaultManager] removeItemAtPath:input error:NULL];
        [self runAlertWithTitle:NSLocalizedString(@"Text Recognition Failed", @"")
                        message:[exception reason]];
        return;
    }

    ocrTask = task;
    ocrInputPath = [input retain];
    [self setBusy:YES];
    [self setStatus:NSLocalizedString(@"Recognizing text...", @"")];

    // Read in the background: a synchronous read would freeze the window
    // for as long as tesseract runs
    NSFileHandle *reader = [output fileHandleForReading];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(textRecognitionDidFinish:)
                                                 name:NSFileHandleReadToEndOfFileCompletionNotification
                                               object:reader];
    [reader readToEndOfFileInBackgroundAndNotify];
}

- (void)textRecognitionDidFinish:(NSNotification *)notification
{
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:NSFileHandleReadToEndOfFileCompletionNotification
                                                  object:[notification object]];
    NSData *data = [[notification userInfo] objectForKey:NSFileHandleNotificationDataItem];

    // Output reached end of file, so the process is exiting and this is brief
    [ocrTask waitUntilExit];
    int exitStatus = [ocrTask terminationStatus];
    [ocrTask release];
    ocrTask = nil;
    [[NSFileManager defaultManager] removeItemAtPath:ocrInputPath error:NULL];
    [ocrInputPath release];
    ocrInputPath = nil;
    [self setBusy:NO];

    if (exitStatus != 0) {
        [self setStatus:NSLocalizedString(@"Text recognition failed", @"")];
        [self runAlertWithTitle:NSLocalizedString(@"Text Recognition Failed", @"")
                        message:[NSString stringWithFormat:
                            NSLocalizedString(@"tesseract exited with status %d.", @""), exitStatus]];
        return;
    }

    // tesseract ends its output with a form feed besides newlines
    NSMutableCharacterSet *trim = [[[NSCharacterSet whitespaceAndNewlineCharacterSet] mutableCopy] autorelease];
    [trim addCharactersInString:@"\f"];
    NSString *text = [[[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease]
                      stringByTrimmingCharactersInSet:trim];
    if ([text length] == 0) {
        [self setStatus:NSLocalizedString(@"No text found in the screenshot", @"")];
        return;
    }

    NSPasteboard *pasteboard = [NSPasteboard generalPasteboard];
    [pasteboard declareTypes:[NSArray arrayWithObject:NSStringPboardType] owner:nil];
    if (![pasteboard setString:text forType:NSStringPboardType]) {
        [self runAlertWithTitle:NSLocalizedString(@"Copy Failed", @"")
                        message:NSLocalizedString(@"The text could not be put on the clipboard.", @"")];
        return;
    }
    [self setStatus:[NSString stringWithFormat:
        NSLocalizedString(@"Recognized text copied to clipboard (%lu characters)", @""),
        (unsigned long)[text length]]];
}

#pragma mark - Screen recording

- (NSRect)initialRecordingArea
{
    NSRect screen = [[[NSScreen screens] objectAtIndex:0] frame];
    NSString *saved = [[NSUserDefaults standardUserDefaults] stringForKey:kRecordingAreaKey];
    NSRect area = saved ? NSRectFromString(saved) : NSZeroRect;
    if (NSIsEmptyRect(area) || !NSContainsRect(screen, area))
        area = NSMakeRect(floor(NSMidX(screen) - kDefaultRecordingWidth / 2),
                          floor(NSMidY(screen) - kDefaultRecordingHeight / 2),
                          kDefaultRecordingWidth, kDefaultRecordingHeight);
    return area;
}

/* Offers to install ffmpeg the way every other app installs what it
 * needs; only where that is not possible does it say how to do it by hand.
 * YES once ffmpeg can be found. */
- (BOOL)installRecordingSoftware
{
    NSString *plist = [[NSBundle mainBundle] pathForResource:@"Dependencies-Recording"
                                                      ofType:@"plist"];
    Class<ScreenshotOnDemand> onDemand =
        (Class<ScreenshotOnDemand>)NSClassFromString(@"OnDemand");
    if (plist != nil && onDemand != Nil
        && [[onDemand missingPackagesFromPlistAtPath:plist] count] > 0) {
        [onDemand installPackagesFromPlistAtPath:plist
                                           title:NSLocalizedString(@"Screen recording", @"")];
        return [ScreenRecorder ffmpegPath] != nil;
    }
    [self runAlertWithTitle:NSLocalizedString(@"Screen recording needs ffmpeg.", @"")
                    message:NSLocalizedString(@"Install the ffmpeg package with your package manager, then try again.", @"")];
    return NO;
}

- (IBAction)recordArea:(id)sender
{
    if (![ScreenRecorder ffmpegPath] && ![self installRecordingSoftware]) {
        return;
    }
    [self setBusy:YES];
    [mainWindow orderOut:nil];
    [preferencesWindow orderOut:nil];
    recordingFrame = [[RecordingFrame alloc] initWithArea:[self initialRecordingArea]
                                                   format:[[ScreenRecordingOptions optionsFromDefaults] format]
                                                 delegate:self];
    [recordingFrame show];
}

- (void)stopRecordingTimer
{
    [recordingTimer invalidate];
    [recordingTimer release];
    recordingTimer = nil;
}

- (void)startRecordingTimerWithSelector:(SEL)selector interval:(NSTimeInterval)interval
{
    [self stopRecordingTimer];
    recordingTimer = [[NSTimer timerWithTimeInterval:interval target:self selector:selector
                                            userInfo:nil repeats:YES] retain];
    // Keeps ticking while the format pop-up or a menu is tracked
    [[NSRunLoop currentRunLoop] addTimer:recordingTimer forMode:NSDefaultRunLoopMode];
    [[NSRunLoop currentRunLoop] addTimer:recordingTimer forMode:NSEventTrackingRunLoopMode];
}

- (void)finishRecordingSession
{
    [self stopRecordingTimer];
    [[NSUserDefaults standardUserDefaults] setObject:NSStringFromRect([recordingFrame area])
                                              forKey:kRecordingAreaKey];
    [recordingFrame close];
    [recordingFrame autorelease];
    recordingFrame = nil;
    [recorder autorelease];
    recorder = nil;
    [self setBusy:NO];
    [NSApp activateIgnoringOtherApps:YES];
    [mainWindow makeKeyAndOrderFront:nil];
}

- (void)recordingFrameRecord:(RecordingFrame *)frame
{
    recordingCountdown = [self delaySeconds];
    if (recordingCountdown == 0) {
        [self startRecording];
        return;
    }
    [recordingFrame setRecordingState:RecordingFrameCountingDown];
    [recordingFrame showCountdown:recordingCountdown];
    [self startRecordingTimerWithSelector:@selector(recordingCountdownTick:) interval:1.0];
}

- (void)recordingCountdownTick:(NSTimer *)timer
{
    recordingCountdown--;
    if (recordingCountdown > 0) {
        [recordingFrame showCountdown:recordingCountdown];
        return;
    }
    [self stopRecordingTimer];
    [self startRecording];
}

- (void)startRecording
{
    NSString *message = nil;
    [recorder release];
    recorder = [[ScreenRecorder alloc] initWithOptions:[ScreenRecordingOptions optionsFromDefaults]
                                                  area:[recordingFrame rootArea]
                                              delegate:self];
    if (![recorder startReturningError:&message]) {
        [recorder release];
        recorder = nil;
        [recordingFrame setRecordingState:RecordingFrameIdle];
        [self runAlertWithTitle:NSLocalizedString(@"Recording Failed", @"") message:message];
        return;
    }
    [recordingFrame setRecordingState:RecordingFrameRecording];
    [recordingFrame showElapsedTime:0];
    [self startRecordingTimerWithSelector:@selector(recordingTick:) interval:0.5];
}

- (void)recordingTick:(NSTimer *)timer
{
    [recordingFrame showElapsedTime:[recorder elapsedTime]];
}

- (void)recordingFrameStop:(RecordingFrame *)frame
{
    [self stopRecordingTimer];
    if (!recorder) {
        // Stopped during the countdown: nothing was recorded yet
        [recordingFrame setRecordingState:RecordingFrameIdle];
        return;
    }
    [recordingFrame setRecordingState:RecordingFrameSaving];
    [recorder stop];
}

- (void)recordingFrameCancel:(RecordingFrame *)frame
{
    [recorder cancel];
    [self finishRecordingSession];
    [self setStatus:NSLocalizedString(@"Recording canceled", @"")];
}

- (void)recordingFrame:(RecordingFrame *)frame didChooseFormat:(ScreenRecordingFormat)format
{
    ScreenRecordingOptions *options = [ScreenRecordingOptions optionsFromDefaults];
    [options setFormat:format];
    [options saveToDefaults];
}

- (void)screenRecorderIsConverting:(ScreenRecorder *)aRecorder
{
    [recordingFrame setRecordingState:RecordingFrameSaving];
}

- (void)screenRecorder:(ScreenRecorder *)aRecorder didFailWithMessage:(NSString *)message
{
    [self stopRecordingTimer];
    [recorder autorelease];
    recorder = nil;
    [recordingFrame setRecordingState:RecordingFrameIdle];
    [self runAlertWithTitle:NSLocalizedString(@"Recording Failed", @"") message:message];
}

- (void)screenRecorder:(ScreenRecorder *)aRecorder didFinishWithFile:(NSString *)path
{
    NSString *extension = [path pathExtension];
    NSString *name = [ScreenRecordingOptions defaultFileNameForDate:[NSDate date] extension:extension];
    NSString *directory = [[ScreenshotCapture defaultFilePath] stringByDeletingLastPathComponent];

    [recorder retain];
    [self finishRecordingSession];

    NSSavePanel *panel = [NSSavePanel savePanel];
    [panel setAllowedFileTypes:[NSArray arrayWithObject:extension]];
    [panel setCanCreateDirectories:YES];
    if ([panel runModalForDirectory:directory file:name] != NSOKButton) {
        [aRecorder discardFile];
        [aRecorder release];
        [self setStatus:NSLocalizedString(@"Recording discarded", @"")];
        return;
    }

    NSString *target = [panel filename];
    NSFileManager *manager = [NSFileManager defaultManager];
    NSError *error = nil;
    [manager removeItemAtPath:target error:NULL];
    BOOL moved = [manager moveItemAtPath:path toPath:target error:&error];
    [aRecorder discardFile];
    [aRecorder release];
    if (!moved) {
        [self runAlertWithTitle:NSLocalizedString(@"Save Failed", @"")
                        message:[error localizedDescription]];
        return;
    }
    [self setStatus:[NSString stringWithFormat:NSLocalizedString(@"Saved to %@", @""),
                     [target lastPathComponent]]];
}

@end
