/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTTaskController.h"
#import "AppearanceMetrics.h"
#import "BTProgramFile.h"
#import "BTProgramFolder.h"

static NSString * const progressFrameName = @"InstallationProgress";
/* Seconds until the progress shows when nothing was asked or told before:
   a question comes first where there is one. */
static const NSTimeInterval progressDelay = 0.5;

enum {
    BTStateNew,
    BTStateRunning,
    /* The task has ended, and a window says how. */
    BTStateResult,
    BTStateEnded
};

/* Quitting can wait for a task, and then the run loop has other modes. */
static NSArray *allModes(void)
{
    return @[NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode];
}

#pragma mark - Between the threads

/* The place where the thread of the task waits for the person. */
@interface BTPendingAnswer : NSObject
{
    BTQuestion *_question;
    NSConditionLock *_lock;
    BTAnswer _answer;
    NSUInteger _choice;
}
- (id)initWithQuestion:(BTQuestion *)question;
@property (nonatomic, readonly) BTQuestion *question;
- (void)setAnswer:(BTAnswer)answer choice:(NSUInteger)choice;
/* Waits. */
- (BTAnswer)answer;
/* Valid after -answer. */
- (NSUInteger)choice;
@end

@implementation BTPendingAnswer

@synthesize question = _question;

- (id)initWithQuestion:(BTQuestion *)question
{
    self = [super init];
    if (self != nil) {
        _question = [question retain];
        _lock = [[NSConditionLock alloc] initWithCondition:NO];
    }
    return self;
}

- (void)dealloc
{
    [_question release];
    [_lock release];
    [super dealloc];
}

- (void)setAnswer:(BTAnswer)answer choice:(NSUInteger)choice
{
    [_lock lock];
    _answer = answer;
    _choice = choice;
    [_lock unlockWithCondition:YES];
}

- (BTAnswer)answer
{
    [_lock lockWhenCondition:YES];
    [_lock unlock];
    return _answer;
}

- (NSUInteger)choice
{
    return _choice;
}

@end

/* How a task ended. */
@interface BTTaskResult : NSObject
{
@public
    NSString *path;
    NSError *error;
}
@end

@implementation BTTaskResult

- (void)dealloc
{
    [path release];
    [error release];
    [super dealloc];
}

@end

@interface BTTaskController ()
- (void)runTask;
@end

/* What the thread belongs to.  A thread retains its target until it is gone;
   were that the controller, its windows could end on the wrong thread. */
@interface BTTaskThread : NSObject
{
    BTTaskController *_controller;
    BTTask *_task;
}
- (id)initWithController:(BTTaskController *)controller;
- (void)run;
@end

@implementation BTTaskThread

- (id)initWithController:(BTTaskController *)controller
{
    self = [super init];
    if (self != nil) {
        _controller = controller;
        _task = [[controller task] retain];
    }
    return self;
}

- (void)dealloc
{
    [_task release];
    [super dealloc];
}

- (void)run
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [_controller runTask];
    [pool release];
}

@end

@implementation BTTaskController

@synthesize task = _task;
@synthesize delegate = _delegate;
@synthesize launchesWhenReady = _launchesWhenReady;
@synthesize installsMissing = _installsMissing;

- (id)initWithTask:(BTTask *)task
{
    self = [super init];
    if (self != nil) {
        _task = [task retain];
        [_task setDelegate:self];
        _progress = [[BTTaskProgress alloc] init];
        _icon = [[[NSWorkspace sharedWorkspace] iconForFileType:@"app"] retain];
        _logController = [[BWLogWindowController alloc]
            initWithTitle:NSLocalizedString(@"Installation Log", @"Title of the log window")];
    }
    return self;
}

- (void)dealloc
{
    [_task setDelegate:nil];
    [_task release];
    [_progress release];
    [_applicationPath release];
    [_icon release];
    [_picture release];
    [_progressPanel release];
    [_logController release];
    [_logPath release];
    [_logTail release];
    [_questionPanel release];
    [_pendingAnswer release];
    [super dealloc];
}

- (BWProgressPanel *)progressPanel
{
    return _progressPanel;
}

- (BTQuestionPanel *)questionPanel
{
    return _questionPanel;
}

- (NSWindow *)logWindow
{
    return [_logController window];
}

#pragma mark - Beginning and end

