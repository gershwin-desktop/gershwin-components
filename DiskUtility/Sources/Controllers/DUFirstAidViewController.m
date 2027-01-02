/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUFirstAidViewController.h"

#import "AppearanceMetrics.h"
#import "DUErrors.h"
#import "DUOperation.h"
#import "DUOperationLogView.h"
#import "DUPaneView.h"
#import "DUStorageCapabilities.h"
#import "DUStorageManager.h"
#import "DUStorageObject.h"
#import "DUZFSPool.h"

// Defaults keys per ARCHITECTURE.md section 67.
static NSString * const kDefaultsShowDetails = @"DUShowDetails";
static NSString * const kDefaultsConfirmDestructive =
    @"DUConfirmDestructiveOperations";

@interface DUFirstAidViewController ()
@property (nonatomic, strong) DUStorageManager *storageManager;
@property (nonatomic, strong) DUOperationLogView *logView;
@property (nonatomic, strong, readwrite) NSView *view;

@property (nonatomic, strong) NSTextField *instructions;
// Takes the place of the instructions for a pool and its volumes, whose text
// can be long and must never be cut off.
@property (nonatomic, strong) NSScrollView *adviceScroll;
@property (nonatomic, strong) NSTextView *adviceText;
@property (nonatomic, strong) NSButton *showDetailsCheck;
@property (nonatomic, strong) NSButton *clearHistoryButton;
@property (nonatomic, strong) NSButton *verifyPermissionsButton;
@property (nonatomic, strong) NSButton *repairPermissionsButton;
@property (nonatomic, strong) NSButton *verifyDiskButton;
@property (nonatomic, strong) NSButton *repairDiskButton;

@property (nonatomic, weak) DUStorageObject *currentObject;
@property (nonatomic, strong) DUStorageCapabilities *currentCapabilities;
@property (nonatomic, assign) BOOL operationRunning;
@end

@implementation DUFirstAidViewController

