/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


#import "DisplayController.h"
#import "DisplayView.h"
#import "X11DisplayManager.h"
#import "DisplayLayout.h"
#import "DisplayArrangement.h"
#import "DisplayConfiguration.h"
#import "AppearanceMetrics.h"
#import <math.h>

@class DisplayController;

/* The pane view. When the host window gives us a width (which is not the
   560px base we built at), re-lay out the group boxes so the left/right
   margins to the window edge stay symmetric. */
@interface DisplayMainView : NSView
{
    DisplayController *_layoutOwner;
}
@end

@implementation DisplayMainView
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
- (void)setLayoutOwner:(DisplayController *)owner
{
    _layoutOwner = owner;
}
@end

/* Display, resolution, scale and mirror rows. */
static const CGFloat DisplaySettingsBoxHeight = 156;
static const int DisplayRevertSeconds = 15;
static NSString * const DisplayConfigToolPath = @"/System/Library/Tools/displayconfig";

static NSInteger dialogIDCounter = 0;
static NSMutableDictionary *activeDialogsByID = nil;

@interface DisplayController ()
/* Layout helpers (HIG group boxes and rows). */
- (NSBox *)groupBoxWithTitle:(NSString *)title frame:(NSRect)frame inView:(NSView *)parent;
- (NSTextField *)labelWithText:(NSString *)text frame:(NSRect)frame alignment:(NSTextAlignment)align;
- (void)addCheckbox:(NSButton *)checkbox toBox:(NSBox *)box y:(CGFloat)y width:(CGFloat)w;
- (void)addPopUpRowWithLabel:(NSString *)label
                      popup:(NSPopUpButton *)popup
                      toBox:(NSBox *)box
                          y:(CGFloat)y
                      width:(CGFloat)w;
@end

@implementation DisplayController

