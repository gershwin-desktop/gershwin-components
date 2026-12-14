/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <GSAssistantFramework.h>
#import <GSAssistantUtilities.h>
#import "NetworkSetupSteps.h"

@interface NetworkSetupAppDelegate : NSObject <NSApplicationDelegate>
@end

@implementation NetworkSetupAppDelegate
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    NSDebugLLog(@"gwcomp", @"NetworkSetupAssistant: Last window closed, terminating application");
    return YES;
}
@end

@interface NetworkSetupDelegate : NSObject <GSAssistantWindowDelegate>
@end

@implementation NetworkSetupDelegate

- (void)assistantWindowWillFinish:(GSAssistantWindow *)window {
    NSDebugLLog(@"gwcomp", @"Network setup assistant will finish");
}

- (void)assistantWindowDidFinish:(GSAssistantWindow *)window {
    NSDebugLLog(@"gwcomp", @"Network setup assistant finished");
    [NSApp terminate:nil];
}

- (BOOL)assistantWindow:(GSAssistantWindow *)window shouldCancelWithConfirmation:(BOOL)showConfirmation {
    if (showConfirmation) {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = NSLocalizedString(@"Cancel Network Setup?", @"");
        alert.informativeText = NSLocalizedString(@"Nothing has been changed yet.", @"");
        [alert addButtonWithTitle:NSLocalizedString(@"Cancel Setup", @"")];
        [alert addButtonWithTitle:NSLocalizedString(@"Continue Setup", @"")];
        alert.alertStyle = NSWarningAlertStyle;
        
        NSModalResponse response = [alert runModal];
        return response == NSAlertFirstButtonReturn;
    }
    return YES;
}

@end

@interface NetworkSetupAssistant : NSObject
+ (void)showNetworkAssistant;
@end

@implementation NetworkSetupAssistant

+ (void)showNetworkAssistant {
    NSDebugLLog(@"gwcomp", @"[NetworkSetupAssistant] Starting showNetworkAssistant");
    NetworkSetupDelegate *delegate = [[NetworkSetupDelegate alloc] init];
    NSDebugLLog(@"gwcomp", @"[NetworkSetupAssistant] Created delegate: %@", delegate);
    
    // Build the assistant using the builder
    NSDebugLLog(@"gwcomp", @"[NetworkSetupAssistant] Creating builder...");
    GSAssistantBuilder *builder = [GSAssistantBuilder builder];
    NSDebugLLog(@"gwcomp", @"[NetworkSetupAssistant] Created builder: %@", builder);
    
    
    NSDebugLLog(@"gwcomp", @"[NetworkSetupAssistant] Setting title...");
    [builder withTitle:NSLocalizedString(@"Network Setup Assistant", @"")];
    
    NSDebugLLog(@"gwcomp", @"[NetworkSetupAssistant] Setting icon...");
    [builder withIcon:[NSImage imageNamed:@"NSApplicationIcon"]];
    
    NSDebugLLog(@"gwcomp", @"[NetworkSetupAssistant] Adding network config step...");
    NSNetworkConfigStep *networkConfigStep = [[NSNetworkConfigStep alloc] init];
    [builder addStep:networkConfigStep];
    [networkConfigStep release];
    
    NSDebugLLog(@"gwcomp", @"[NetworkSetupAssistant] Adding auth config step...");
    NSAuthConfigStep *authConfigStep = [[NSAuthConfigStep alloc] init];
    [builder addStep:authConfigStep];
    [authConfigStep release];
    
    NSDebugLLog(@"gwcomp", @"[NetworkSetupAssistant] Adding progress step...");
    /* Nothing in this assistant can change the network configuration
     * yet, so it ends by saying so instead of pretending to apply it. */
    NSTextField *note = [[[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 378, 80)] autorelease];
    [note setStringValue:NSLocalizedString(@"Nothing has been changed: this assistant cannot apply network settings yet. To set up the connection, open Network in System Preferences.", @"")];
    [note setBezeled:NO];
    [note setDrawsBackground:NO];
    [note setEditable:NO];
    [note setSelectable:NO];
    [[note cell] setWraps:YES];
    GSAssistantStep *summaryStep = [[[GSAssistantStep alloc]
        initWithTitle:NSLocalizedString(@"Settings Not Applied", @"")
          description:NSLocalizedString(@"Your choices were not saved.", @"")
                 view:note] autorelease];
    summaryStep.canProceed = YES;
    [builder addStep:summaryStep];
    
    GSAssistantWindow *assistant = [builder build];
    NSDebugLLog(@"gwcomp", @"[NetworkSetupAssistant] Built assistant: %@", assistant);
    
    NSDebugLLog(@"gwcomp", @"[NetworkSetupAssistant] Setting delegate...");
    assistant.delegate = delegate;
    
    NSDebugLLog(@"gwcomp", @"[NetworkSetupAssistant] Showing window...");
    [assistant showWindow:nil];
    NSDebugLLog(@"gwcomp", @"[NetworkSetupAssistant] Making window key and front...");
    [assistant.window makeKeyAndOrderFront:nil];
    NSDebugLLog(@"gwcomp", @"[NetworkSetupAssistant] Assistant window should now be visible");
}

@end

// Main application entry point
int main(int argc, const char * argv[]) {
    (void)argc; (void)argv;
    @autoreleasepool {
        [NSApplication sharedApplication];
        
        // Set up application delegate to ensure proper termination
        NetworkSetupAppDelegate *appDelegate = [[NetworkSetupAppDelegate alloc] init];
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
        [NetworkSetupAssistant showNetworkAssistant];
        
        [NSApp run];
        
        [appDelegate release];
    }
    return 0;
}
