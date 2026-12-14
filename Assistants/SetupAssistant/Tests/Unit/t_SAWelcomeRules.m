/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
/* t_SAWelcomeRules.m - whom the first-run assistant greets at login, what
 * the password fields allow, and what its root run is allowed to do.
 * Headless. */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SAWelcomeRules.h"

static NSDictionary *usersWithAdmin(id noPassword)
{
  NSMutableDictionary *admin = [NSMutableDictionary dictionaryWithObjectsAndKeys:
    @"admin", @"username", @"Administrator", @"realName", [NSNumber numberWithInt:5000], @"uid", nil];
  if (noPassword != nil)
    {
      [admin setObject:noPassword forKey:@"noPassword"];
    }
  return [NSDictionary dictionaryWithObject:admin forKey:@"admin"];
}

static NSString *stepNames(NSArray *steps)
{
  return [[steps valueForKey:@"name"] componentsJoinedByString:@","];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("the account")
    NSDictionary *fresh = usersWithAdmin([NSNumber numberWithBool:YES]);
    PASS(SAAccountHasNoPassword(fresh, @"admin"), "the admin of a new system has no password");
    PASS(!SAAccountHasNoPassword(usersWithAdmin(nil), @"admin"), "an account with a password has one");
    PASS(!SAAccountHasNoPassword(usersWithAdmin([NSNumber numberWithBool:NO]), @"admin"),
      "noPassword set to NO means a password");
    /* The same reading as LoginWindow's automatic login, so the two never
     * disagree about whether the account has a password. */
    PASS(SAAccountHasNoPassword(usersWithAdmin(@"YES"), @"admin"),
      "noPassword written as text counts as LoginWindow counts it");
    PASS(!SAAccountHasNoPassword(usersWithAdmin(@"NO"), @"admin"),
      "and NO as text is a password");
    PASS(!SAAccountHasNoPassword(usersWithAdmin([NSArray array]), @"admin"),
      "a noPassword that cannot be read as yes or no is a password");
    PASS(!SAAccountHasNoPassword(fresh, @"guest"), "an account Directory Services does not hold");
    PASS(!SAAccountHasNoPassword(nil, @"admin"), "no Users.plist at all");
    PASS(!SAAccountHasNoPassword((NSDictionary *)@"broken", @"admin"), "a Users.plist that is not a dictionary");
    PASS_EQUAL(SAAccountDisplayName(fresh, @"admin"), @"Administrator", "the account is called by its full name");
    PASS_EQUAL(SAAccountDisplayName(fresh, @"guest"), @"guest", "or by its account name without one");
  END_SET("the account")

  START_SET("who is greeted at login")
    NSDictionary *fresh = usersWithAdmin([NSNumber numberWithBool:YES]);
    PASS(SAWelcomeNeededAtLogin(fresh, @"admin", NO), "the first login of a new system");
    PASS(!SAWelcomeNeededAtLogin(fresh, @"admin", YES), "but only once");
    PASS(!SAWelcomeNeededAtLogin(usersWithAdmin(nil), @"admin", NO),
      "not an account that was given a password");
    PASS(!SAWelcomeNeededAtLogin(nil, @"root", NO), "not an account of the operating system");
    PASS_EQUAL(SAWelcomeMarkerPath(@"/Local/Users/admin"),
      @"/Local/Users/admin/Library/Preferences/.SetupAssistantDone",
      "the marker is where gershwin-session looks for it");
  END_SET("who is greeted at login")

  START_SET("the password fields")
    PASS(SAPasswordStateFor(@"", @"") == SAPasswordSkipped, "both empty skips the step");
    PASS(SAPasswordStateFor(nil, nil) == SAPasswordSkipped, "nothing typed skips the step");
    PASS(SAPasswordStateFor(@"Secret12", @"") == SAPasswordIncomplete, "typed once is not finished");
    PASS(SAPasswordStateFor(@"Secret12", @"Secret1") == SAPasswordMismatch, "the two must be the same");
    PASS(SAPasswordStateFor(@"", @"Secret12") == SAPasswordMismatch, "only verified is a mismatch");
    PASS(SAPasswordStateFor(@"Secret12", @"Secret12") == SAPasswordReady, "the same twice is a password");
    PASS(SAPasswordStateFor(@"two\nlines", @"two\nlines") == SAPasswordUnusable,
      "a line break would cut the password short");
    PASS(SAPasswordStateFor(@"Grüße für alle", @"Grüße für alle") == SAPasswordReady,
      "spaces and letters of any language are fine");
  END_SET("the password fields")

  START_SET("what the root run does")
    NSDictionary *all = [NSDictionary dictionaryWithObjectsAndKeys:
      @"Secret12", SARequestPassword, [NSNumber numberWithBool:YES], SARequestTurnOffRemoteLogin,
      @"de", SARequestKeyboardLayout, @"nodeadkeys", SARequestKeyboardVariant, nil];
    NSArray *steps = SARootSteps(all, @"admin");
    PASS_EQUAL(stepNames(steps), @"keyboard,remote-login,password",
      "the password comes last, so sudo's stays valid for the rest");
    PASS_EQUAL([[steps objectAtIndex:0] objectForKey:@"layout"], @"de", "the layout is saved");
    PASS_EQUAL([[steps objectAtIndex:0] objectForKey:@"variant"], @"nodeadkeys", "with its variant");
    PASS_EQUAL([[steps objectAtIndex:1] objectForKey:@"command"],
      ([NSArray arrayWithObjects:SASharingHelper, @"ssh-stop", nil]),
      "Remote Login is turned off the way the Sharing pane does it");
    PASS_EQUAL([[steps objectAtIndex:2] objectForKey:@"command"],
      ([NSArray arrayWithObjects:SADirectoryTool, @"user", @"passwd", @"admin", @"--no-prompt", nil]),
      "the password is set with dscli for the account sudo ran for");
    PASS_EQUAL([[steps objectAtIndex:2] objectForKey:@"input"], @"Secret12",
      "on its standard input, never on a command line");

    PASS_EQUAL(stepNames(SARootSteps([NSDictionary dictionary], @"admin")), @"",
      "an empty request does nothing");
    PASS_EQUAL(stepNames(SARootSteps([NSDictionary dictionaryWithObject:[NSNumber numberWithBool:NO]
                                                                 forKey:SARequestTurnOffRemoteLogin], @"admin")), @"",
      "Remote Login left on is not touched");
    PASS(SARootSteps(all, @"") == nil, "nobody to act for, nothing done");
    PASS(SARootSteps(all, nil) == nil, "nor without an account");
    PASS(SARootSteps((NSDictionary *)[NSArray array], @"admin") == nil, "a request that is not a dictionary");
    PASS(SARootSteps([NSDictionary dictionaryWithObject:@"x" forKey:@"User"], @"admin") == nil,
      "a key it does not know, such as another account, is refused");
    PASS(SARootSteps([NSDictionary dictionaryWithObject:@"de;rm -rf /" forKey:SARequestKeyboardLayout], @"admin") == nil,
      "a layout that is no layout name is refused");
    PASS(SARootSteps([NSDictionary dictionaryWithObject:@"nodeadkeys" forKey:SARequestKeyboardVariant], @"admin") == nil,
      "a variant without a layout is refused");
    PASS(SARootSteps([NSDictionary dictionaryWithObject:@"a\nb" forKey:SARequestPassword], @"admin") == nil,
      "a password with a line break is refused");
    PASS(SARootSteps([NSDictionary dictionaryWithObject:@"" forKey:SARequestPassword], @"admin") == nil,
      "an empty password is refused");
    PASS(SARootSteps([NSDictionary dictionaryWithObject:[NSNumber numberWithInt:5] forKey:SARequestPassword], @"admin") == nil,
      "a password that is not text is refused");
    PASS(SAIsKeyboardName(@"latam") && SAIsKeyboardName(@"us(intl)") && SAIsKeyboardName(@"dvorak-l"),
      "the names setxkbmap uses are layouts");
    PASS(!SAIsKeyboardName(@"") && !SAIsKeyboardName(@"de us") && !SAIsKeyboardName(@"../x"),
      "nothing else is");
  END_SET("what the root run does")

  START_SET("the root run's report")
    NSString *report = @"begin\ndone keyboard\nsshd could not be stopped\ndone password\n";
    PASS(([SADoneSteps(report) isEqual:[NSSet setWithObjects:@"keyboard", @"password", nil]]),
      "the steps that worked");
    PASS(SARootRunStarted(report), "it ran");
    PASS_EQUAL(SARootProblems(report), [NSArray arrayWithObject:@"sshd could not be stopped"],
      "the reasons for the rest");
    PASS(!SARootRunStarted(@""), "a password refused to sudo means it never ran");
    PASS(!SARootRunStarted(@"sudo: a password is required\n"), "whatever sudo says");
  END_SET("the root run's report")

  [arp release];
  return 0;
}