- (id)init
{
    self = [super init];
    if (self) {
        x11 = [[X11DisplayManager alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [layout release];
    [selectedOutputName release];
    [displayView release];
    [mainView release];
    [outputPopup release];
    [resolutionPopup release];
    [scalePopup release];
    [statusLabel release];
    [mirrorDisplaysCheckbox release];
    [x11 release];
    [super dealloc];
}

- (NSView *)createMainView
{
    if (mainView) {
        return mainView;
    }
    
    // Check if X11 RANDR is available before creating the view
    if (![x11 isAvailable]) {
        NSDebugLog(@"DisplayController: Cannot create main view - X11 not available");
        
        // Create a simple error view
        mainView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 500, 320)];
        
        NSTextField *errorLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 140, 460, 40)];
        [errorLabel setStringValue:@"Display configuration is not available.\nThe X11 RANDR extension is required."];
        [errorLabel setBezeled:NO];
        [errorLabel setDrawsBackground:NO];
        [errorLabel setEditable:NO];
        [errorLabel setSelectable:NO];
        [errorLabel setFont:[NSFont systemFontOfSize:14]];
        [errorLabel setAlignment:NSCenterTextAlignment];
        [mainView addSubview:errorLabel];
        [errorLabel release];
        
        return mainView;
    }
    
    NSDebugLog(@"DisplayController: Creating main view with X11 RANDR available");
    
    const CGFloat winW = 560, winH = 440;
    const CGFloat sideMargin = METRICS_CONTENT_SIDE_MARGIN;      /* 24 */
    const CGFloat topMargin = METRICS_CONTENT_TOP_MARGIN;        /* 15 */
    const CGFloat bottomMargin = METRICS_SPACE_12;               /* under bottom controls */
    const CGFloat boxGap = METRICS_SPACE_8;                      /* between group boxes */
    const CGFloat rowH = METRICS_TEXT_INPUT_FIELD_HEIGHT;        /* 22 */
    const CGFloat checkboxRowH = METRICS_RADIO_BUTTON_LINE_SPACING; /* 20 */
    const CGFloat boxTitleInset = 14.0;
    const CGFloat arrangeBoxH = 230;      /* arrangement view */
    const CGFloat settingsBoxH = DisplaySettingsBoxHeight;

    mainView = [[DisplayMainView alloc] initWithFrame:NSMakeRect(0, 0, winW, winH)];
    [(DisplayMainView *)mainView setLayoutOwner:self];
    [mainView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    CGFloat contentW = winW - 2 * sideMargin;
    CGFloat boxW = contentW;

    CGFloat y = winH - topMargin;

    /* ---- Arrangement view directly on the pane (single item, no box) ---- */
    {
        /* No autoresizing mask: GNUstep's +5px contentView quirk would otherwise
           make this view track the inflated size and misalign its right edge
           with the box below. relayoutWithWidth: sets its width explicitly. */
        displayView = [[DisplayView alloc] initWithFrame:
            NSMakeRect(sideMargin, y - arrangeBoxH, boxW, arrangeBoxH)];
        [displayView setController:self];
        [mainView addSubview:displayView];
    }
    y -= arrangeBoxH + boxGap;

    /* ---- Display Settings group box ---- */
    settingsBox = [self groupBoxWithTitle:@"Display Settings"
                                   frame:NSMakeRect(sideMargin, y - settingsBoxH, boxW, settingsBoxH)
                                  inView:mainView];
    {
        const CGFloat rowsW = boxW;
        CGFloat top = settingsBoxH - boxTitleInset - METRICS_SPACE_16;
        CGFloat by = top - rowH;

        /* Mirrored outputs lie on top of each other in the arrangement, so
         * the hidden one could not be picked there. */
        [self addPopUpRowWithLabel:@"Display:"
                            popup:outputPopup =
                            [[NSPopUpButton alloc] initWithFrame:NSZeroRect]
                            toBox:settingsBox y:by width:rowsW];
        [outputPopup setTarget:self];
        [outputPopup setAction:@selector(outputChanged:)];
        by -= METRICS_SPACE_8 + rowH;

        [self addPopUpRowWithLabel:@"Resolution:"
                            popup:resolutionPopup =
                            [[NSPopUpButton alloc] initWithFrame:NSZeroRect]
                            toBox:settingsBox y:by width:rowsW];
        [resolutionPopup setTarget:self];
        [resolutionPopup setAction:@selector(resolutionChanged:)];

        by -= METRICS_SPACE_8 + rowH;
        [self addPopUpRowWithLabel:@"Scale:"
                            popup:scalePopup =
                            [[NSPopUpButton alloc] initWithFrame:NSZeroRect]
                            toBox:settingsBox y:by width:rowsW];
        for (NSUInteger i = 0; i < DisplayScaleFactorStepCount; i++) {
            [scalePopup addItemWithTitle:scaleTitle(DisplayScaleFactorAtStep(i))];
        }
        [scalePopup setTarget:self];
        [scalePopup setAction:@selector(scaleChanged:)];
        [scalePopup selectItemAtIndex:DisplayScaleFactorStepIndex([self effectiveScaleFactor])];

        /* Under the pop-ups, in their column, so every control of the box
           starts at the same edge and the labels read as one column. */
        by -= METRICS_SPACE_8 + checkboxRowH;
        [self addCheckbox:mirrorDisplaysCheckbox =
                   [[NSButton alloc] initWithFrame:NSZeroRect]
                    toBox:settingsBox y:by width:rowsW];
        [mirrorDisplaysCheckbox setButtonType:NSSwitchButton];
        [mirrorDisplaysCheckbox setTitle:@"Mirror Displays"];
        [mirrorDisplaysCheckbox setTarget:self];
        [mirrorDisplaysCheckbox setAction:@selector(mirrorDisplaysChanged:)];
    }
    y -= settingsBoxH + boxGap;

    /* ---- Status line (hints, and what could not be saved) ---- */
    statusLabel = [self labelWithText:@""
                                frame:NSMakeRect(sideMargin, bottomMargin, contentW, 20)
                            alignment:NSTextAlignmentLeft];
    [statusLabel setFont:[NSFont systemFontOfSize:11]];
    [statusLabel setTextColor:[NSColor grayColor]];
    [statusLabel setAutoresizingMask:NSViewWidthSizable | NSViewMaxYMargin];
    [mainView addSubview:statusLabel];

    // Do not call refreshDisplays: here - the DisplayPane's didSelect
    // will trigger it once the view is in the window hierarchy.
    // Calling it here races with didSelect and causes double async loads.

    return mainView;
}