- (instancetype)initWithStorageManager:(DUStorageManager *)manager
                               logView:(DUOperationLogView *)logView
{
    NSParameterAssert(manager != nil);
    NSParameterAssert(logView != nil);
    self = [super init];
    if (self == nil) {
        return nil;
    }
    _storageManager = manager;
    _logView = logView;

    // DUPaneView re-runs the layout whenever the tab view resizes us.
    CGFloat width = 400.0;
    DUPaneView *pane = [[DUPaneView alloc]
        initWithFrame:NSMakeRect(0, 0, width, 260)];
    pane.layoutOwner = self;
    pane.layoutSelector = @selector(relayout);
    _view = pane;
    _view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;

    // Built manually: GNUstep NSTextField lacks the modern wrapping-label
    // convenience constructor.
    _instructions = [[NSTextField alloc] initWithFrame:NSZeroRect];
    _instructions.editable = NO;
    _instructions.bezeled = NO;
    _instructions.drawsBackground = NO;
    [(NSCell *)_instructions.cell setWraps:YES];
    _instructions.stringValue = NSLocalizedString(
        @"If you are having problems with the selected volume, you can "
        @"verify its structure and attempt to repair errors. "
        @"Permission operations apply to system volumes only.",
        nil);
    _instructions.font = METRICS_FONT_SYSTEM_REGULAR_13;

    _adviceText = [[NSTextView alloc]
        initWithFrame:NSMakeRect(0, 0, width, 100)];
    _adviceText.editable = NO;
    _adviceText.drawsBackground = NO;
    _adviceText.font = METRICS_FONT_SYSTEM_REGULAR_13;
    // Sized by the layout: autoresizing from the empty scroll view would add
    // its width to the placeholder's.
    _adviceText.horizontallyResizable = NO;
    _adviceScroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _adviceScroll.documentView = _adviceText;
    _adviceScroll.hasVerticalScroller = YES;
    _adviceScroll.autohidesScrollers = YES;
    _adviceScroll.drawsBackground = NO;
    _adviceScroll.borderType = NSNoBorder;
    _adviceScroll.hidden = YES;

    _showDetailsCheck = [[NSButton alloc] initWithFrame:NSZeroRect];
    _showDetailsCheck.buttonType = NSSwitchButton;
    _showDetailsCheck.title = NSLocalizedString(@"Show details", nil);
    _showDetailsCheck.font = METRICS_FONT_SYSTEM_REGULAR_13;
    [_showDetailsCheck setTarget:self];
    [_showDetailsCheck setAction:@selector(toggleShowDetails:)];

    _clearHistoryButton =
        [self buttonWithTitle:NSLocalizedString(@"Clear History", nil)
                       action:@selector(clearHistory:)];

    _verifyPermissionsButton =
        [self buttonWithTitle:NSLocalizedString(@"Verify Permissions", nil)
                       action:@selector(verifyPermissions:)];
    _repairPermissionsButton =
        [self buttonWithTitle:NSLocalizedString(@"Repair Permissions", nil)
                       action:@selector(repairPermissions:)];
    _verifyDiskButton =
        [self buttonWithTitle:NSLocalizedString(@"Verify Disk", nil)
                       action:@selector(verifyDisk:)];
    _repairDiskButton =
        [self buttonWithTitle:NSLocalizedString(@"Repair Disk", nil)
                       action:@selector(repairDisk:)];

    for (NSView *subview in @[ _instructions,
                               _adviceScroll,
                               _showDetailsCheck,
                               _clearHistoryButton,
                               _logView.scrollView,
                               _verifyPermissionsButton,
                               _repairPermissionsButton,
                               _verifyDiskButton,
                               _repairDiskButton ]) {
        [_view addSubview:subview];
    }

    _showDetailsCheck.state =
        [[NSUserDefaults standardUserDefaults]
            boolForKey:kDefaultsShowDetails]
            ? NSOnState
            : NSOffState;
    [self layoutViewsForWidth:NSWidth(_view.frame)
                       height:NSHeight(_view.frame)];
    return self;
}

- (NSButton *)buttonWithTitle:(NSString *)title action:(SEL)action
{
    NSButton *button = [[NSButton alloc] initWithFrame:NSZeroRect];
    button.title = title;
    button.bezelStyle = NSRoundedBezelStyle;
    // Regular push buttons: 13pt, 20px high, at least 100px wide
    button.font = METRICS_FONT_SYSTEM_REGULAR_13;
    [button sizeToFit];
    {
        NSRect frame = button.frame;
        frame.size.width = MAX(METRICS_BUTTON_MIN_WIDTH, NSWidth(frame));
        frame.size.height = METRICS_BUTTON_HEIGHT;
        button.frame = frame;
    }
    [button setTarget:self];
    [button setAction:action];
    return button;
}

