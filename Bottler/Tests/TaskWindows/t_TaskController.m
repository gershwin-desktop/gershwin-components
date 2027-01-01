/* t_TaskController.m - the windows of one installation against a stand-in
   task: every question answered each way, canceling in every state, and one
   call to the delegate at the end.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "Testing.h"
#import "BTStandInTask.h"
#import "BTTaskController.h"

static NSString * const madePath = @"/nowhere/Made Pad.app";

@interface Listener : NSObject <BTTaskControllerDelegate>
{
@public
    NSUInteger calls;
    NSString *path;
    BOOL launch;
    BOOL wasOnMainThread;
    BOOL isInsideCall;
    BOOL cameInsideCall;
    BTTaskController *owned;
}
@end

@implementation Listener
- (void)taskController:(BTTaskController *)controller didFinishWithPath:(NSString *)aPath launch:(BOOL)isLaunch
{
    (void)controller;
    calls++;
    path = [aPath copy];
    launch = isLaunch;
    wasOnMainThread = [NSThread isMainThread];
    cameInsideCall = cameInsideCall || isInsideCall;
    /* As the application does. */
    [owned release];
    owned = nil;
}
@end

static Listener *listener;
static BTStandInTask *task;

static BOOL waitFor(BOOL (^condition)(void))
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:20];
    while (!condition()) {
        if ([end timeIntervalSinceNow] < 0) {
            return NO;
        }
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
        [pool release];
    }
    return YES;
}

static void waitSeconds(NSTimeInterval seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    waitFor(^BOOL { return [end timeIntervalSinceNow] <= 0; });
}

static BTTaskController *controllerWith(BTStandInScript script)
{
    listener = [Listener new];
    task = [[BTStandInTask alloc] initWithName:@"Pad" script:script];
    BTTaskController *controller = [[BTTaskController alloc] initWithTask:task];
    [controller setDelegate:listener];
    listener->owned = controller;
    return controller;
}

static BTTaskController *started(BTStandInScript script)
{
    BTTaskController *controller = controllerWith(script);
    listener->isInsideCall = YES;
    [controller start];
    listener->isInsideCall = NO;
    return controller;
}

static void cancelNow(BTTaskController *controller)
{
    listener->isInsideCall = YES;
    [controller cancel];
    listener->isInsideCall = NO;
}

static BTQuestionPanel *openQuestion(BTTaskController *controller, NSString *title)
{
    return waitFor(^BOOL { return [[controller questionPanel] isVisible]; })
        && [[[[controller questionPanel] question] title] hasPrefix:title] ? [controller questionPanel] : nil;
}

static void press(BTTaskController *controller, BTAnswer answer)
{
    [[[controller questionPanel] buttonForAnswer:answer] performClick:nil];
}

/* The delegate heard of it once, properly, and nothing is left on the screen. */
static BOOL endedWith(NSString *path, BOOL launch)
{
    BOOL ended = waitFor(^BOOL { return listener->calls > 0; });
    waitSeconds(0.1);
    BOOL isClean = YES;
    for (NSWindow *window in [NSApp windows]) {
        if ([window isVisible] && ([window isKindOfClass:[BWProgressPanel class]]
                                   || [window isKindOfClass:[BTQuestionPanel class]]
                                   || [[window title] isEqual:@"Installation Log"])) {
            isClean = NO;
        }
    }
    BOOL isRight = ended && isClean && listener->calls == 1 && listener->wasOnMainThread && !listener->cameInsideCall
        && (path == listener->path || [path isEqual:listener->path]) && listener->launch == launch;
    if (!isRight) {
        NSLog(@"calls %lu path %@ launch %d main %d inside %d clean %d", (unsigned long)listener->calls, listener->path,
              listener->launch, listener->wasOnMainThread, listener->cameInsideCall, isClean);
    }
    return isRight;
}

static NSString *logText(BTTaskController *controller)
{
    NSScrollView *scroll = [[[[controller logWindow] contentView] subviews] objectAtIndex:0];
    return [[scroll documentView] string];
}

static NSString *canceledIn(NSError **error)
{
    *error = [BTStandInTask cancellation];
    return nil;
}

static NSString *waitUntilCanceled(BTTask *aTask, NSError **error)
{
    while (![aTask isCanceled]) {
        [NSThread sleepForTimeInterval:0.02];
    }
    return canceledIn(error);
}