/* Re-lay out the pane for the given width. Positions are computed
   bottom-up and explicitly (the arrangement view fills whatever vertical
   space remains), so nothing relies on autoresizing quirks. */
- (void)relayoutWithWidth:(CGFloat)width
{
    const CGFloat sideMargin = METRICS_CONTENT_SIDE_MARGIN;  /* 24 */
    const CGFloat topMargin = METRICS_CONTENT_TOP_MARGIN;    /* 15 */
    const CGFloat bottomMargin = METRICS_SPACE_12;
    const CGFloat boxGap = METRICS_SPACE_8;
    const CGFloat hintH = 20;
    const CGFloat settingsBoxH = DisplaySettingsBoxHeight;
    CGFloat height = [mainView bounds].size.height;
    NSRect f;

    if (statusLabel) {
        f = [statusLabel frame];
        f.origin.x = sideMargin;
        f.size.width = width - 2 * sideMargin;
        f.origin.y = bottomMargin;
        f.size.height = hintH;
        [statusLabel setFrame:f];
    }

    if (settingsBox) {
        f = [settingsBox frame];
        f.origin.x = sideMargin;
        f.size.width = width - 2 * sideMargin;
        f.origin.y = bottomMargin + hintH + boxGap;
        f.size.height = settingsBoxH;
        [settingsBox setFrame:f];
    }

    if (displayView) {
        CGFloat arrangeY = bottomMargin + hintH + boxGap + settingsBoxH + boxGap;
        CGFloat arrangeH = height - topMargin - arrangeY;
        if (arrangeH < 100) arrangeH = 100;
        f = [displayView frame];
        f.origin.x = sideMargin;
        f.size.width = width - 2 * sideMargin;
        f.origin.y = arrangeY;
        f.size.height = arrangeH;
        [displayView setFrame:f];
    }
}

/* Build a titled group box, top-anchored. Width is managed by
   relayoutWithWidth: so margins stay symmetric. */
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
    [label setAlignment:align];
    return label;
}

/* Labels of the pop-up rows are right-aligned in a column this wide. */
static const CGFloat DisplayRowLabelWidth = 110;

/* Position a checkbox in the control column of a group box's content
   area.  Width-flexible so it tracks the box. */
- (void)addCheckbox:(NSButton *)checkbox toBox:(NSBox *)box y:(CGFloat)y width:(CGFloat)w
{
    const CGFloat x = METRICS_SPACE_16 + DisplayRowLabelWidth + METRICS_SPACE_8;
    [checkbox setFrame:NSMakeRect(x, y, w - x - METRICS_SPACE_16, 18)];
    [checkbox setAutoresizingMask:NSViewWidthSizable];
    [box addSubview:checkbox];
}

/* A label + pop-up row: label on the left (right aligned), pop-up
   stretching to fill the rest of the row. */
- (void)addPopUpRowWithLabel:(NSString *)label
                      popup:(NSPopUpButton *)popup
                      toBox:(NSBox *)box
                          y:(CGFloat)y
                      width:(CGFloat)w
{
    const CGFloat pad = METRICS_SPACE_16;
    const CGFloat labelW = DisplayRowLabelWidth;
    const CGFloat gap = METRICS_SPACE_8;
    const CGFloat popupW = w - 2 * pad - labelW - gap;

    NSTextField *labelField = [self labelWithText:label
                                            frame:NSMakeRect(pad, y + 1, labelW, 20)
                                        alignment:NSTextAlignmentRight];
    [labelField setAutoresizingMask:NSViewMaxXMargin];
    [box addSubview:labelField];
    [labelField release];

    [popup setFrame:NSMakeRect(pad + labelW + gap, y, popupW, 22)];
    [popup setAutoresizingMask:NSViewWidthSizable];
    [box addSubview:popup];
}

