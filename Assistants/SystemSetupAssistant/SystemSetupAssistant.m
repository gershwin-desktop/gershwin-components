/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <GSAssistantFramework.h>
#import <GSAssistantUtilities.h>
#import "SystemSetupSteps.h"

@interface SystemSetupAppDelegate : NSObject <NSApplicationDelegate>
@end

@implementation SystemSetupAppDelegate
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    NSDebugLLog(@"gwcomp", @"SystemSetupAssistant: Last window closed, terminating application");
    return YES;
}
@end

@interface SystemSetupDelegate : NSObject <GSAssistantWindowDelegate>
@end

@implementation SystemSetupDelegate

- (void)assistantWindowDidFinish:(GSAssistantWindow *)window {
    [NSApp terminate:nil];
}

- (BOOL)assistantWindow:(GSAssistantWindow *)window shouldCancelWithConfirmation:(BOOL)showConfirmation {
    if (showConfirmation) {
        NSAlert *alert = [[[NSAlert alloc] init] autorelease];
        alert.messageText = NSLocalizedString(@"Cancel Setup?", @"");
        alert.informativeText = NSLocalizedString(@"No account has been created yet.", @"");
        [alert addButtonWithTitle:NSLocalizedString(@"Cancel Setup", @"")];
        [alert addButtonWithTitle:NSLocalizedString(@"Continue Setup", @"")];
        alert.alertStyle = NSWarningAlertStyle;
        return [alert runModal] == NSAlertFirstButtonReturn;
    }
    return YES;
}

@end

@interface SystemSetupAssistant : NSObject
+ (void)showSetupAssistant;
@end

@implementation SystemSetupAssistant

+ (void)showSetupAssistant {
    GSAssistantBuilder *builder = [GSAssistantBuilder builder];
    [builder withTitle:NSLocalizedString(@"System Setup Assistant", @"")];
    [builder withIcon:[NSImage imageNamed:@"NSApplicationIcon"]];

    SSUserInfoStep *userInfoStep = [[[SSUserInfoStep alloc] init] autorelease];
    [builder addStep:userInfoStep];

    /* Created with the framework's Directory Services step, shared with
     * the Setup Assistant. */
    [builder addStep:[[[GSAccountCreationStep alloc] initWithAccountDetails:userInfoStep] autorelease]];

    GSCompletionStep *doneStep = [[[GSCompletionStep alloc]
        initWithCompletionMessage:NSLocalizedString(@"Your account is ready. Log out, then log in with your account name and password.", @"")
                          success:YES] autorelease];
    /* The message is shown under the check mark; the description above it
     * would only repeat it. */
    doneStep.stepDescription = NSLocalizedString(@"Setup is finished.", @"");
    [builder addStep:doneStep];

    GSAssistantWindow *assistant = [builder build];
    /* The window keeps only a weak reference to its delegate, which lives
     * as long as the application. */
    assistant.delegate = [[SystemSetupDelegate alloc] init];
    [assistant showWindow:nil];
    [assistant.window makeKeyAndOrderFront:nil];
}

@end

// Main application entry point
int main(int argc, const char * argv[]) {
    (void)argc; (void)argv;
    @autoreleasepool {
        [NSApplication sharedApplication];
        
        // Set up application delegate to ensure proper termination
        SystemSetupAppDelegate *appDelegate = [[SystemSetupAppDelegate alloc] init];
        [NSApp setDelegate:appDelegate];
        
        // Create menu bar
        NSMenu *mainMenu = [[NSMenu alloc] init];
        NSMenuItem *appMenuItem = [[NSMenuItem alloc] init];
        [mainMenu addItem:appMenuItem];
        [NSApp setMainMenu:mainMenu];
        
        NSMenu *appMenu = [[NSMenu alloc] init];
        NSMenuItem *quitMenuItem = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Quit", @"Menu item") action:@selector(terminate:) keyEquivalent:@"q"];
        [appMenu addItem:quitMenuItem];
        [appMenuItem setSubmenu:appMenu];
        
        // Show the assistant immediately
        [SystemSetupAssistant showSetupAssistant];
        
        [NSApp run];
        
        [appDelegate release];
    }
    return 0;
}