// Manual layout per SPEC section 9; anchored bottom-up so a taller window
// grows the log view (SPEC section 36 resize behavior).
- (void)layoutViewsForWidth:(CGFloat)width height:(CGFloat)height
{
    CGFloat side = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat bottom = METRICS_CONTENT_BOTTOM_MARGIN;
    CGFloat x = side;
    CGFloat contentWidth = width - 2 * side;

    // Bottom rows: permission pair stacked on the left, disk pair stacked
    // on the right, each pair as wide as its wider button.
    CGFloat rowY = bottom;
    CGFloat upperY = rowY + METRICS_BUTTON_HEIGHT + METRICS_BUTTON_VERT_INTERSPACE;
    CGFloat leftWidth = MAX(NSWidth(_verifyPermissionsButton.frame),
                            NSWidth(_repairPermissionsButton.frame));
    CGFloat rightWidth = MAX(NSWidth(_verifyDiskButton.frame),
                             NSWidth(_repairDiskButton.frame));
    CGFloat rightX = width - side - rightWidth;
    _verifyPermissionsButton.frame =
        NSMakeRect(x, upperY, leftWidth, METRICS_BUTTON_HEIGHT);
    _repairPermissionsButton.frame =
        NSMakeRect(x, rowY, leftWidth, METRICS_BUTTON_HEIGHT);
    _verifyDiskButton.frame =
        NSMakeRect(rightX, upperY, rightWidth, METRICS_BUTTON_HEIGHT);
    _repairDiskButton.frame =
        NSMakeRect(rightX, rowY, rightWidth, METRICS_BUTTON_HEIGHT);

    // Log fills the middle; hidden entirely when details are off or when
    // the pane is too short to hold instructions + details row + log
    // without overlap (ARCHITECTURE.md section 31: degrade, never collide).
    BOOL showDetails = self.showDetailsCheck.state == NSOnState;
    // The bottom cluster stacks two button rows: 20 + 12 + 20 before any
    // breathing room.
    CGFloat logBottom =
        rowY + 2 * METRICS_BUTTON_HEIGHT +
        METRICS_BUTTON_VERT_INTERSPACE + METRICS_SPACE_16;

    // Instructions pinned to the top of the pane (SPEC section 10); the
    // details row and buttons stay anchored at the bottom. GNUstep's
    // sizeToFit measures a wrapping cell as one line, so the paragraph is
    // measured at the width it wraps to, less the cell's text inset.
    if (![_adviceScroll isHidden]) {
        [self layoutAdviceAtX:x width:contentWidth height:height
                    logBottom:logBottom];
        return;
    }
    CGFloat textInset = 2.0;
    NSDictionary *instructionAttributes =
        @{ NSFontAttributeName : _instructions.font };
    CGFloat instructionsHeight = ceil(
        [_instructions.stringValue
            boundingRectWithSize:NSMakeSize(contentWidth - 2 * textInset,
                                            CGFLOAT_MAX)
                         options:NSStringDrawingUsesLineFragmentOrigin
                      attributes:instructionAttributes].size.height) + 2 * textInset;
    CGFloat instructionsY = height - METRICS_CONTENT_TOP_MARGIN -
        instructionsHeight;

    // Room between the button cluster and the instruction block must hold
    // an 8px gap, the 18px details row, an 8px gap and a usable log.
    CGFloat detailsAndGaps =
        METRICS_RADIO_BUTTON_LINE_SPACING + 2 * METRICS_SPACE_8;
    CGFloat minimumLog = 48.0;
    CGFloat availableSpace = instructionsY - METRICS_SPACE_8 - logBottom;

    /* The instruction block is a long explanatory paragraph; the log is the
     * pane's actual output. When the pane is too short to hold both, the
     * instructions give way rather than the log disappearing: a log that
     * collapses to nothing makes "Show Details" silently do nothing, so the
     * user starts an operation, watches it run, and is never told what
     * happened. Clipping the paragraph costs readability, not function. */
    if (showDetails &&
        availableSpace < detailsAndGaps + minimumLog &&
        instructionsHeight > 2 * METRICS_SPACE_16) {
        CGFloat shortfall = (detailsAndGaps + minimumLog) - availableSpace;
        instructionsHeight -=
            MIN(shortfall, instructionsHeight - 2 * METRICS_SPACE_16);
        instructionsY = height - METRICS_CONTENT_TOP_MARGIN -
            instructionsHeight;
        availableSpace = instructionsY - METRICS_SPACE_8 - logBottom;
    }
    _instructions.frame = NSMakeRect(
        x, instructionsY, contentWidth, instructionsHeight);

    BOOL logVisible = showDetails && availableSpace >= detailsAndGaps;
    CGFloat availableHeight = 0.0;
    if (logVisible) {
        availableHeight = availableSpace - detailsAndGaps;
        _logView.scrollView.hidden = NO;
    } else {
        _logView.scrollView.hidden = YES;
    }
    _logView.scrollView.frame =
        NSMakeRect(x, logBottom, contentWidth, availableHeight);

    // Details row directly above the log area (or just above the buttons
    // when the log is hidden).
    CGFloat detailsY =
        logVisible
            ? logBottom + availableHeight + METRICS_SPACE_8
            : MIN(logBottom + METRICS_SPACE_8,
                  instructionsY - METRICS_RADIO_BUTTON_LINE_SPACING);
    [self placeDetailsRowAtY:detailsY width:width];
}