#pragma mark - Model

static NSString *scaleTitle(double factor)
{
    return [NSString stringWithFormat:@"%ld%%", lround(factor * 100)];
}

/* The title of the resolution pop-up item that switches an output off. */
static NSString * const DisplayOffItemTitle = @"Off";

/* The factor applications start with: the user's own GSScaleFactor, else
 * the system-wide one from GlobalDefaults/Display.plist (what LoginWindow
 * recommended), which NSUserDefaults merges below it. */
- (double)effectiveScaleFactor
{
    id stored = [[NSUserDefaults standardUserDefaults] objectForKey:@"GSScaleFactor"];
    return stored ? DisplayClampScaleFactor([stored doubleValue]) : 1.0;
}

- (DisplayLayout *)readLayoutProbing:(BOOL)probe
{
    DisplayLayout *current = [x11 currentLayoutProbingOutputs:probe];
    [current setScaleFactor:[self effectiveScaleFactor]];
    return current;
}

- (void)probeDisplays
{
    [self updateFromLayout:[self readLayoutProbing:YES]];
}

- (void)refreshDisplays:(NSTimer *)timer
{
    [self updateFromLayout:[self readLayoutProbing:NO]];
}

- (void)updateFromLayout:(DisplayLayout *)current
{
    if (current == nil) {
        NSLog(@"DisplayController: the RandR configuration cannot be read");
        return;
    }

    if (selectedOutputName == nil || [current outputNamed:selectedOutputName] == nil) {
        [selectedOutputName release];
        selectedOutputName = [[[current primaryOutput] name] copy];
    }

    /* Rebuild the arrangement only on a real change, so the periodic
     * refresh does not throw away a rectangle the user is dragging. */
    if (![current isEqual:layout]) {
        [layout release];
        layout = [current retain];
        [displayView updateDisplayRects];
    }

    [mirrorDisplaysCheckbox setEnabled:[[layout outputs] count] > 1];
    [mirrorDisplaysCheckbox setState:[layout isMirrored] ? NSOnState : NSOffState];
    [self updateOutputPopup];
    [self updateResolutionPopup];
    [self updateScalePopup];
}

- (void)updateOutputPopup
{
    [outputPopup removeAllItems];
    for (DisplayOutput *o in [layout outputs]) {
        NSString *title = [o monitorName]
            ? [NSString stringWithFormat:@"%@ (%@)", [o monitorName], [o name]]
            : [o name];
        [outputPopup addItemWithTitle:title];
        [[outputPopup lastItem] setRepresentedObject:[o name]];
    }
    NSInteger index = [[layout outputNames] indexOfObject:selectedOutputName];
    if (index != NSNotFound) [outputPopup selectItemAtIndex:index];
    [outputPopup setEnabled:[[layout outputs] count] > 1];
}

- (void)outputChanged:(id)sender
{
    [self selectOutput:[[outputPopup selectedItem] representedObject]];
}

- (DisplayLayout *)layout
{
    return layout;
}

- (NSString *)selectedOutputName
{
    return selectedOutputName;
}

- (void)selectOutput:(NSString *)name
{
    if (name == nil) return;
    [selectedOutputName release];
    selectedOutputName = [name copy];
    for (DisplayRectView *rectView in [displayView displayRects]) {
        [rectView setIsSelected:[[[rectView output] name] isEqualToString:name]];
        [rectView setNeedsDisplay:YES];
    }
    [self updateOutputPopup];
    [self updateResolutionPopup];
    [self updateScalePopup];
}

- (void)updateResolutionPopup
{
    [resolutionPopup removeAllItems];
    DisplayOutput *o = [layout outputNamed:selectedOutputName];
    if (o == nil) return;

    /* "Off" switches the output off; an output that is off can be switched
     * on by picking a resolution.  The primary cannot go dark. */
    if ([[layout outputs] count] > 1 && ![o primary]) {
        [resolutionPopup addItemWithTitle:DisplayOffItemTitle];
    }
    for (NSString *res in [o resolutionStrings]) {
        [resolutionPopup addItemWithTitle:res];
    }
    if ([o enabled]) {
        [resolutionPopup selectItemWithTitle:
            [NSString stringWithFormat:@"%dx%d", [o modeWidth], [o modeHeight]]];
    } else {
        [resolutionPopup selectItemWithTitle:DisplayOffItemTitle];
    }
}

