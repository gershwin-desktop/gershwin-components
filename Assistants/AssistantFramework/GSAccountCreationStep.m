/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GSAccountCreationStep.h"
#import "KeyboardManager.h"
#import "GSAssistantLocalization.h"
#import <unistd.h>

static NSString *const GSDirectoryTool = @"/System/Library/Tools/dscli";
static NSString *const GSDefaultsTool = @"/System/Library/Tools/defaults";

@implementation GSUserAccounts

+ (BOOL)isAvailable
{
    return [[NSFileManager defaultManager] isExecutableFileAtPath:GSDirectoryTool];
}

+ (NSArray<NSString *> *)commandWithArguments:(NSArray<NSString *> *)arguments asRoot:(BOOL)asRoot
{
    NSArray *tool = asRoot ? @[GSDirectoryTool] : @[@"sudo", @"-A", @"-E", GSDirectoryTool];
    return [tool arrayByAddingObjectsFromArray:arguments];
}

+ (NSArray<NSString *> *)commandSettingLanguages:(NSArray<NSString *> *)languages
                                         forUser:(NSString *)name
{
    /* -H so that the defaults tool finds the user's home, not ours. */
    return @[@"sudo", @"-A", @"-H", @"-u", name, GSDefaultsTool,
             @"write", @"NSGlobalDomain", @"NSLanguages",
             [NSString stringWithFormat:@"(%@)", [languages componentsJoinedByString:@", "]]];
}

/* nil on success, otherwise what the tool said went wrong. */
+ (NSString *)runWithArguments:(NSArray<NSString *> *)arguments input:(NSString *)input
{
    return [self runCommand:[self commandWithArguments:arguments asRoot:(getuid() == 0)] input:input];
}

+ (NSString *)runCommand:(NSArray<NSString *> *)command input:(NSString *)input
{
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:@"/usr/bin/env"];
    [task setArguments:command];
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
        [[inPipe fileHandleForWriting] writeData:[[input stringByAppendingString:@"\n"]
                                                     dataUsingEncoding:NSUTF8StringEncoding]];
    }
    [[inPipe fileHandleForWriting] closeFile];
    NSData *errData = [[errPipe fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    if ([task terminationStatus] == 0) {
        return nil;
    }
    NSString *message = [[NSString alloc] initWithData:errData encoding:NSUTF8StringEncoding];
    message = [message stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return [message length] > 0 ? message : GSAFLocalizedString(@"The command reported an error.", nil);
}

+ (NSString *)createAdministratorNamed:(NSString *)name
                              fullName:(NSString *)fullName
                              password:(NSString *)password
                               created:(BOOL *)created
{
    *created = NO;
    if (![self isAvailable]) {
        return GSAFLocalizedString(@"Directory Services is not installed, so no account can be created.", nil);
    }
    /* The first account set up on a system administers it. */
    NSString *error = [self runWithArguments:@[@"user", @"add", name, @"--realname", fullName, @"--admin"]
                                       input:nil];
    if (error != nil) {
        return error;
    }
    *created = YES;
    return [self runWithArguments:@[@"user", @"passwd", name, @"--no-prompt"] input:password];
}

@end

@implementation GSAccountCreationStep
{
    id<GSAccountDetails> _details;
    BOOL _started;
}

- (instancetype)initWithAccountDetails:(id<GSAccountDetails>)details
{
    self = [super initWithTitle:GSAFLocalizedString(@"Creating Account", nil)
                    description:GSAFLocalizedString(@"Your account is being created with the name and password you entered.", nil)
                           view:nil];
    if (self) {
        _details = details;
    }
    return self;
}

- (void)stepDidAppear
{
    if (_started) {
        return;
    }
    _started = YES;
    /* Let the page draw before the tool, and possibly the password prompt
     * of sudo, takes over. */
    [self performSelector:@selector(createAccount) withObject:nil afterDelay:0];
}

- (void)createAccount
{
    GSAssistantWindow *window = self.assistantWindow;
    NSCharacterSet *space = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    NSString *name = [[_details username] stringByTrimmingCharactersInSet:space];
    NSString *fullName = [[_details fullName] stringByTrimmingCharactersInSet:space];

    [self updateProgress:0.5 withTask:GSAFLocalizedString(@"Creating the account...", nil)];
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];

    BOOL created = NO;
    NSString *error = [GSUserAccounts createAdministratorNamed:name
                                                      fullName:fullName
                                                      password:[_details password]
                                                       created:&created];
    if (error != nil) {
        /* Until the account exists the user can pick another name (the
         * usual refusal is a name already taken) and try again. */
        NSInteger back = created ? NSNotFound : (NSInteger)[window.steps indexOfObjectIdenticalTo:(id)_details];
        _started = created;
        [window showErrorPageWithTitle:GSAFLocalizedString(@"Account Not Created", nil)
                               message:error
                   returnToStepAtIndex:back];
        return;
    }
    error = [self saveSettingsForUser:name];
    if (error != nil) {
        /* The account exists, so there is nothing to go back and correct. */
        [window showErrorPageWithTitle:GSAFLocalizedString(@"Settings Not Saved", nil)
                               message:error
                   returnToStepAtIndex:NSNotFound];
        return;
    }
    [self updateProgress:1.0 withTask:GSAFLocalizedString(@"Done.", nil)];
    self.canProceed = YES;
    [window goToNextStep];
}


- (NSString *)saveSettingsForUser:(NSString *)name
{
    NSString *error = nil;
    if (self.keyboardLayout != nil) {
        [self updateProgress:0.7 withTask:GSAFLocalizedString(@"Saving the keyboard layout...", nil)];
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        error = [GSUserAccounts runCommand:[KeyboardManager commandSavingLayout:self.keyboardLayout
                                                                         variant:self.keyboardVariant
                                                                          asRoot:(getuid() == 0)]
                                     input:nil];
    }
    if (error == nil && self.languages != nil) {
        [self updateProgress:0.9 withTask:GSAFLocalizedString(@"Saving the language...", nil)];
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        error = [GSUserAccounts runCommand:[GSUserAccounts commandSettingLanguages:self.languages forUser:name]
                                     input:nil];
    }
    return error;
}

@end