- (CGFloat)adviceHeightForWidth:(CGFloat)width
{
    NSRect bounds = [_adviceText.string
        boundingRectWithSize:NSMakeSize(width, CGFLOAT_MAX)
                     options:NSStringDrawingUsesLineFragmentOrigin
                  attributes:@{ NSFontAttributeName : _adviceText.font }];
    return ceil(NSHeight(bounds)) +
        2 * _adviceText.textContainerInset.height + 2.0;
}

// The advice gets the height it needs and scrolls where that is too much; with
// the details shown, half of the space stays for the log.
- (void)layoutAdviceAtX:(CGFloat)x
                  width:(CGFloat)contentWidth
                 height:(CGFloat)height
              logBottom:(CGFloat)logBottom
{
    CGFloat detailsAndGaps =
        METRICS_RADIO_BUTTON_LINE_SPACING + 2 * METRICS_SPACE_8;
    CGFloat top = height - METRICS_CONTENT_TOP_MARGIN;
    CGFloat room = MAX(0.0, top - logBottom - detailsAndGaps);
    CGFloat padding = _adviceText.textContainer.lineFragmentPadding;
    CGFloat needed = [self adviceHeightForWidth:contentWidth - 2 * padding];
    BOOL showDetails = self.showDetailsCheck.state == NSOnState;
    CGFloat textHeight =
        MIN(needed, showDetails ? floor(room / 2) : room + METRICS_SPACE_8);
    _adviceScroll.frame =
        NSMakeRect(x, top - textHeight, contentWidth, textHeight);
    CGFloat textWidth = contentWidth;
    if (needed > textHeight) {
        // The scroller appears only once the text is taller than its view,
        // too late to ask the scroll view for the width that remains.
        textWidth -= [NSScroller scrollerWidth];
        needed = [self adviceHeightForWidth:textWidth - 2 * padding];
    }
    [_adviceText setFrameSize:NSMakeSize(textWidth, MAX(needed, textHeight))];

    CGFloat logHeight = room - textHeight;
    BOOL logVisible = showDetails && logHeight >= 48.0;
    _logView.scrollView.hidden = !logVisible;
    _logView.scrollView.frame = NSMakeRect(x, logBottom, contentWidth,
                                           logVisible ? logHeight : 0.0);
    CGFloat detailsY = logVisible
        ? logBottom + logHeight + METRICS_SPACE_8
        : MIN(logBottom, top - textHeight - METRICS_RADIO_BUTTON_LINE_SPACING);
    [self placeDetailsRowAtY:detailsY
                       width:contentWidth + 2 * x];
}

- (void)placeDetailsRowAtY:(CGFloat)detailsY width:(CGFloat)width
{
    CGFloat side = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat x = side;
    [_showDetailsCheck sizeToFit];
    [_showDetailsCheck setFrameOrigin:NSMakePoint(x, detailsY)];
    [_clearHistoryButton setFrameOrigin:
        NSMakePoint(width - side - NSWidth(_clearHistoryButton.frame),
                    detailsY)];
}

#pragma mark - Actions

- (void)toggleShowDetails:(id)sender
{
    (void)sender;
    BOOL show = self.showDetailsCheck.state == NSOnState;
    [[NSUserDefaults standardUserDefaults]
        setBool:show forKey:kDefaultsShowDetails];
    [self relayout];
}