/* Shows the scale applications really draw the selected output at, the
 * same rule libs-gui follows (own scale only when the outputs differ). */
- (void)updateScalePopup
{
    DisplayOutput *o = [layout outputNamed:selectedOutputName];
    double scale = o ? [layout effectiveScaleForOutputNamed:[o name]] : [self effectiveScaleFactor];
    [scalePopup selectItemAtIndex:DisplayScaleFactorStepIndex(scale)];
    [scalePopup setEnabled:o == nil || [o enabled]];
}

#pragma mark - Applying

- (void)showError:(NSString *)text
{
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:@"The display settings could not be changed"];
    [alert setInformativeText:text];
    [alert addButtonWithTitle:@"OK"];
    [alert runModal];
    [alert release];
}

- (void)showStatus:(NSString *)text isError:(BOOL)isError
{
    [statusLabel setTextColor:isError ? [NSColor redColor] : [NSColor grayColor]];
    [statusLabel setStringValue:text ?: @""];
    if (isError) NSLog(@"DisplayController: %@", text);
}

/* Remembers what the server runs now as the layout for the monitors that
 * are connected, so displayconfig brings it back at the next login and
 * whenever these monitors are plugged in again. */
- (void)saveCurrentLayout
{
    DisplayLayout *current = [self readLayoutProbing:NO];
    if (current == nil || ![[DisplayLayoutStore userStore] saveLayout:current]) {
        [self showStatus:@"The display arrangement could not be saved for the next login."
                 isError:YES];
    }
}

- (BOOL)confirmationPending
{
    return [activeDialogsByID count] > 0;
}

/* Applies `wanted`.  If the server refuses, the previous layout is restored
 * and the error shown; the confirmation with its automatic revert only
 * appears when the change really took effect.  Changes that need no
 * confirmation are saved at once, the others when the user keeps them. */
- (BOOL)applyLayout:(DisplayLayout *)wanted confirm:(BOOL)confirm
{
    DisplayLayout *previous = [[layout retain] autorelease];
    NSError *error = nil;
    BOOL touched = NO;
    BOOL ok = [x11 applyLayout:wanted touchedServer:&touched error:&error];
    /* A request refused before the server was touched left nothing to undo;
     * re-applying would only make every screen flicker. */
    if (!ok && touched) {
        NSError *restoreError = nil;
        if (previous && ![x11 applyLayout:previous touchedServer:NULL error:&restoreError]) {
            NSLog(@"DisplayController: restoring the previous layout failed: %@",
                  [restoreError localizedDescription]);
        }
    }
    [self refreshDisplays:nil];
    if (!ok) {
        [self showError:[error localizedDescription]];
        return NO;
    }
    if ([self confirmationPending]) {
        /* One question at a time: the pending one keeps the layout the user
         * last kept as what Revert returns to, and starts counting again. */
        [self restartPendingConfirmation];
    } else if (confirm && previous) {
        [self showConfirmationDialogWithPreviousLayout:previous];
    } else {
        [self saveCurrentLayout];
    }
    return YES;
}

- (void)resolutionChanged:(id)sender
{
    NSString *title = [resolutionPopup titleOfSelectedItem];
    DisplayOutput *o = [layout outputNamed:selectedOutputName];
    if (o == nil || title == nil) return;

    DisplayLayout *wanted;
    if ([title isEqualToString:DisplayOffItemTitle]) {
        if (![o enabled]) return;
        wanted = [layout layoutByDisablingOutput:[o name]];
    } else {
        NSString *currentRes = [NSString stringWithFormat:@"%dx%d", [o modeWidth], [o modeHeight]];
        if ([o enabled] && [title isEqualToString:currentRes]) return;
        wanted = [layout layoutBySettingResolution:title forOutput:[o name]];
    }
    if (wanted == nil) {
        [self updateResolutionPopup];
        [self showError:[NSString stringWithFormat:
            @"%@ cannot be set to %@.", [o name], title]];
        return;
    }
    [self applyLayout:wanted confirm:YES];
}

