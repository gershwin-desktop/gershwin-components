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
#import <unistd.h>

@interface SystemSetupAppDelegate : NSObject <NSApplicationDelegate>
@end

@implementation SystemSetupAppDelegate
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    NSDebugLLog(@"gwcomp", @"SystemSetupAssistant: Last window closed, terminating application");
    return YES;
}
@end

/* The account is created with dscli, the Directory Services tool that
 * login, sudo and id read users from.  Nothing else is set up here: the
 * assistant offers only what it can really do. */
static NSString *const SSDirectoryTool = @"/System/Library/Tools/dscli";

@interface SystemSetupDelegate : NSObject <GSAssistantWindowDelegate>
{
    SSUserInfoStep *_userInfoStep;
    GSProgressStep *_accountStep;
    BOOL _accountStarted;
}
- (instancetype)initWithUserInfoStep:(SSUserInfoStep *)userInfoStep
                         accountStep:(GSProgressStep *)accountStep;
@end

@implementation SystemSetupDelegate

- (instancetype)initWithUserInfoStep:(SSUserInfoStep *)userInfoStep
                         accountStep:(GSProgressStep *)accountStep
{
    if ((self = [super init])) {
        _userInfoStep = [userInfoStep retain];
        _accountStep = [accountStep retain];
    }
    return self;
}

- (void)dealloc
{
    [_userInfoStep release];
    [_accountStep release];
    [super dealloc];
}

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

- (void)assistantWindow:(GSAssistantWindow *)window didShowStep:(id<GSAssistantStepProtocol>)step
{
    if (step != (id<GSAssistantStepProtocol>)_accountStep || _accountStarted) {
        return;
    }
    _accountStarted = YES;
    /* Let the page draw before the tool, and possibly the password
     * prompt of sudo, takes over. */
    [self performSelector:@selector(createAccountInWindow:) withObject:window afterDelay:0];
}

/* Runs dscli with the given arguments, as root through sudo when the
 * assistant itself is not root, feeding input on stdin.  Returns nil on
 * success, otherwise what the tool said went wrong. */
- (NSString *)runDirectoryToolWithArguments:(NSArray *)arguments input:(NSString *)input
{
    NSTask *task = [[[NSTask alloc] init] autorelease];
    if (getuid() == 0) {
        [task setLaunchPath:SSDirectoryTool];
        [task setArguments:arguments];
    } else {
        [task setLaunchPath:@"/usr/bin/env"];
        [task setArguments:[@[@"sudo", @"-A", @"-E", SSDirectoryTool] arrayByAddingObjectsFromArray:arguments]];
    }
    NSPipe *inPipe = [NSPipe pipe];
    NSPipe *errPipe = [NSPipe pipe];
    [task setStandardInput:inPipe];
    [task setStandardOutput:[NSFileHandle fileHandleWithNullDevice]];
    [task setStandardError:errPipe];
    @try {
        [task launch];
    } @catch (NSException *exception) {
        return [exception reason];
    }
    if (input != nil) {
        [[inPipe fileHandleForWriting] writeData:[[input stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
    }
    [[inPipe fileHandleForWriting] closeFile];
    NSData *errData = [[errPipe fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    if ([task terminationStatus] == 0) {
        return nil;
    }
    NSString *message = [[[NSString alloc] initWithData:errData encoding:NSUTF8StringEncoding] autorelease];
    message = [message stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return [message length] > 0 ? message : NSLocalizedString(@"The directory tool reported an error.", @"");
}

- (void)createAccountInWindow:(GSAssistantWindow *)window
{
    NSString *name = [[_userInfoStep username] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *fullName = [[_userInfoStep fullName] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *error = nil;

    if (![[NSFileManager defaultManager] isExecutableFileAtPath:SSDirectoryTool]) {
        error = NSLocalizedString(@"Directory Services is not installed, so no account can be created.", @"");
    }
    if (error == nil) {
        [_accountStep updateProgress:0.3 withTask:NSLocalizedString(@"Creating the account...", @"")];
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        /* The first account set up on a system administers it. */
        error = [self runDirectoryToolWithArguments:@[@"user", @"add", name, @"--realname", fullName, @"--admin"]
                                              input:nil];
        if (error != nil) {
            /* Nothing was created, so the user can pick another name (the
             * usual cause is a name already taken) and try again. */
            _accountStarted = NO;
            [window showErrorPageWithTitle:NSLocalizedString(@"Account Not Created", @"")
                                   message:error
                        returnToStepAtIndex:0];
            return;
        }
    }
    if (error == nil) {
        [_accountStep updateProgress:0.7 withTask:NSLocalizedString(@"Setting the password...", @"")];
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        error = [self runDirectoryToolWithArguments:@[@"user", @"passwd", name, @"--no-prompt"]
                                              input:[_userInfoStep password]];
    }

    if (error != nil) {
        [window showErrorPageWithTitle:NSLocalizedString(@"Account Not Created", @"") message:error];
        return;
    }
    [_accountStep updateProgress:1.0 withTask:NSLocalizedString(@"Done.", @"")];
    _accountStep.canProceed = YES;
    [window goToNextStep];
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

    GSProgressStep *accountStep = [[[GSProgressStep alloc]
        initWithTitle:NSLocalizedString(@"Creating Account", @"")
          description:NSLocalizedString(@"Your account is being created with the name and password you entered.", @"")
                 view:nil] autorelease];
    [builder addStep:accountStep];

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
    assistant.delegate = [[SystemSetupDelegate alloc] initWithUserInfoStep:userInfoStep accountStep:accountStep];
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
        NSMenuItem *quitMenuItem = [[NSMenuItem alloc] initWithTitle:@"Quit" action:@selector(terminate:) keyEquivalent:@"q"];
        [appMenu addItem:quitMenuItem];
        [appMenuItem setSubmenu:appMenu];
        
        // Show the assistant immediately
        [SystemSetupAssistant showSetupAssistant];
        
        [NSApp run];
        
        [appDelegate release];
    }
    return 0;
}
