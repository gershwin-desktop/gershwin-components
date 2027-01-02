/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <GSAssistantFramework.h>
#import "InstallationSteps.h"

@interface InstallationAppDelegate : NSObject <NSApplicationDelegate>
@end

@implementation InstallationAppDelegate
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    (void)sender;
    return YES;
}
@end

@interface InstallationDelegate : NSObject <GSAssistantWindowDelegate,
                                            IADiskSelectionDelegate,
                                            IAInstallProgressDelegate,
                                            IAWelcomeDelegate>
{
    @public
    IADiskInfo *_selectedDisk;
    IAISORoute *_isoRoute;
    BOOL _useISO;
    IADiskSelectionStep *_diskStep;
    GSCompletionStep *_completionStep;
    IAInstallProgressStep *_progressStep;
    IAConfirmStep *_confirmStep;
    GSAssistantWindow *_assistantWindow;
    IALogWindowController *_logWindowController;
    BOOL _installSucceeded;
}
@end

@implementation InstallationDelegate

- (void)dealloc
{
    [_selectedDisk release];
    [_isoRoute release];
    [_logWindowController release];
    /* _progressStep, _confirmStep, _assistantWindow are not owned */
    [super dealloc];
}

- (void)assistantWindowDidFinish:(GSAssistantWindow *)window {
    (void)window;
    if (_installSucceeded) {
        NSDebugLLog(@"gwcomp", @"InstallationDelegate: assistantWindowDidFinish - restarting system");
        NSTask *task = [[NSTask alloc] init];
        [task setLaunchPath:@"/usr/bin/env"];
        [task setArguments:@[@"sudo", @"-A", @"-E", @"shutdown", @"-r", @"now"]];
        @try {
            [task launch];
        } @catch (NSException *ex) {
            NSDebugLLog(@"gwcomp", @"InstallationDelegate: restart failed: %@", ex);
        }
        [task release];
    }
    [NSApp terminate:nil];
}

- (BOOL)assistantWindow:(GSAssistantWindow *)window shouldCancelWithConfirmation:(BOOL)showConfirmation {
    (void)window;
    if (showConfirmation) {
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:NSLocalizedString(@"Cancel Installation?", @"")];
        [alert setInformativeText:NSLocalizedString(@"Are you sure you want to cancel?", @"")];
        [alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"")];
        [alert addButtonWithTitle:NSLocalizedString(@"Continue", @"")];
        [alert setAlertStyle:NSWarningAlertStyle];
        NSModalResponse response = [alert runModal];
        [alert release];
        return response == NSAlertFirstButtonReturn;
    }
    return YES;
}

- (void)assistantWindow:(GSAssistantWindow *)window willShowStep:(id<GSAssistantStepProtocol>)step
{
    (void)window;
    if (_confirmStep && step == (id<GSAssistantStepProtocol>)_confirmStep) {
        NSDebugLLog(@"gwcomp", @"InstallationDelegate: updating confirm step with disk %@", _selectedDisk.devicePath);
        [_confirmStep updateWithDisk:_selectedDisk ISOFileSystem:[_diskStep selectedFileSystem]];
    }
}

- (void)assistantWindow:(GSAssistantWindow *)window didShowStep:(id<GSAssistantStepProtocol>)step
{
    (void)window;
    /* Auto-start installation when the progress step becomes visible */
    if (_progressStep && step == (id<GSAssistantStepProtocol>)_progressStep) {
        NSDebugLLog(@"gwcomp", @"InstallationDelegate: progress step appeared, starting installation to %@",
              _selectedDisk.devicePath);
        [_progressStep startInstallationToDisk:_selectedDisk
                                    fileSystem:[_diskStep selectedFileSystem]];
    }
}

- (void)diskSelectionStep:(id)step didSelectDisk:(IADiskInfo *)disk {
    (void)step;
    [_selectedDisk release];
    _selectedDisk = [disk retain];
    NSDebugLLog(@"gwcomp", @"InstallationDelegate: disk selected: %@", _selectedDisk.devicePath);
}

- (void)welcomeStep:(id)step didChooseISO:(BOOL)useISO {
    (void)step;
    _useISO = useISO;

    // A disk picked for the other route may not be offered by this one
    [_selectedDisk release];
    _selectedDisk = nil;
    [_diskStep setISOFileSystems:useISO ? [_isoRoute fileSystems] : nil];

    _progressStep.stepDescription = useISO
        ? NSLocalizedString(@"Copying the live system to the selected disk", @"")
        : NSLocalizedString(@"Installing the system to the selected disk", @"");
    _completionStep.completionMessage = useISO
        ? NSLocalizedString(@"The disk is ready.\nStarting the computer from it runs the live system.", @"")
        : NSLocalizedString(@"The operating system has been installed successfully.\nPlease restart your computer to boot from the new disk.", @"");
}