- (void)mirrorDisplaysChanged:(id)sender
{
    BOOL mirror = [mirrorDisplaysCheckbox state] == NSOnState;
    DisplayLayout *wanted = mirror ? [layout mirroredLayout] : [layout extendedLayout];
    if (wanted == nil) {
        [mirrorDisplaysCheckbox setState:mirror ? NSOffState : NSOnState];
        return;
    }
    [self applyLayout:wanted confirm:YES];
}

- (void)moveOutput:(NSString *)name toViewRect:(NSRect)viewRect
{
    DisplayViewMapping m = [displayView mapping];
    NSPoint origin = DisplayModelOriginForViewRect(viewRect, m);
    /* Edges that end up within a few points of each other in the view are
     * meant to line up. */
    CGFloat snap = 8.0 / m.scale;
    DisplayLayout *wanted = [layout layoutByMovingOutput:name toOrigin:origin snapDistance:snap];
    if (wanted == nil || [wanted isEqual:layout]) {
        [displayView updateDisplayRects];
        return;
    }
    [self applyLayout:wanted confirm:NO];
}

- (void)setPrimaryOutput:(NSString *)name
{
    DisplayLayout *wanted = [layout layoutBySettingPrimary:name];
    if (wanted == nil) return;
    if (![self applyLayout:wanted confirm:NO]) return;
    /* Fonts, the window manager and applications with a single scale fall
     * back to GSScaleFactor; with mixed scales it is the primary's, so it
     * moves with the primary. */
    double global = [wanted scaleFactorToStoreReplacing:[self effectiveScaleFactor]];
    if (global > 0) [self storeGlobalScaleFactor:global];
}

/* Stores `factor` as GSScaleFactor for the user, and for LoginWindow and
 * users without an own factor in the system-wide file.  Returns NO, with
 * the problem shown, when the system-wide file could not be written. */
- (BOOL)storeGlobalScaleFactor:(double)factor
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *domain = [NSMutableDictionary dictionaryWithDictionary:
        [defaults persistentDomainForName:NSGlobalDomain]];
    [domain setObject:[NSNumber numberWithDouble:factor] forKey:@"GSScaleFactor"];
    [defaults setPersistentDomain:domain forName:NSGlobalDomain];
    [defaults synchronize];

    NSString *problem = nil;
    if (![self writeSystemScale:factor problem:&problem]) {
        [self showStatus:[NSString stringWithFormat:
            @"Scale saved for you, but not for the login window: %@", problem]
                 isError:YES];
        return NO;
    }
    return YES;
}

- (void)scaleChanged:(id)sender
{
    double scale = DisplayScaleFactorAtStep((NSUInteger)[scalePopup indexOfSelectedItem]);
    DisplayOutput *o = [layout outputNamed:selectedOutputName];
    if (o == nil || ![o enabled]) return;

    /* One lit monitor has no scale of its own to differ from: the global
     * factor is the whole story, exactly as before per-monitor scale. */
    if ([[layout enabledOutputs] count] < 2) {
        if (scale == [self effectiveScaleFactor]) return;
        BOOL stored = [self storeGlobalScaleFactor:scale];
        [self saveCurrentLayout];
        if (stored) {
            [self showStatus:@"Changes will take effect for newly started applications"
                     isError:NO];
        }
        return;
    }

    if (scale == [layout effectiveScaleForOutputNamed:[o name]]) return;
    DisplayLayout *wanted = [layout layoutBySettingScale:scale forOutput:[o name]];
    if (wanted == nil) {
        [self updateScalePopup];
        return;
    }
    double global = [wanted preferredScaleFactor];
    BOOL globalChanged = global != [self effectiveScaleFactor];
    [wanted setScaleFactor:global];
    BOOL stored = !globalChanged || [self storeGlobalScaleFactor:global];

    /* Not destructive, so no confirmation: everything stays readable. */
    if (DisplayLayoutsDiffer(wanted, layout)) {
        if (![self applyLayout:wanted confirm:NO]) return;
    } else {
        NSError *error = nil;
        BOOL ok = [x11 applyScalesOfLayout:wanted changed:NULL error:&error];
        [self refreshDisplays:nil];
        if (!ok) {
            [self showError:[error localizedDescription]];
            return;
        }
        [self saveCurrentLayout];
    }
    if (!stored) return;
    /* Running applications switch live only while the monitors' scales
     * differ; with all equal they draw at the GSScaleFactor they started
     * with. */
    if ([wanted hasMixedScales] || !globalChanged) {
        [self showStatus:@"Applications follow the new scale at once." isError:NO];
    } else {
        [self showStatus:[NSString stringWithFormat:
            @"All displays use %@; running applications pick it up when restarted.",
            scaleTitle(global)] isError:NO];
    }
}

