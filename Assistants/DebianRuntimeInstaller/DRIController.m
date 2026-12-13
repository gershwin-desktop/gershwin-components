/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


//
// DRIController.m
// Debian Runtime Installer - Main Controller
//

#import "DRIController.h"
#import <GSAssistantUtilities.h>
#import "DRIIntroStep.h"
#import "DRIImageSelectionStep.h"
#import "DRIInstallationStep.h"
#import "DRICompletionStep.h"
#import "DRINextBSDOptionsStep.h"

@interface DRIController()
@property (nonatomic, strong) DRIIntroStep *introStep;
@property (nonatomic, strong) DRIImageSelectionStep *imageSelectionStep;
@property (nonatomic, strong) DRIInstallationStep *installationStep;
@property (nonatomic, strong) DRICompletionStep *completionStep;
@property (nonatomic, strong) DRINextBSDOptionsStep *nextBSDOptionsStep;
- (void)showNextBSDAssistant;
@end

@implementation DRIController

- (id)init
{
    if (self = [super init]) {
        NSDebugLLog(@"gwcomp", @"DRIController: init");
        _selectedImageURL = @"";
        _selectedImageName = @"";
        _selectedImageSize = 0;
        _installationSuccessful = NO;
    }
    return self;
}

- (void)dealloc
{
    NSDebugLLog(@"gwcomp", @"DRIController: dealloc");
    [_assistantWindow release];
    [super dealloc];
}

- (void)showAssistant
{
    NSDebugLLog(@"gwcomp", @"DRIController: showAssistant");
    
    // NextBSD builds its own Linux root and has no kld tools or rc.conf,
    // so the image download and rc.d service below do not apply there.
    if (DRIIsNextBSD()) {
        [self showNextBSDAssistant];
        return;
    }
    
    // Create step views
    _introStep = [[DRIIntroStep alloc] init];
    _imageSelectionStep = [[DRIImageSelectionStep alloc] init];
    // Removed _confirmationStep - no longer needed
    _installationStep = [[DRIInstallationStep alloc] init];
    [_installationStep setController:self];  // Set controller reference
    _completionStep = [[DRICompletionStep alloc] init];
    
    // Build the assistant using the builder
    GSAssistantBuilder *builder = [GSAssistantBuilder builder];
    [builder withTitle:NSLocalizedString(@"Debian Runtime Installer", @"")];
    [builder withIcon:[NSImage imageNamed:@"NSApplicationIcon"]];
    
    // Add introduction
    [builder addIntroductionWithMessage:@"This assistant will help you install a Debian runtime environment on your FreeBSD system."
             features:@[@"Downloads runtime images from GitHub releases",
                       @"Supports custom image URLs", 
                       @"Configures Linux compatibility layer",
                       @"Sets up automatic service startup"]];
    
    // Add configuration steps directly (not wrapped)
    [builder addStep:_imageSelectionStep];
    
    // Removed confirmation step - go directly to installation
    
    // Add our custom installation step with progress
    [builder addStep:_installationStep];
    
    // Add completion
    [builder addCompletionWithMessage:@"Debian runtime has been installed successfully!"
           success:YES];
    
    // Build and show
    _assistantWindow = [builder build];
    [_assistantWindow setDelegate:self];
    [[_assistantWindow window] makeKeyAndOrderFront:nil];
}

- (void)showNextBSDAssistant
{
    _nextBSDOptionsStep = [[DRINextBSDOptionsStep alloc] init];
    _installationStep = [[DRIInstallationStep alloc] init];
    [_installationStep setController:self];
    
    GSAssistantBuilder *builder = [GSAssistantBuilder builder];
    [builder withTitle:NSLocalizedString(@"Debian Runtime Installer", @"")];
    [builder withIcon:[NSImage imageNamed:@"NSApplicationIcon"]];
    [builder addIntroductionWithMessage:NSLocalizedString(@"This assistant sets up NextBSD's Linux root so that Linux programs run alongside native ones.", @"")
             features:@[NSLocalizedString(@"Build a Devuan Linux root with nextbsd-linux-bootstrap", @""),
                        NSLocalizedString(@"Set up sound for Linux programs", @""),
                        NSLocalizedString(@"Optionally install Firefox", @"")]];
    [builder addStep:_nextBSDOptionsStep];
    [builder addStep:_installationStep];
    [builder addCompletionWithMessage:NSLocalizedString(@"Linux programs are set up.", @"")
           success:YES];
    
    _assistantWindow = [builder build];
    [_assistantWindow setDelegate:self];
    [[_assistantWindow window] makeKeyAndOrderFront:nil];
}

#pragma mark - GSAssistantWindowDelegate

- (void)assistantWindowWillFinish:(GSAssistantWindow *)window
{
    NSDebugLLog(@"gwcomp", @"DRIController: assistantWindowWillFinish");
}

- (void)assistantWindowDidFinish:(GSAssistantWindow *)window
{
    NSDebugLLog(@"gwcomp", @"DRIController: assistantWindowDidFinish");
    [[window window] close];
    [NSApp terminate:nil];
}

- (void)assistantWindowDidCancel:(GSAssistantWindow *)window
{
    NSDebugLLog(@"gwcomp", @"DRIController: assistantWindowDidCancel");
    
    // Cancel any ongoing installations
    if (_installationStep) {
        [_installationStep cancel];
    }
    
    // Show cancellation message
    [self showInstallationError:@"Installation was cancelled by the user. Any temporary files have been cleaned up."];
}