- (void)start
{
    if (_state != BTStateNew) {
        return;
    }
    _state = BTStateRunning;
    [self retain];
    [self performSelector:@selector(showFirstProgress) withObject:nil afterDelay:progressDelay inModes:allModes()];
    BTTaskThread *thread = [[[BTTaskThread alloc] initWithController:self] autorelease];
    [NSThread detachNewThreadSelector:@selector(run) toTarget:thread withObject:nil];
}

- (void)cancel
{
    _launches = NO;
    if (_isStopping || _state == BTStateEnded) {
        return;
    }
    _isStopping = YES;
    [_task cancel];
    if (_state == BTStateRunning) {
        [self log:NSLocalizedString(@"Stopping...", @"Status, the installation is being stopped")];
        [self updateProgressPanel];
        if (_pendingAnswer != nil) {
            [self answer:BTAnswerCancel];
        }
    } else {
        if (_state == BTStateNew) {
            [self retain];
        }
        [self endWithLaunch:NO];
    }
}

- (void)endWithLaunch:(BOOL)launch
{
    _state = BTStateEnded;
    _launches = launch;
    [self closeQuestionPanel];
    [self putProgressAway];
    [[_logController window] orderOut:nil];
    /* The button that led here is still being handled. */
    [self performSelector:@selector(tellDelegate) withObject:nil afterDelay:0 inModes:allModes()];
}

/* Not closed: an application may end with its last window, and the task is
   not over before the delegate was told. */
- (void)putProgressAway
{
    [_progressPanel setAccessoryView:nil];
    [_progressPanel orderOut:nil];
}

- (void)tellDelegate
{
    [_delegate taskController:self didFinishWithPath:_applicationPath launch:_launches];
    [self autorelease];
}

- (void)taskDidEnd:(BTTaskResult *)result
{
    /* The timer keeps this controller alive as long as it runs. */
    [_logTimer invalidate];
    _logTimer = nil;
    [self showNewLog];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(showFirstProgress) object:nil];
    _applicationPath = [result->path copy];
    if (_applicationPath == nil && (_isStopping || [BTTask isCancellation:result->error])) {
        [self log:NSLocalizedString(@"The installation was canceled.", @"Log")];
        [self endWithLaunch:NO];
        return;
    }
    BOOL lacksFiles = NO;
    for (BTMissingFile *file in [_task missingFiles]) {
        if ([file isNeededByProgram]) {
            lacksFiles = YES;
            [self log:[NSString stringWithFormat:
                NSLocalizedString(@"The program needs the file \"%@\", which is missing.", @"Message with a file name"),
                [file fileName]]];
        }
    }
    if (_applicationPath != nil) {
        [self log:[NSString stringWithFormat:NSLocalizedString(@"%@ is ready: %@", @"Message with name and path"),
            [self name], _applicationPath]];
        [self setIcon:[[NSWorkspace sharedWorkspace] iconForFile:_applicationPath]];
    } else {
        [self log:[result->error localizedDescription]];
    }
    if (_applicationPath != nil && (_isStopping || _launchesWhenReady)) {
        [self endWithLaunch:!_isStopping];
        return;
    }
    /* Whoever started the application waits for it and goes on. */
    if (_applicationPath != nil && [_task applicationPath] != nil) {
        [self endWithLaunch:NO];
        return;
    }
    _state = BTStateResult;
    [self putProgressAway];
    [self showQuestion:_applicationPath != nil
        ? [BTQuestion readyMessageForName:[self name] lacksFiles:lacksFiles]
        : [_task applicationPath] != nil ? [BTQuestion openingFailureMessageForName:[self name] error:result->error]
        : [BTQuestion failureMessageForName:[self name] error:result->error]];
}

#pragma mark - Windows

- (NSString *)name
{
    return _applicationPath != nil ? [[_applicationPath lastPathComponent] stringByDeletingPathExtension] : [_task name];
}

- (NSString *)title
{
    return [NSString stringWithFormat:[_task applicationPath] != nil
        ? NSLocalizedString(@"Preparing %@", @"Title with a program name")
        : NSLocalizedString(@"Installing %@", @"Title with a program name"), [self name]];
}

/* The window shows the file, so that both tell the same. */
- (void)log:(NSString *)text
{
    if (_logPath != nil) {
        [BTLog append:text toPath:_logPath];
        [self showNewLog];
    } else {
        [_logController appendLog:[text stringByAppendingString:@"\n"]];
    }
}