/* Runs displayconfig, which asks for the password through SudoAskPass and
 * writes the file as root. */
- (BOOL)writeSystemScale:(double)factor problem:(NSString **)problem
{
    NSString *tool = DisplayConfigToolPath;
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:tool]) {
        *problem = [NSString stringWithFormat:@"%@ is not installed.", tool];
        return NO;
    }
    NSTask *task = [[[NSTask alloc] init] autorelease];
    NSPipe *errPipe = [NSPipe pipe];
    [task setLaunchPath:tool];
    [task setArguments:[NSArray arrayWithObjects:@"write-system-scale",
        [NSString stringWithFormat:@"%g", factor], nil]];
    [task setStandardError:errPipe];
    @try {
        [task launch];
    } @catch (NSException *e) {
        *problem = [e reason];
        return NO;
    }
    /* Read before waiting: a child blocked on a full pipe never exits. */
    NSData *err = [[errPipe fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    if ([task terminationStatus] == 0) return YES;
    NSString *text = [[[NSString alloc] initWithData:err encoding:NSUTF8StringEncoding] autorelease];
    text = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    *problem = [text length] ? text
        : [NSString stringWithFormat:@"displayconfig failed (status %d).", [task terminationStatus]];
    return NO;
}

#pragma mark - Confirmation with automatic revert

- (void)showConfirmationDialogWithPreviousLayout:(DisplayLayout *)previous
{
    NSWindow *confirmWindow = [[NSWindow alloc]
        initWithContentRect:NSMakeRect(100, 100, 400, 150)
                  styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable)
                    backing:NSBackingStoreBuffered
                      defer:NO];
    [confirmWindow setTitle:@"Display Settings Changed"];
    [confirmWindow setLevel:NSFloatingWindowLevel];
    [confirmWindow setHidesOnDeactivate:NO];
    [confirmWindow setReleasedWhenClosed:NO];

    NSView *contentView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 150)];
    [confirmWindow setContentView:contentView];

    NSTextField *messageLabel = [self labelWithText:
        [NSString stringWithFormat:@"Keep these display settings?\n"
                                   @"They are reverted in %d seconds otherwise.",
                                   DisplayRevertSeconds]
                                             frame:NSMakeRect(20, 80, 360, 40)
                                         alignment:NSCenterTextAlignment];
    [messageLabel setFont:[NSFont systemFontOfSize:12]];
    [contentView addSubview:messageLabel];
    [messageLabel release];

    NSTextField *countdownLabel = [self labelWithText:
        [NSString stringWithFormat:@"%d", DisplayRevertSeconds]
                                               frame:NSMakeRect(20, 50, 360, 20)
                                           alignment:NSCenterTextAlignment];
    [countdownLabel setFont:[NSFont boldSystemFontOfSize:16]];
    [contentView addSubview:countdownLabel];

    NSButton *revertButton = [[NSButton alloc] initWithFrame:NSMakeRect(220, 20, 80, 25)];
    [revertButton setTitle:@"Revert"];
    [revertButton setKeyEquivalent:@"\e"];
    [contentView addSubview:revertButton];

    NSButton *keepButton = [[NSButton alloc] initWithFrame:NSMakeRect(310, 20, 70, 25)];
    [keepButton setTitle:@"Keep"];
    [keepButton setKeyEquivalent:@"\r"];
    [contentView addSubview:keepButton];

    if (!activeDialogsByID) activeDialogsByID = [[NSMutableDictionary alloc] init];
    NSInteger dialogID = ++dialogIDCounter;
    NSMutableDictionary *dialogData = [NSMutableDictionary dictionary];
    [dialogData setObject:confirmWindow forKey:@"window"];
    [dialogData setObject:previous forKey:@"previousLayout"];
    [dialogData setObject:countdownLabel forKey:@"countdownLabel"];
    [dialogData setObject:[NSNumber numberWithInt:DisplayRevertSeconds] forKey:@"countdown"];
    [activeDialogsByID setObject:dialogData forKey:[NSNumber numberWithInteger:dialogID]];

    [revertButton setTarget:self];
    [revertButton setAction:@selector(resolutionRevertClicked:)];
    [revertButton setTag:dialogID];
    [keepButton setTarget:self];
    [keepButton setAction:@selector(resolutionKeepClicked:)];
    [keepButton setTag:dialogID];

    /* The timer carries only the id, so it does not keep the dialog alive. */
    NSTimer *countdownTimer = [NSTimer timerWithTimeInterval:1.0
                                                      target:self
                                                    selector:@selector(resolutionCountdownTimer:)
                                                    userInfo:[NSNumber numberWithInteger:dialogID]
                                                     repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:countdownTimer forMode:NSDefaultRunLoopMode];
    [dialogData setObject:countdownTimer forKey:@"timer"];

    [confirmWindow center];
    [confirmWindow makeKeyAndOrderFront:nil];
    [confirmWindow orderFrontRegardless];

    [countdownLabel release];
    [revertButton release];
    [keepButton release];
    [contentView release];
    [confirmWindow release];
}