- (void)clearHistory:(id)sender
{
    (void)sender;
    [self.logView clear];
}

- (void)verifyPermissions:(id)sender
{
    (void)sender;
    // Unix permission semantics have no equivalent of the classic
    // permissions check; buttons stay visible but disabled via capability.
}

- (void)repairPermissions:(id)sender
{
    (void)sender;
    DUStorageObject *object = self.currentObject;
    if (object == nil || self.operationRunning) {
        return;
    }
    id<DUStorageBackend> backend = self.storageManager.backend;
    if (![backend respondsToSelector:
              @selector(repairHomePermissionsWithProgress:completion:)]) {
        [self.logView appendLine:NSLocalizedString(
            @"Repair Permissions is not available on this platform.", nil)];
        return;
    }
    __weak typeof(self) weakSelf = self;
    void (^progressBlock)(double, NSString *) =
        ^(double progress, NSString *message) {
            (void)progress;
            [weakSelf.logView appendLine:message];
        };
    void (^completionBlock)(NSError *) =
        ^(NSError *completionError) {
            [weakSelf operationFinished:completionError
                             failedTitle:NSLocalizedString(
                                 @"Repair Permissions failed.", nil)];
        };
    [self.logView appendLine:NSLocalizedString(
        @"Repairing home directory permissions...", nil)];
    self.operationRunning = YES;
    [self updateEnabledStates];
    [backend repairHomePermissionsWithProgress:progressBlock
                                    completion:completionBlock];
}

- (void)verifyDisk:(id)sender
{
    (void)sender;
    [self runStarter:@selector(verifyObject:onProgress:onCompletion:error:)
             started:[self currentPool] != nil
                         ? NSLocalizedString(@"Checking the pool...", nil)
                         : NSLocalizedString(@"Verifying volume...", nil)
              failed:NSLocalizedString(@"Verification completed with errors.", nil)];
}

- (void)repairDisk:(id)sender
{
    (void)sender;
    // Destructive confirmation with the safer action as the default button
    // (SPEC section 32).
    if ([[NSUserDefaults standardUserDefaults]
            boolForKey:kDefaultsConfirmDestructive]) {
        // A pool is repaired while it stays in use.
        NSString *question = [self currentPool] != nil
            ? NSLocalizedString(
                  @"Failed disks get another chance and damaged data is "
                  @"rewritten from good copies. The pool stays in use. This "
                  @"can take hours and may be stopped. Continue?", nil)
            : NSLocalizedString(
                  @"The volume will be unmounted and repaired, which may "
                  @"change its contents. Continue?", nil);
        NSInteger choice = NSRunAlertPanel(
            NSLocalizedString(@"Repair Disk", nil),
            @"%@",
            NSLocalizedString(@"Cancel", nil),
            NSLocalizedString(@"Repair", nil),
            nil, question);
        if (choice != NSAlertAlternateReturn) {
            return;
        }
    }
    [self runStarter:@selector(repairObject:onProgress:onCompletion:error:)
             started:[self currentPool] != nil
                         ? NSLocalizedString(@"Repairing the pool...", nil)
                         : NSLocalizedString(@"Repairing volume...", nil)
              failed:NSLocalizedString(@"Repair failed.", nil)];
}