// Step navigation delegate methods
- (void)assistantWindow:(GSAssistantWindow *)window willShowStep:(id<GSAssistantStepProtocol>)step
{
    NSDebugLLog(@"gwcomp", @"DRIController: willShowStep: %@", [step stepTitle]);
    
    // If going to installation step, pass the selected image URL
    if ([step isKindOfClass:[DRIInstallationStep class]] && _nextBSDOptionsStep) {
        DRINextBSDLinuxSetup *setup = [[DRINextBSDLinuxSetup alloc] initWithRootPath:[_nextBSDOptionsStep rootPath]];
        [setup setInstallsFirefox:[_nextBSDOptionsStep installsFirefox]];
        [(DRIInstallationStep *)step setNextBSDLinuxSetup:setup];
        [setup release];
    } else if ([step isKindOfClass:[DRIInstallationStep class]]) {
        NSString *selectedURL = [_imageSelectionStep getSelectedImageURL];
        NSDebugLLog(@"gwcomp", @"DRIController: transferring selected URL to installation step: %@", selectedURL);
        [(DRIInstallationStep *)step setSelectedImageURL:selectedURL];
    }
}

- (void)assistantWindow:(GSAssistantWindow *)window didShowStep:(id<GSAssistantStepProtocol>)step
{
    NSDebugLLog(@"gwcomp", @"DRIController: didShowStep: %@", [step stepTitle]);
    
    // Trigger loading when the image selection step appears
    if ([[step stepTitle] isEqualToString:@"Select Runtime Image"]) {
        NSDebugLLog(@"gwcomp", @"DRIController: Image selection step appeared, triggering load");
        [_imageSelectionStep stepWillAppear];
        NSDebugLLog(@"gwcomp", @"DRIController: stepWillAppear called");
    } else {
        NSDebugLLog(@"gwcomp", @"DRIController: Step is not image selection step (title: %@)", [step stepTitle]);
    }
}

- (BOOL)assistantWindow:(GSAssistantWindow *)window shouldCancelWithConfirmation:(BOOL)showConfirmation
{
    if (showConfirmation) {
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:@"Cancel Installation?"];
        [alert setInformativeText:@"Are you sure you want to cancel the installation? Any downloads in progress will be stopped and temporary files will be cleaned up."];
        [alert addButtonWithTitle:NSLocalizedString(@"Cancel Installation", @"")];
        [alert addButtonWithTitle:NSLocalizedString(@"Continue Installation", @"")];
        [alert setAlertStyle:NSWarningAlertStyle];
        
        NSModalResponse response = [alert runModal];
        [alert release];
        
        if (response == NSAlertFirstButtonReturn) {
            // User confirmed cancellation - clean up
            NSDebugLLog(@"gwcomp", @"DRIController: User confirmed cancellation, cleaning up...");
            if (_installationStep) {
                [_installationStep cancel];
            }
            
            // Show cancellation error page instead of just returning YES
            [self showInstallationError:@"Installation was cancelled by the user. Any temporary files have been cleaned up."];
            return NO; // Don't close the assistant, let the error page handle it
        }
        return NO;
    }
    return YES;
}

#pragma mark - Success and Error Handling

- (void)showInstallationSuccess:(NSString *)message
{
    NSDebugLLog(@"gwcomp", @"DRIController: showInstallationSuccess: %@", message);
    
    // Ensure we're on the main thread for UI updates
    if (![NSThread isMainThread]) {
        [self performSelectorOnMainThread:@selector(showInstallationSuccess:) 
                               withObject:message 
                            waitUntilDone:NO];
        return;
    }
    
    [_assistantWindow showSuccessPageWithTitle:@"Installation Complete" message:message];
}

- (void)showInstallationError:(NSString *)message
{
    NSDebugLLog(@"gwcomp", @"DRIController: showInstallationError: %@", message);
    
    // Ensure we're on the main thread for UI updates
    if (![NSThread isMainThread]) {
        [self performSelectorOnMainThread:@selector(showInstallationError:) 
                               withObject:message 
                            waitUntilDone:NO];
        return;
    }
    
    // Try multiple approaches to show the error
    if ([_assistantWindow respondsToSelector:@selector(showErrorPageWithTitle:message:)]) {
        NSDebugLLog(@"gwcomp", @"DRIController: calling showErrorPageWithTitle:message:");
        [_assistantWindow showErrorPageWithTitle:NSLocalizedString(@"Installation Failed", @"") message:message];
    } else if ([_assistantWindow respondsToSelector:@selector(showErrorPageWithMessage:)]) {
        NSDebugLLog(@"gwcomp", @"DRIController: calling showErrorPageWithMessage:");
        [_assistantWindow showErrorPageWithMessage:message];
    } else {
        NSDebugLLog(@"gwcomp", @"DRIController: assistant window doesn't respond to error page methods, showing alert");
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:@"Installation Failed"];
        [alert setInformativeText:message];
        [alert addButtonWithTitle:NSLocalizedString(@"OK", @"")];
        [alert setAlertStyle:NSCriticalAlertStyle];
        [alert runModal];
        [alert release];
    }
}

@end