- (void)restartPendingConfirmation
{
    for (NSMutableDictionary *dialogData in [activeDialogsByID allValues]) {
        [dialogData setObject:[NSNumber numberWithInt:DisplayRevertSeconds] forKey:@"countdown"];
        [[dialogData objectForKey:@"countdownLabel"] setStringValue:
            [NSString stringWithFormat:@"%d", DisplayRevertSeconds]];
    }
}

/* Ends dialog `dialogID`, restoring its previous layout when `revert`. */
- (void)finishDialog:(NSNumber *)dialogID revert:(BOOL)revert
{
    NSMutableDictionary *dialogData = [[[activeDialogsByID objectForKey:dialogID] retain] autorelease];
    if (dialogData == nil) return;
    [activeDialogsByID removeObjectForKey:dialogID];
    [[dialogData objectForKey:@"timer"] invalidate];
    [[dialogData objectForKey:@"window"] close];
    if (revert) {
        [self applyLayout:[dialogData objectForKey:@"previousLayout"] confirm:NO];
    } else {
        [self saveCurrentLayout];
    }
}

- (void)resolutionCountdownTimer:(NSTimer *)timer
{
    NSNumber *dialogID = [timer userInfo];
    NSMutableDictionary *dialogData = [activeDialogsByID objectForKey:dialogID];
    if (dialogData == nil) {
        [timer invalidate];
        return;
    }
    int countdown = [[dialogData objectForKey:@"countdown"] intValue] - 1;
    [dialogData setObject:[NSNumber numberWithInt:countdown] forKey:@"countdown"];
    [[dialogData objectForKey:@"countdownLabel"] setStringValue:
        [NSString stringWithFormat:@"%d", countdown]];
    if (countdown <= 0) [self finishDialog:dialogID revert:YES];
}

- (void)resolutionRevertClicked:(id)sender
{
    [self finishDialog:[NSNumber numberWithInteger:[sender tag]] revert:YES];
}

- (void)resolutionKeepClicked:(id)sender
{
    [self finishDialog:[NSNumber numberWithInteger:[sender tag]] revert:NO];
}

@end