- (void)installProgressDidFinish:(BOOL)success {
    NSDebugLLog(@"gwcomp", @"InstallationDelegate: installation finished, success=%d", success);
    _installSucceeded = success;
    if (success && _assistantWindow) {
        [_assistantWindow goToNextStep];
    } else if (!success && _assistantWindow) {
        /* The framework's error page marks the step that failed and,
         * since closing the installer quits it, offers Quit. */
        [_assistantWindow showErrorPageWithTitle:NSLocalizedString(@"Installation Failed", @"")
            message:NSLocalizedString(@"The installation did not finish. Choose Installer Log from the Window menu to see what went wrong.", @"")];
    }
}

- (void)showLog:(id)sender {
    (void)sender;
    if (_logWindowController) {
        [[_logWindowController window] makeKeyAndOrderFront:nil];
    }
}

@end

int main(int argc, const char *argv[]) {
    (void)argc;
    (void)argv;
    @autoreleasepool {
        [NSApplication sharedApplication];
        
        InstallationAppDelegate *appDelegate = [[InstallationAppDelegate alloc] init];
        [NSApp setDelegate:appDelegate];
        
        /* Standard menu bar, plus the classic Installer Log item in the
         * Window menu. */
        [GSAssistantWindow setupMainMenu];
        NSMenu *windowMenu = [NSApp windowsMenu];
        [windowMenu addItem:[NSMenuItem separatorItem]];
        NSMenuItem *logMenuItem = (NSMenuItem *)[windowMenu addItemWithTitle:NSLocalizedString(@"Installer Log", @"")
                                                                      action:@selector(showLog:)
                                                               keyEquivalent:@"L"];

        InstallationDelegate *delegate = [[InstallationDelegate alloc] init];
        
        IAISORoute *isoRoute = IACheckISORoute();
        IAWelcomeStep *welcomeStep = [[IAWelcomeStep alloc] initWithRoute:isoRoute];
        IALicenseStep *licenseStep = nil;
        if ([GSLocalizedContentManager hasLicenseContent]) {
            licenseStep = [[IALicenseStep alloc] init];
        }
        IADiskSelectionStep *diskStep = [[IADiskSelectionStep alloc] init];
        IAConfirmStep *confirmStep = [[IAConfirmStep alloc] init];
        IAInstallProgressStep *progressStep = [[IAInstallProgressStep alloc] init];

        /* Use framework's GSCompletionStep for the success/restart page */
        NSString *completionMsg = NSLocalizedString(
            @"The operating system has been installed successfully.\nPlease restart your computer to boot from the new disk.",
            @"");
        GSCompletionStep *completionStep = [[GSCompletionStep alloc]
            initWithCompletionMessage:completionMsg success:YES];
        completionStep.title = NSLocalizedString(@"Finished", @"");
        completionStep.stepDescription = NSLocalizedString(@"Installation complete", @"");
        completionStep.customContinueTitle = NSLocalizedString(@"Restart", @"");
        completionStep.hideNavigationButtons = NO;

        /* Create log window controller */
        IALogWindowController *logWC = [[IALogWindowController alloc] init];

        [welcomeStep setDelegate:delegate];
        [diskStep setDelegate:delegate];
        delegate->_isoRoute = [isoRoute retain];
        delegate->_diskStep = diskStep;
        delegate->_completionStep = completionStep;
        [progressStep setDelegate:delegate];
        [progressStep setLogWindowController:logWC];
        delegate->_progressStep = progressStep;
        delegate->_confirmStep = confirmStep;
        delegate->_logWindowController = logWC;

        /* Wire Installer Log menu item to delegate */
        [logMenuItem setTarget:delegate];
        
        GSAssistantBuilder *builder = [GSAssistantBuilder builder];
        [builder withTitle:NSLocalizedString(@"Install Operating System", @"")];
        [builder withIcon:[NSImage imageNamed:@"NSComputer"]];
        [builder allowingCancel:YES];
        
        [builder addStep:welcomeStep];
        if (licenseStep) {
            [builder addStep:licenseStep];
        }
        [builder addStep:diskStep];
        [builder addStep:confirmStep];
        [builder addStep:progressStep];
        [builder addStep:completionStep];
        
        GSAssistantWindow *assistant = [builder build];
        [assistant setDelegate:delegate];
        delegate->_assistantWindow = assistant;
        [[assistant window] makeKeyAndOrderFront:nil];
        
        [NSApp run];
        
        [appDelegate release];
    }
    return 0;
}