- (void)showNewLog
{
    [_logController appendLog:[_logTail newText]];
}

- (void)showLogAtPath:(NSString *)path
{
    _logPath = [path copy];
    _logTail = [[BTLogTail alloc] initWithPath:path];
    [_logController appendLog:[path stringByAppendingString:@"\n"]];
    _logTimer = [NSTimer timerWithTimeInterval:0.5 target:self selector:@selector(showNewLog)
                                      userInfo:nil repeats:YES];
    for (NSString *mode in allModes()) {
        [[NSRunLoop currentRunLoop] addTimer:_logTimer forMode:mode];
    }
}

- (void)task:(BTTask *)task didBeginLogAtPath:(NSString *)path
{
    (void)task;
    [self perform:@selector(showLogAtPath:) with:path];
}

- (void)setIcon:(NSImage *)icon
{
    [_icon autorelease];
    _icon = [icon retain];
    [[_progressPanel row] setIcon:_icon];
}

- (void)setIconData:(NSData *)data
{
    NSImage *icon = [[[NSImage alloc] initWithData:data] autorelease];
    if (icon != nil) {
        [self setIcon:icon];
    }
}

- (void)showFirstProgress
{
    if (_progressPanel == nil && _pendingAnswer == nil && _state == BTStateRunning) {
        _progressPanel = [[BWProgressPanel alloc] initWithRowDelegate:self autosaveName:progressFrameName];
        [[_progressPanel row] setIcon:_icon];
        [self updateProgressPanel];
        [_progressPanel orderFront:nil];
    }
}

- (void)showProgress
{
    [self showFirstProgress];
    if (_state == BTStateRunning) {
        [_progressPanel makeKeyAndOrderFront:nil];
    }
}

- (void)showLog
{
    [[_logController window] makeKeyAndOrderFront:nil];
}

/* For a program that stays open after its installer, which looks like an
   installer that goes on. Short: in other languages it is longer. */