- (void)runStarter:(SEL)starter
           started:(NSString *)startedMessage
            failed:(NSString *)failedTitle
{
    DUStorageObject *object = self.currentObject;
    if (object == nil || self.operationRunning) {
        return;
    }
    if ([self.storageManager objectNeedsWake:object]) {
        [self.logView appendLine:NSLocalizedString(@"Starting the disk...", nil)];
        [self.storageManager wakeObject:object
                             completion:^(DUStorageObject *fresh,
                                          NSError *error) {
            if (fresh == nil) {
                [self.logView appendLine:error.localizedDescription ?: @""];
                return;
            }
            self.currentObject = fresh;
            [self runStarter:starter started:startedMessage failed:failedTitle];
        }];
        return;
    }

    __weak typeof(self) weakSelf = self;
    void (^progressBlock)(double, NSString *) =
        ^(double progress, NSString *message) {
            (void)progress;
            [weakSelf.logView appendLine:message];
        };
    void (^completionBlock)(NSError *) =
        ^(NSError *completionError) {
            [weakSelf operationFinished:completionError
                            failedTitle:failedTitle];
        };

    NSError *error = nil;
    DUOperation *operation = nil;
    // The operation log is one shared view across all panes, so clear it
    // before each run; otherwise a previous (e.g. erase) line would linger
    // and read as if this nondestructive operation had produced it.
    [self.logView clear];
    [self.logView appendLine:startedMessage];
    self.operationRunning = YES;
    [self updateEnabledStates];

    if (starter == @selector(verifyObject:onProgress:onCompletion:error:)) {
        operation = [self.storageManager verifyObject:object
                                           onProgress:progressBlock
                                         onCompletion:completionBlock
                                                error:&error];
    } else {
        operation = [self.storageManager repairObject:object
                                           onProgress:progressBlock
                                         onCompletion:completionBlock
                                                error:&error];
    }

    if (operation == nil) {
        self.operationRunning = NO;
        [self updateEnabledStates];
        [self.logView appendLine:
                          error.localizedDescription ?: NSLocalizedString(
                              @"The operation could not be started.", nil)];
    }
}

- (void)operationFinished:(NSError *)error
               failedTitle:(NSString *)unusedFailedTitle
{
    (void)unusedFailedTitle; // wording comes from the shared completion text
    __strong typeof(self) strongSelf = self;
    if (strongSelf == nil) {
        return;
    }
    strongSelf.operationRunning = NO;
    [strongSelf updateEnabledStates];
    if (error == nil) {
        [strongSelf.logView appendLine:NSLocalizedString(
                                            @"Operation completed successfully.", nil)];
    } else if (error.code == DUErrorCancelled) {
        [strongSelf.logView appendLine:
                              NSLocalizedString(@"Operation cancelled.", nil)];
    } else {
        [strongSelf.logView appendLine:
                              NSLocalizedString(@"Operation failed.", nil)];
        [strongSelf.logView appendLine:error.localizedDescription ?: @""];
        NSString *detail = DUErrorBackendDetail(error);
        if (detail.length > 0) {
            [strongSelf.logView appendLine:detail];
        }
    }
}

#pragma mark - State

- (void)setControlsEnabled:(BOOL)enabled
{
    self.operationRunning = !enabled;
    [self updateEnabledStates];
}

- (void)refreshForObject:(DUStorageObject *)object
            capabilities:(DUStorageCapabilities *)capabilities
{
    self.currentObject = object;
    self.currentCapabilities = capabilities;
    [self updateAdvice];
    [self updateEnabledStates];
}

#pragma mark - Pools

- (DUZFSPool *)currentPool
{
    return [DUZFSPool poolBehindObject:self.currentObject];
}

// Rewritten only when the words change, so a refresh neither flickers nor
// moves what the user is reading.
- (void)updateAdvice
{
    DUZFSPool *pool = [self currentPool];
    NSString *text = nil;
    if (pool.imported) {
        text = [self adviceTextForPool:pool atDate:[NSDate date]];
    } else if (pool != nil) {
        text = [NSString stringWithFormat:NSLocalizedString(
            @"The pool \"%@\" is ejected. To use its files, click Mount. Verify "
            @"Disk and Repair Disk open it for the check and eject it again "
            @"afterwards.", nil), pool.poolName];
    }
    BOOL wasShown = ![_adviceScroll isHidden];
    if (wasShown == (text != nil) &&
        (text == nil || [text isEqualToString:_adviceText.string])) {
        return;
    }
    if (text != nil) {
        _adviceText.string = text;
    }
    _adviceScroll.hidden = text == nil;
    _instructions.hidden = text != nil;
    [self relayout];
    [self.view setNeedsDisplay:YES];
}