static NSButton *buttonIn(NSView *view)
{
    for (NSView *inside in [view subviews]) {
        if ([inside isKindOfClass:[NSButton class]]) {
            return (NSButton *)inside;
        }
    }
    return nil;
}

static void sendKey(NSWindow *window, NSString *characters)
{
    NSEvent *event = [NSEvent keyEventWithType:NSKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
        windowNumber:[window windowNumber] context:nil characters:characters charactersIgnoringModifiers:characters
        isARepeat:NO keyCode:0];
    /* The way the application hands on a key. */
    if (![window performKeyEquivalent:event]) {
        [window sendEvent:event];
    }
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    __block BTTaskController *controller;
    __block NSInteger answer;
    [NSApplication sharedApplication];
    [NSApp finishLaunching];

    START_SET("no administrator's password")
        BTStandInScript script = ^NSString *(BTStandInTask *aTask, NSError **error) {
            answer = [[aTask delegate] taskMayInstallForThisUserOnly:aTask];
            return answer ? waitUntilCanceled(aTask, error) : canceledIn(error);
        };
        controller = started(script);
        PASS(openQuestion(controller, @"Install it only for you?") != nil, "asks whether for this person only");
        press(controller, BTAnswerDefault);
        PASS(waitFor(^BOOL { return answer == YES && [controller questionPanel] == nil; }), "Only for Me goes on");
        cancelNow(controller);
        PASS(endedWith(nil, NO), "and it can still be canceled");
        controller = started(script);
        openQuestion(controller, @"Install it only");
        press(controller, BTAnswerCancel);
        PASS(endedWith(nil, NO) && answer == NO, "Cancel ends it");
    END_SET("no administrator's password")

    START_SET("software for all Windows programs")
        BTStandInScript script = ^NSString *(BTStandInTask *aTask, NSError **error) {
            answer = [[aTask delegate] task:aTask mayDownloadSupportOfSize:198000000 withProgram:nil];
            if (!answer) {
                return canceledIn(error);
            }
            [[aTask delegate] task:aTask didBegin:@"Downloading..."];
            return waitUntilCanceled(aTask, error);
        };
        controller = started(script);
        PASS(openQuestion(controller, @"Install the software") != nil, "is asked for");
        PASS([controller progressPanel] == nil, "before any progress shows");
        press(controller, BTAnswerDefault);
        PASS(waitFor(^BOOL { return [[controller progressPanel] isVisible] && answer == YES; }), "Install goes on");
        PASS([controller questionPanel] == nil, "the question is gone");
        cancelNow(controller);
        PASS(endedWith(nil, NO), "and it can still be canceled");
        controller = started(script);
        openQuestion(controller, @"Install");
        press(controller, BTAnswerCancel);
        PASS(endedWith(nil, NO) && answer == NO, "Cancel ends it without a word");
        controller = started(script);
        sendKey(openQuestion(controller, @"Install"), @"\e");
        PASS(endedWith(nil, NO) && answer == NO, "so does Escape");
        controller = started(script);
        sendKey(openQuestion(controller, @"Install"), @"\r");
        PASS(waitFor(^BOOL { return [[controller progressPanel] isVisible] && answer == YES; }), "Return installs");
        cancelNow(controller);
        PASS(endedWith(nil, NO), "canceled again");
    END_SET("software for all Windows programs")

    START_SET("the folder of a program")
        for (NSNumber *button in @[@(BTAnswerDefault), @(BTAnswerOther), @(BTAnswerCancel)]) {
            __block BTFolderAnswer answer = BTFolderAnswerCancel;
            controller = started(^NSString *(BTStandInTask *aTask, NSError **error) {
                BTProgramNeighbors *neighbors = [[[BTProgramNeighbors alloc] init] autorelease];
                [neighbors setValue:@"/Downloads/Gain" forKey:@"folder"];
                answer = [[aTask delegate] task:aTask askForFolder:neighbors];
                return canceledIn(error);
            });
            PASS(openQuestion(controller, @"Use the whole folder \"Gain\"?") != nil, "is asked about");
            press(controller, [button integerValue]);
            PASS(endedWith(nil, NO) && answer == ([button integerValue] == BTAnswerDefault ? BTFolderAnswerWhole
                 : [button integerValue] == BTAnswerOther ? BTFolderAnswerOnlyFile : BTFolderAnswerCancel), "each button is its answer");
        }
    END_SET("the folder of a program")

    START_SET("required parts")
        BTStandInScript script = ^NSString *(BTStandInTask *aTask, NSError **error) {
            [[aTask delegate] task:aTask didBegin:@"Looking at what was installed..."];
            answer = [[aTask delegate] task:aTask askForParts:@[[BTStandInTask partWithTitle:@"Visual Basic 6 runtime" size:0]]];
            return answer == BTPartsCancel ? canceledIn(error) : madePath;
        };
        controller = started(script);
        PASS(openQuestion(controller, @"Install required parts?") != nil, "are asked for");
        PASS_EQUAL([[[controller progressPanel] row] status], @"Waiting for your answer...", "the row says who has to act");
        press(controller, BTAnswerDefault);
        PASS(openQuestion(controller, @"Made Pad is ready.") != nil && answer == BTPartsInstall, "Install");
        PASS([logText(controller) rangeOfString:@"Visual Basic 6 runtime\n-> Install\n"].length > 0, "the log keeps the answer");
        press(controller, BTAnswerCancel);
        PASS(endedWith(madePath, NO), "Done");
        controller = started(script);
        openQuestion(controller, @"Install");
        press(controller, BTAnswerOther);
        PASS(openQuestion(controller, @"Made Pad is ready.") != nil && answer == BTPartsSkip, "Skip");
        press(controller, BTAnswerDefault);
        PASS(endedWith(madePath, YES), "Open");
        controller = started(script);
        openQuestion(controller, @"Install");
        press(controller, BTAnswerCancel);
        PASS(endedWith(nil, NO) && answer == BTPartsCancel, "Cancel");
        controller = controllerWith(script);
        [controller setInstallsMissing:YES];
        [controller setLaunchesWhenReady:YES];
        [controller start];
        PASS(endedWith(madePath, YES) && answer == BTPartsInstall, "nothing is asked when all was said before");
    END_SET("required parts")

    START_SET("another file than the expected one")
        BTStandInScript script = ^NSString *(BTStandInTask *aTask, NSError **error) {
            answer = [[aTask delegate] taskDidGetUnexpectedFile:aTask];
            return answer == BTUnexpectedFileInstall ? madePath : canceledIn(error);
        };
        controller = started(script);
        PASS(openQuestion(controller, @"Install Pad anyway?") != nil, "is asked about");
        press(controller, BTAnswerOther);
        PASS(openQuestion(controller, @"Made Pad is ready.") != nil && answer == BTUnexpectedFileInstall, "Install Anyway");
        press(controller, BTAnswerCancel);
        PASS(endedWith(madePath, NO), "Done");
        for (NSString *key in @[@"\r", @"\e"]) {
            controller = started(script);
            sendKey(openQuestion(controller, @"Install"), key);
            PASS(endedWith(nil, NO) && answer == BTUnexpectedFileCancel, "%s cancels",
                 [key isEqual:@"\r"] ? "Return" : "Escape");
        }
        controller = started(script);
        openQuestion(controller, @"Install");
        [controller cancel];
        PASS(endedWith(nil, NO) && answer == BTUnexpectedFileCancel, "so does stopping");
    END_SET("another file than the expected one")

    START_SET("a program that failed our test")
        BTStandInScript script = ^NSString *(BTStandInTask *aTask, NSError **error) {
            answer = [[aTask delegate] taskMayInstallFailedProgram:aTask];
            return answer ? madePath : canceledIn(error);
        };
        controller = started(script);
        openQuestion(controller, @"Install Pad anyway?");
        press(controller, BTAnswerOther);
        PASS(openQuestion(controller, @"Made Pad is ready.") != nil && answer == YES, "can be tried");
        press(controller, BTAnswerCancel);
        PASS(endedWith(madePath, NO), "Done");
        controller = started(script);
        sendKey(openQuestion(controller, @"Install"), @"\r");
        PASS(endedWith(nil, NO) && answer == NO, "Return cancels");
    END_SET("a program that failed our test")

    START_SET("which program")
        NSArray *choices = @[[[[BTProgramChoice alloc] initWithName:@"PuTTY" program:@"C:\\P\\putty.exe" isWindowProgram:YES] autorelease],
                             [[[BTProgramChoice alloc] initWithName:@"PuTTY" program:@"C:\\P\\pageant.exe" isWindowProgram:YES] autorelease]];
        __block BTProgramChoice *chosen;
        BTStandInScript script = ^NSString *(BTStandInTask *aTask, NSError **error) {
            chosen = [[aTask delegate] task:aTask chooseProgram:choices];
            return chosen == nil ? canceledIn(error) : madePath;
        };
        controller = started(script);
        NSPopUpButton *menu = [openQuestion(controller, @"Which program") menuButton];
        PASS_EQUAL([menu itemTitles], (@[@"PuTTY (putty.exe)", @"PuTTY (pageant.exe)"]), "both can be told apart");
        PASS([menu indexOfSelectedItem] == 0, "the likely one is chosen");
        press(controller, BTAnswerDefault);
        PASS(openQuestion(controller, @"Made") != nil && chosen == [choices objectAtIndex:0], "and taken");
        press(controller, BTAnswerCancel);
        PASS(endedWith(madePath, NO), "ready");
        controller = started(script);
        [[openQuestion(controller, @"Which") menuButton] selectItemAtIndex:1];
        press(controller, BTAnswerDefault);
        PASS(openQuestion(controller, @"Made") != nil && chosen == [choices objectAtIndex:1], "another one");
        PASS([logText(controller) rangeOfString:@"-> Choose \"PuTTY (pageant.exe)\""].length > 0, "the log names it");
        press(controller, BTAnswerCancel);
        endedWith(madePath, NO);
        controller = started(script);
        openQuestion(controller, @"Which");
        press(controller, BTAnswerCancel);
        PASS(endedWith(nil, NO) && chosen == nil, "none");
    END_SET("which program")

    START_SET("progress")
        __block BOOL goOn = NO;
        controller = started(^NSString *(BTStandInTask *aTask, NSError **error) {
            id<BTTaskDelegate> to = [aTask delegate];
            [to task:aTask didBegin:@"Downloading Pad 1.0..."];
            [aTask setName:@"Real Pad"];
            for (int i = 0; i <= 5000; i++) {
                [to task:aTask didDownload:i * 1000LL of:10000000];
            }
            while (!goOn) {
                [NSThread sleepForTimeInterval:0.02];
            }
            [to task:aTask didBegin:@"Installing the program..."];
            [to task:aTask installerIsShown:YES];
            while (![aTask hasFinishedInstaller]) {
                [NSThread sleepForTimeInterval:0.02];
            }
            [to task:aTask installerIsShown:NO];
            *error = [NSError errorWithDomain:@"Test" code:1 userInfo:@{NSLocalizedDescriptionKey: @"No room."}];
            return nil;
        });
        PASS(waitFor(^BOOL { return [[controller progressPanel] isVisible]
                                 && ![[[controller progressPanel] row] isIndeterminate]; }), "a download has a bar");
        PASS_EQUAL([[[controller progressPanel] row] title], @"Installing Real Pad", "the name as soon as it is known");
        PASS([[[[controller progressPanel] row] status] hasSuffix:@"of 10 MB downloaded"], "the amount");
        [[controller progressPanel] performClose:nil];
        goOn = YES;
        PASS(waitFor(^BOOL { return [[controller progressPanel] accessoryView] != nil; }), "the installer can be said to be finished");
        PASS(![[controller progressPanel] isVisible], "a window put away stays away");
        [controller showProgress];
        PASS([[controller progressPanel] isVisible], "until it is asked for");
        PASS_EQUAL([[[controller progressPanel] row] status], @"Follow the steps in the installer's window.", "says where to go on");
        [controller showLog];
        PASS([[controller logWindow] isVisible], "the log can be seen meanwhile");
        [buttonIn([[controller progressPanel] accessoryView]) performClick:nil];
        PASS(openQuestion(controller, @"Real Pad could not be installed.") != nil && [task hasFinishedInstaller],
             "the task hears of it, and an error is told");
        PASS(![[controller progressPanel] isVisible] && [[controller progressPanel] accessoryView] == nil, "in place of the progress");
        PASS_EQUAL(logText(controller), @"Downloading Pad 1.0...\nInstalling the program...\n"
                   @"The installer was said to be finished.\nNo room.\n", "the log has every step and the error");
        [[controller logWindow] orderOut:nil];
        press(controller, BTAnswerOther);
        PASS([[controller logWindow] isVisible] && [[controller questionPanel] isVisible], "Show Log answers nothing");
        sendKey([controller questionPanel], @"\e");
        PASS(endedWith(nil, NO), "Escape is OK where there is nothing else");
    END_SET("progress")

    START_SET("missing files")
        controller = controllerWith(^NSString *(BTStandInTask *aTask, NSError **error) {
            (void)aTask;
            (void)error;
            return madePath;
        });
        [task setStandInMissingFiles:@[[BTStandInTask missingFileNamed:@"nobody.dll"]]];
        [controller start];
        BTQuestionPanel *panel = openQuestion(controller, @"Made Pad is installed, but it may not start.");
        PASS(panel != nil, "are said in plain words");
        PASS([[[panel question] text] rangeOfString:@"nobody.dll"].length == 0
             && [logText(controller) rangeOfString:@"\"nobody.dll\""].length > 0, "their names are only in the log");
        press(controller, BTAnswerCancel);
        PASS(endedWith(madePath, NO), "Done");
    END_SET("missing files")

    START_SET("canceling")
        controller = controllerWith(^NSString *(BTStandInTask *aTask, NSError **error) {
            (void)aTask;
            (void)error;
            return madePath;
        });
        cancelNow(controller);
        [controller start];
        PASS(endedWith(nil, NO) && ![task hasEnded], "before the start: it never starts");

        controller = started(^NSString *(BTStandInTask *aTask, NSError **error) {
            return waitUntilCanceled(aTask, error);
        });
        cancelNow(controller);
        cancelNow(controller);
        PASS(endedWith(nil, NO), "twice, right after the start");

        __block BOOL mayEnd = NO;
        controller = started(^NSString *(BTStandInTask *aTask, NSError **error) {
            [[aTask delegate] task:aTask didBegin:@"Working..."];
            waitUntilCanceled(aTask, error);
            [[aTask delegate] task:aTask didBegin:@"Still working..."];
            while (!mayEnd) {
                [NSThread sleepForTimeInterval:0.02];
            }
            *error = [NSError errorWithDomain:@"Test" code:1 userInfo:@{NSLocalizedDescriptionKey: @"Killed."}];
            return nil;
        });
        waitFor(^BOOL { return [[controller progressPanel] isVisible]; });
        [[[[controller progressPanel] row] stopButton] performClick:nil];
        waitSeconds(0.2);
        PASS([[[[controller progressPanel] row] status] isEqual:@"Stopping..."] && listener->calls == 0,
             "the stop button: says so until the task has ended");
        PASS(![[[controller progressPanel] row] isStopEnabled], "and cannot be pressed twice");
        mayEnd = YES;
        PASS(endedWith(nil, NO), "an error that stopping caused is not told");

        controller = started(^NSString *(BTStandInTask *aTask, NSError **error) {
            [[aTask delegate] task:aTask askForParts:@[[BTStandInTask partWithTitle:@"A" size:0]]];
            return waitUntilCanceled(aTask, error);
        });
        openQuestion(controller, @"Install");
        cancelNow(controller);
        NSDate *end = [NSDate dateWithTimeIntervalSinceNow:20];
        while (listener->calls == 0 && [end timeIntervalSinceNow] > 0) {
            [[NSRunLoop currentRunLoop] runMode:NSModalPanelRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
        }
        PASS(endedWith(nil, NO), "while quitting waits in another run loop mode");

        NSArray *questions = @[^NSString *(BTStandInTask *aTask, NSError **error) {
            answer = [[aTask delegate] task:aTask mayDownloadSupportOfSize:1 withProgram:nil];
            return canceledIn(error);
        }, ^NSString *(BTStandInTask *aTask, NSError **error) {
            answer = [[aTask delegate] task:aTask askForParts:@[[BTStandInTask partWithTitle:@"A" size:0]]] != BTPartsCancel;
            return canceledIn(error);
        }, ^NSString *(BTStandInTask *aTask, NSError **error) {
            answer = [[aTask delegate] task:aTask chooseProgram:@[[[[BTProgramChoice alloc] initWithName:@"A"
                program:@"a.exe" isWindowProgram:YES] autorelease]]] != nil;
            return canceledIn(error);
        }];
        for (BTStandInScript script in questions) {
            answer = -1;
            controller = started(script);
            openQuestion(controller, @"");
            waitFor(^BOOL { return [[controller questionPanel] isVisible]; });
            cancelNow(controller);
            PASS([controller questionPanel] == nil && endedWith(nil, NO) && answer == 0, "while a question is open");
            answer = -1;
            controller = started(script);
            /* The question is on its way to this thread, which is busy. */
            [NSThread sleepForTimeInterval:0.3];
            cancelNow(controller);
            PASS(endedWith(nil, NO) && answer == 0, "just before it opens");
        }

        controller = started(^NSString *(BTStandInTask *aTask, NSError **error) {
            waitUntilCanceled(aTask, error);
            *error = nil;
            return madePath;
        });
        cancelNow(controller);
        PASS(endedWith(madePath, NO), "too late for the task: the application is told of, nothing asked");

        controller = controllerWith(^NSString *(BTStandInTask *aTask, NSError **error) {
            (void)aTask;
            (void)error;
            return madePath;
        });
        [controller setLaunchesWhenReady:YES];
        [controller start];
        [NSThread sleepForTimeInterval:0.3];
        cancelNow(controller);
        PASS(endedWith(madePath, NO), "ended meanwhile: it is not launched either");

        BTStandInScript succeeds = ^NSString *(BTStandInTask *aTask, NSError **error) {
            (void)aTask;
            (void)error;
            return madePath;
        };
        controller = started(succeeds);
        openQuestion(controller, @"Made Pad is ready.");
        cancelNow(controller);
        PASS(endedWith(madePath, NO), "while the result shows");
        controller = started(succeeds);
        openQuestion(controller, @"Made");
        press(controller, BTAnswerDefault);
        cancelNow(controller);
        PASS(endedWith(madePath, NO), "right after Open: it is not launched");
        controller = started(^NSString *(BTStandInTask *aTask, NSError **error) {
            (void)aTask;
            *error = [NSError errorWithDomain:@"Test" code:1 userInfo:@{NSLocalizedDescriptionKey: @"No room."}];
            return nil;
        });
        openQuestion(controller, @"Pad could not be installed.");
        cancelNow(controller);
        PASS(endedWith(nil, NO), "while an error shows");
    END_SET("canceling")

    START_SET("two at once")
        BTStandInScript script = ^NSString *(BTStandInTask *aTask, NSError **error) {
            [[aTask delegate] task:aTask didBegin:@"Working..."];
            if ([[aTask delegate] task:aTask askForParts:@[[BTStandInTask partWithTitle:@"A" size:0]]] == BTPartsCancel) {
                return canceledIn(error);
            }
            return waitUntilCanceled(aTask, error);
        };
        BTTaskController *first = started(script);
        Listener *firstListener = listener;
        openQuestion(first, @"Install");
        controller = started(script);
        openQuestion(controller, @"Install");
        PASS(!NSIntersectsRect([[first progressPanel] frame], [[controller progressPanel] frame]), "their progress side by side");
        PASS(!NSEqualRects([[first questionPanel] frame], [[controller questionPanel] frame]), "their questions both to be seen");
        press(first, BTAnswerDefault);
        PASS([first questionPanel] == nil && [[controller questionPanel] isVisible], "each has answers of its own");
        cancelNow(first);
        PASS(waitFor(^BOOL { return firstListener->calls == 1; }) && listener->calls == 0, "and an end of its own");
        cancelNow(controller);
        PASS(endedWith(nil, NO), "the other one ends too");
    END_SET("two at once")

    START_SET("the log window shows the log file")
        NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"t_TaskController-log-%d", getpid()]];
        BTTaskController *controller = controllerWith((BTStandInScript)0);
        BTLog *log = [BTLog beginInFolder:folder name:@"window" error:NULL];
        [controller task:nil didBeginLogAtPath:[log path]];
        [BTLog note:@"downloading https://example.org/setup.exe"];
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.5]];
        NSString *shown = nil;
        for (NSView *view in [[[controller logWindow] contentView] subviews]) {
            if ([view isKindOfClass:[NSScrollView class]]) {
                shown = [(NSTextView *)[(NSScrollView *)view documentView] string];
            }
        }
        PASS([shown rangeOfString:[log path]].length > 0, "where the file is");
        PASS([shown rangeOfString:@"https://example.org/setup.exe"].length > 0, "the address");
        [log end];
        [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
    END_SET("the log window shows the log file")

    [pool release];
    return 0;
}
