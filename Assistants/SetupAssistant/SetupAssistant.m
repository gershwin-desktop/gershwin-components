/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <GSAssistantFramework.h>
#import <KeyboardManager.h>
#import "SetupAssistantSteps.h"

@interface SetupAssistantAppDelegate : NSObject <NSApplicationDelegate>
@end

@implementation SetupAssistantAppDelegate
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    return YES;
}
@end

@interface SetupAssistantDelegate : NSObject <GSAssistantWindowDelegate>
@end

@implementation SetupAssistantDelegate

- (void)assistantWindowDidFinish:(GSAssistantWindow *)window {
    NSDebugLLog(@"gwcomp", @"SetupAssistant: did finish");
    [NSApp terminate:nil];
}

- (BOOL)assistantWindow:(GSAssistantWindow *)window shouldCancelWithConfirmation:(BOOL)showConfirmation {
    if (showConfirmation) {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = NSLocalizedString(@"Cancel Setup?", @"");
        alert.informativeText = NSLocalizedString(@"No account has been created yet.", @"");
        [alert addButtonWithTitle:NSLocalizedString(@"Cancel Setup", @"")];
        [alert addButtonWithTitle:NSLocalizedString(@"Continue Setup", @"")];
        alert.alertStyle = NSWarningAlertStyle;

        NSModalResponse response = [alert runModal];
        return response == NSAlertFirstButtonReturn;
    }
    return YES;
}

@end

@interface SetupAssistant : NSObject
+ (void)showSetupAssistant;
@end

@implementation SetupAssistant

+ (void)showSetupAssistant {
    SetupAssistantDelegate *delegate = [[SetupAssistantDelegate alloc] init];

    GSAssistantBuilder *builder = [GSAssistantBuilder builder];
    [builder withTitle:NSLocalizedString(@"Setup Assistant", @"")];
    [builder withIcon:[NSImage imageNamed:@"NSApplicationIcon"]];

    SAWelcomeStep *welcomeStep = [[SAWelcomeStep alloc] init];
    [builder addStep:welcomeStep];
    [welcomeStep release];

    SAUserAccountStep *userAccountStep = [[[SAUserAccountStep alloc] init] autorelease];
    /* Created with the framework's Directory Services step, shared with
     * the System Setup Assistant; it also saves language and keyboard. */
    GSAccountCreationStep *creationStep = [[[GSAccountCreationStep alloc] initWithAccountDetails:userAccountStep] autorelease];

    [builder addStep:[[[SALanguageKeyboardStep alloc] initWithAccountCreationStep:creationStep] autorelease]];
    [builder addStep:userAccountStep];
    [builder addStep:creationStep];

    GSCompletionStep *doneStep = [[[GSCompletionStep alloc]
        initWithCompletionMessage:NSLocalizedString(@"Your account is ready. Log out, then log in with your account name and password.", @"")
                          success:YES] autorelease];
    /* The message is shown under the check mark; the description above it
     * would only repeat it. */
    doneStep.stepDescription = NSLocalizedString(@"Setup is finished.", @"");
    [builder addStep:doneStep];

    GSAssistantWindow *assistant = [builder build];
    assistant.delegate = delegate;
    [assistant showWindow:nil];
    [assistant.window makeKeyAndOrderFront:nil];
}

@end

int main(int argc, const char * argv[]) {
    /* The chosen keyboard layout is saved by running this program again
     * as root; that run saves it and ends without a window. */
    int status = KeyboardManagerSaveLayoutMain(argc, argv);
    if (status >= 0) {
        return status;
    }
    @autoreleasepool {
        [NSApplication sharedApplication];

        SetupAssistantAppDelegate *appDelegate = [[SetupAssistantAppDelegate alloc] init];
        [NSApp setDelegate:appDelegate];

        [SetupAssistant showSetupAssistant];
        [NSApp run];

        [appDelegate release];
    }
    return 0;
}