- (NSView *)installerView
{
    CGFloat width = [BWProgressRow preferredSize].width;
    CGFloat left = METRICS_CONTENT_SIDE_MARGIN;
    NSView *view = [[[NSView alloc] initWithFrame:
        NSMakeRect(0, 0, width, METRICS_BUTTON_SMALL_HEIGHT + METRICS_SPACE_12)] autorelease];
    NSButton *button = [[[NSButton alloc] initWithFrame:NSZeroRect] autorelease];
    [button setBezelStyle:NSRoundedBezelStyle];
    [button setFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [button setTitle:NSLocalizedString(@"Continue", @"Button, beside the question whether the installer is closed")];
    [button setTarget:self];
    [button setAction:@selector(finishInstaller:)];
    [button sizeToFit];
    CGFloat buttonWidth = MAX(NSWidth([button frame]), METRICS_BUTTON_MIN_WIDTH);
    CGFloat buttonLeft = width - METRICS_CONTENT_SIDE_MARGIN - buttonWidth;
    [button setFrame:NSMakeRect(buttonLeft, METRICS_SPACE_12, buttonWidth, METRICS_BUTTON_SMALL_HEIGHT)];
    [view addSubview:button];
    NSTextField *label = [[[NSTextField alloc] initWithFrame:
        NSMakeRect(left, METRICS_SPACE_12, buttonLeft - METRICS_SPACE_8 - left, METRICS_BUTTON_SMALL_HEIGHT)] autorelease];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [label setTextColor:[NSColor disabledControlTextColor]];
    [label setAlignment:NSRightTextAlignment];
    [[label cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
    [label setStringValue:NSLocalizedString(@"Installer already closed?",
                                            @"Beside the button Continue, while an installer is waited for")];
    [view addSubview:label];
    return view;
}

- (void)updateProgressPanel
{
    BWProgressRow *row = [_progressPanel row];
    BOOL isWaiting = _pendingAnswer != nil && !_isStopping;
    double fraction = isWaiting || _isStopping || _picture == nil ? -1 : [_picture fraction];
    [row setTitle:[self title]];
    if (_isStopping) {
        [row setStatus:NSLocalizedString(@"Stopping...", @"Status, the installation is being stopped")];
    } else if (isWaiting) {
        [row setStatus:NSLocalizedString(@"Waiting for your answer...", @"Status while a question is open")];
    } else {
        [row setStatus:_picture != nil ? [_picture status] : NSLocalizedString(@"Preparing...", @"Status")];
    }
    [row setStopEnabled:!_isStopping];
    if (fraction < 0) {
        [row setIndeterminate:YES];
    } else {
        if ([row isIndeterminate]) {
            [row setMaxValue:1];
        }
        [row setDoubleValue:fraction];
    }
    BOOL offersEnd = [_picture offersInstallerEnd] && !_isStopping;
    if (offersEnd != ([_progressPanel accessoryView] != nil)) {
        [_progressPanel setAccessoryView:offersEnd ? [self installerView] : nil];
    }
}

- (void)progressRowDidRequestStop:(BWProgressRow *)row
{
    (void)row;
    [self cancel];
}

- (void)finishInstaller:(id)sender
{
    [sender setEnabled:NO];
    [self log:NSLocalizedString(@"The installer was said to be finished.", @"Log")];
    [_task finishInstaller];
}

#pragma mark - Questions

- (void)showQuestion:(BTQuestion *)question
{
    _questionPanel = [[BTQuestionPanel alloc] initWithQuestion:question icon:_icon delegate:self];
    [_questionPanel setTitle:[self name]];
    [_questionPanel ask];
}

- (void)closeQuestionPanel
{
    [_questionPanel orderOut:nil];
    /* One of its buttons may be what called this. */
    [_questionPanel autorelease];
    _questionPanel = nil;
}

- (void)askFor:(BTPendingAnswer *)pending
{
    if (_isStopping) {
        [pending setAnswer:BTAnswerCancel choice:0];
        return;
    }
    _pendingAnswer = [pending retain];
    [self updateProgressPanel];
    [self showQuestion:[pending question]];
}

/* Lets the task go on. */
- (void)answer:(BTAnswer)answer
{
    BTQuestion *question = [_pendingAnswer question];
    NSUInteger choice = [question choices] != nil ? [_questionPanel chosenIndex] : 0;
    /* Stopping cancels also where that is the default button. */
    NSString *button = [question buttonForAnswer:answer] ?: [question defaultButton];
    if (answer == BTAnswerDefault && [question choices] != nil) {
        button = [button stringByAppendingFormat:@" \"%@\"", [[question choices] objectAtIndex:choice]];
    }
    [self log:[NSString stringWithFormat:@"%@\n%@\n-> %@", [question title], [question text], button]];
    [self closeQuestionPanel];
    [_pendingAnswer setAnswer:answer choice:choice];
    [_pendingAnswer autorelease];
    _pendingAnswer = nil;
    [self updateProgressPanel];
}

- (void)questionPanel:(BTQuestionPanel *)panel didAnswer:(BTAnswer)answer
{
    if (panel != _questionPanel) {
        return;
    }
    if (_pendingAnswer != nil && answer == BTAnswerCancel) {
        [self cancel];
    } else if (_pendingAnswer != nil) {
        [self answer:answer];
        [self showFirstProgress];
    } else if (answer == BTAnswerOther) {
        [self showLog];
    } else {
        [self endWithLaunch:_applicationPath != nil && answer == BTAnswerDefault];
    }
}

#pragma mark - On the thread of the task

- (void)perform:(SEL)selector with:(id)object
{
    [self performSelectorOnMainThread:selector withObject:object waitUntilDone:NO modes:allModes()];
}

- (void)runTask
{
    /* A large file takes a moment, so not where the windows are. */
    NSData *icon = [_task path] == nil ? nil
        : [[BTProgramFile programFileWithPath:[_task path] error:NULL] iconPNGData];
    if (icon != nil) {
        [self perform:@selector(setIconData:) with:icon];
    }
    BTTaskResult *result = [[[BTTaskResult alloc] init] autorelease];
    NSError *error = nil;
    result->path = [[_task runWithError:&error] copy];
    result->error = [error retain];
    [self perform:@selector(taskDidEnd:) with:result];
}

- (void)didBeginStep:(NSString *)status
{
    [self log:status];
    [self showFirstProgress];
}

- (void)showPicture:(BTTaskPicture *)picture
{
    [_picture autorelease];
    _picture = [picture retain];
    [self updateProgressPanel];
}

- (void)didLearnName
{
    [[_progressPanel row] setTitle:[self title]];
}

- (void)task:(BTTask *)task didBegin:(NSString *)status
{
    (void)task;
    [self perform:@selector(showPicture:) with:[_progress pictureForStatus:status]];
    [self perform:@selector(didBeginStep:) with:status];
}

- (void)task:(BTTask *)task didDownload:(long long)done of:(long long)total
{
    (void)task;
    BTTaskPicture *picture = [_progress pictureForDownload:done of:total
                                                    atTime:[NSDate timeIntervalSinceReferenceDate]];
    if (picture != nil) {
        [self perform:@selector(showPicture:) with:picture];
    }
}

- (void)task:(BTTask *)task installerIsShown:(BOOL)isShown
{
    (void)task;
    [self perform:@selector(showPicture:) with:[_progress pictureForInstallerShown:isShown]];
}

- (void)taskDidLearnName:(BTTask *)task
{
    (void)task;
    [self perform:@selector(didLearnName) with:nil];
}

- (BTPendingAnswer *)pendingAnswerTo:(BTQuestion *)question
{
    BTPendingAnswer *pending = [[[BTPendingAnswer alloc] initWithQuestion:question] autorelease];
    [self perform:@selector(askFor:) with:pending];
    return pending;
}

- (BOOL)taskMayPrepareComputer:(BTTask *)task
{
    (void)task;
    BTQuestion *question = [BTQuestion preparationQuestion];
    return [[self pendingAnswerTo:question] answer] == BTAnswerDefault;
}

- (BOOL)task:(BTTask *)task mayDownloadSupportOfSize:(long long)size withProgram:(BTDownloadSize *)all
{
    (void)task;
    return [[self pendingAnswerTo:[BTQuestion supportQuestionWithSize:size withProgram:all]] answer] == BTAnswerDefault;
}

- (BOOL)task:(BTTask *)task mayDownloadInstallerOfSize:(long long)size changedAt:(NSDate *)date
{
    BTQuestion *question = [BTQuestion changedInstallerQuestionForName:[task name] size:size date:date];
    return [[self pendingAnswerTo:question] answer] == BTAnswerDefault;
}

- (BOOL)taskMayInstallFailedProgram:(BTTask *)task
{
    return [[self pendingAnswerTo:[BTQuestion failedProgramQuestionForName:[task name]]] answer] == BTAnswerOther;
}

- (BOOL)taskMayInstallForThisUserOnly:(BTTask *)task
{
    (void)task;
    return [[self pendingAnswerTo:[BTQuestion administratorQuestion]] answer] == BTAnswerDefault;
}

- (BTUnexpectedFileAnswer)taskDidGetUnexpectedFile:(BTTask *)task
{
    BTQuestion *question = [BTQuestion unexpectedFileQuestionForName:[task name]];
    return [[self pendingAnswerTo:question] answer] == BTAnswerOther ? BTUnexpectedFileInstall : BTUnexpectedFileCancel;
}

- (BTFolderAnswer)task:(BTTask *)task askForFolder:(BTProgramNeighbors *)neighbors
{
    BTQuestion *question = [BTQuestion folderQuestionForFile:[[task path] lastPathComponent] neighbors:neighbors];
    switch ([[self pendingAnswerTo:question] answer]) {
        case BTAnswerDefault:
            return BTFolderAnswerWhole;
        case BTAnswerOther:
            return BTFolderAnswerOnlyFile;
        case BTAnswerCancel:
            break;
    }
    return BTFolderAnswerCancel;
}

- (BTPartsAnswer)task:(BTTask *)task askForParts:(NSArray *)parts
{
    if (_installsMissing) {
        return BTPartsInstall;
    }
    switch ([[self pendingAnswerTo:[BTQuestion questionForParts:parts name:[task name]]] answer]) {
        case BTAnswerDefault:
            return BTPartsInstall;
        case BTAnswerOther:
            return BTPartsSkip;
        case BTAnswerCancel:
            break;
    }
    return BTPartsCancel;
}

- (BTProgramChoice *)task:(BTTask *)task chooseProgram:(NSArray *)choices
{
    BTPendingAnswer *pending = [self pendingAnswerTo:[BTQuestion questionForPrograms:choices name:[task name]]];
    return [pending answer] == BTAnswerDefault ? [choices objectAtIndex:[pending choice]] : nil;
}

@end