- (NSString *)adviceTextForPool:(DUZFSPool *)pool atDate:(NSDate *)now
{
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    NSArray<NSString *> *advice = [pool adviceAtDate:now];
    DUZFSScan *scan = pool.scan;
    // The advice says so itself where a pool was never checked.
    BOOL everChecked = scan.running || scan.canceled ||
        [[self class] dateTextOfScan:scan] != nil;
    if (everChecked || advice.count == 0) {
        [lines addObject:[self checkLineForScan:scan]];
    }
    if (advice.count > 0) {
        [lines addObjectsFromArray:advice];
    } else {
        // What to do comes first where there is advice; this only explains.
        [lines addObject:NSLocalizedString(@"This pool is healthy.", nil)];
        [lines addObject:NSLocalizedString(
            @"Verify Disk reads all data and compares checksums while the "
            @"pool stays in use; this can take hours and may be stopped. "
            @"Repair Disk also gives failed disks another chance and rewrites "
            @"damaged data from good copies.", nil)];
    }
    return [lines componentsJoinedByString:@"\n\n"];
}

- (NSString *)checkLineForScan:(DUZFSScan *)scan
{
    if (scan.running) {
        int percent = (int)(scan.fraction * 100.0);
        NSString *line = scan.rebuilding
            ? [NSString stringWithFormat:NSLocalizedString(
                  @"Being rebuilt now: %d %%", nil), percent]
            : [NSString stringWithFormat:NSLocalizedString(
                  @"Being checked now: %d %%", nil), percent];
        return scan.timeLeft.length > 0
            ? [NSString stringWithFormat:@"%@, %@", line, scan.timeLeft]
            : line;
    }
    if (scan.canceled) {
        return NSLocalizedString(@"The last check was stopped.", nil);
    }
    NSString *date = [[self class] dateTextOfScan:scan];
    if (date == nil) {
        return NSLocalizedString(@"Never checked", nil);
    }
    // A finished rebuild is not a check of all the data.
    if (scan.rebuilding) {
        return [NSString stringWithFormat:
            NSLocalizedString(@"Last rebuilt: %@", nil), date];
    }
    if (scan.errors == 0) {
        return [NSString stringWithFormat:
            NSLocalizedString(@"Last checked: %@, no errors found", nil),
            date];
    }
    return [NSString stringWithFormat:
        NSLocalizedString(@"Last checked: %@, %llu errors", nil),
        date, scan.errors];
}

+ (NSString *)dateTextOfScan:(DUZFSScan *)scan
{
    if (scan.finishedDate == nil) {
        return scan.finished;
    }
    return [NSDateFormatter localizedStringFromDate:scan.finishedDate
                                          dateStyle:NSDateFormatterMediumStyle
                                          timeStyle:NSDateFormatterShortStyle];
}

- (void)updateEnabledStates
{
    BOOL busy = self.operationRunning;
    DUStorageCapabilities *caps = self.currentCapabilities;
    BOOL hasObject = self.currentObject != nil;

    _verifyDiskButton.enabled = hasObject && !busy && caps.canVerify;
    _repairDiskButton.enabled = hasObject && !busy && caps.canRepair;
    // No Unix equivalent of the classic permissions check exists, so the
    // Verify Permissions button stays disabled on every platform.
    _verifyPermissionsButton.enabled = NO;
    // Permissions are no part of checking a pool.
    _repairPermissionsButton.enabled = hasObject && !busy &&
        caps.canRepairPermissions && [self currentPool] == nil;
    _clearHistoryButton.enabled = !busy;
}

- (void)relayout
{
    [self layoutViewsForWidth:NSWidth(self.view.frame)
                       height:NSHeight(self.view.frame)];
}

@end
