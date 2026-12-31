/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
/* t_SAWelcomeRules.m - whom the first-run assistant greets at login, what
 * the password fields allow, and what its root run is allowed to do.
 * Headless. */
#include <math.h>
#include <unistd.h>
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
    PASS_EQUAL(stepNames(steps), @"keyboard,sftp-stop,remote-login,password",
      "the password comes last, so sudo's stays valid for the rest");
    PASS_EQUAL([[steps objectAtIndex:0] objectForKey:@"layout"], @"de", "the layout is saved");
    PASS_EQUAL([[steps objectAtIndex:0] objectForKey:@"variant"], @"nodeadkeys", "with its variant");
    PASS_EQUAL([[steps objectAtIndex:1] objectForKey:@"command"],
      ([NSArray arrayWithObjects:SASharingHelper, @"sftp-stop", nil]),
      "File Sharing (SFTP) is turned off with Remote Login");
    PASS_EQUAL([[steps objectAtIndex:2] objectForKey:@"command"],
      ([NSArray arrayWithObjects:SASharingHelper, @"ssh-stop", nil]),
      "Remote Login is turned off the way the Sharing pane does it");
    PASS_EQUAL([[steps objectAtIndex:3] objectForKey:@"command"],
      ([NSArray arrayWithObjects:SADirectoryTool, @"user", @"passwd", @"admin", @"--no-prompt", nil]),
      "the password is set with dscli for the account sudo ran for");
    PASS_EQUAL([[steps objectAtIndex:3] objectForKey:@"input"], @"Secret12",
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
    PASS(SARootRunStarted(report), "it ran");
    PASS_EQUAL(SARootProblems(report), [NSArray arrayWithObject:@"sshd could not be stopped"],
      "the reasons for the rest");
    PASS(!SARootRunStarted(@""), "a password refused to sudo means it never ran");
    PASS(!SARootRunStarted(@"sudo: a password is required\n"), "whatever sudo says");
  END_SET("the root run's report")

  START_SET("the time zone")
    PASS(SAIsTimeZoneName(@"Europe/Berlin") && SAIsTimeZoneName(@"America/Argentina/Buenos_Aires")
         && SAIsTimeZoneName(@"Etc/GMT+5") && SAIsTimeZoneName(@"America/Port-au-Prince"),
      "the names of the zone database are zone names");
    PASS(!SAIsTimeZoneName(@"") && !SAIsTimeZoneName(@"../etc/passwd") && !SAIsTimeZoneName(@"/etc/passwd")
         && !SAIsTimeZoneName(@"Europe//Berlin") && !SAIsTimeZoneName(@"Europe/.hidden")
         && !SAIsTimeZoneName(@"Europe Berlin") && !SAIsTimeZoneName((NSString *)[NSNumber numberWithInt:1]),
      "nothing that leaves the database or is no name");

    NSString *table = @"# tz zone descriptions\n"
      @"DE\t+5230+01322\tEurope/Berlin\tmost of Germany\n"
      @"AR\t-3436-05827\tAmerica/Argentina/Buenos_Aires\tBuenos Aires (BA, CF)\n"
      @"US\t+611305-1495401\tAmerica/Anchorage\tAlaska (most areas)\n"
      @"XX\tbroken\tNowhere/Place\n"
      @"\n";
    NSArray *entries = SAZoneTableEntries(table);
    PASS([entries count] == 3, "every zone that reads, and nothing else");
    NSDictionary *berlin = [entries objectAtIndex:0];
    PASS_EQUAL([berlin objectForKey:@"zone"], @"Europe/Berlin", "the zone");
    PASS_EQUAL([berlin objectForKey:@"country"], @"DE", "its country");
    PASS(fabs([[berlin objectForKey:@"latitude"] doubleValue] - 52.5) < 0.001
         && fabs([[berlin objectForKey:@"longitude"] doubleValue] - 13.3667) < 0.001,
      "where its city is, in degrees and minutes");
    NSDictionary *south = [entries objectAtIndex:1];
    PASS([[south objectForKey:@"latitude"] doubleValue] < -34.5 && [[south objectForKey:@"longitude"] doubleValue] < -58.4,
      "south and west are negative");
    NSDictionary *anchorage = [entries objectAtIndex:2];
    PASS(fabs([[anchorage objectForKey:@"latitude"] doubleValue] - (61 + 13 / 60.0 + 5 / 3600.0)) < 0.0001
         && fabs([[anchorage objectForKey:@"longitude"] doubleValue] + (149 + 54 / 60.0 + 1 / 3600.0)) < 0.0001,
      "with seconds where the table has them");
    NSDictionary *countries = SACountryNames(@"# ISO 3166 alpha-2 country codes\nDE\tGermany\nBA\tBosnia & Herzegovina\nbroken\n");
    PASS_EQUAL(countries, ([NSDictionary dictionaryWithObjectsAndKeys:@"Germany", @"DE", @"Bosnia & Herzegovina", @"BA", nil]),
      "the country names, without comments and broken lines");
    PASS_EQUAL(SAZoneCityName(@"America/Argentina/Buenos_Aires"), @"Buenos Aires", "a zone is shown by its city");

    NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
                       [NSString stringWithFormat:@"t_SAWelcomeRules-%d", getpid()]];
    NSFileManager *files = [NSFileManager defaultManager];
    [files createDirectoryAtPath:[root stringByAppendingPathComponent:@"usr/share/zoneinfo/Europe"]
     withIntermediateDirectories:YES attributes:nil error:NULL];
    [files createDirectoryAtPath:[root stringByAppendingPathComponent:@"etc"]
     withIntermediateDirectories:YES attributes:nil error:NULL];
    [[NSData data] writeToFile:[root stringByAppendingPathComponent:@"usr/share/zoneinfo/Europe/Berlin"] atomically:NO];
    [@"Etc/UTC\n" writeToFile:[root stringByAppendingPathComponent:@"etc/timezone"] atomically:NO];
    symlink("/usr/share/zoneinfo/Etc/UTC", [[root stringByAppendingPathComponent:@"etc/localtime"] fileSystemRepresentation]);

    PASS(SAInstallTimeZone(@"Europe/Berlin", root) == nil, "an installed zone is set");
    PASS_EQUAL([files pathContentOfSymbolicLinkAtPath:[root stringByAppendingPathComponent:@"etc/localtime"]],
      @"/usr/share/zoneinfo/Europe/Berlin", "localtime links to the zone's file, from the computer's root");
    PASS_EQUAL([NSString stringWithContentsOfFile:[root stringByAppendingPathComponent:@"etc/timezone"]],
      @"Europe/Berlin\n", "and the system's own file names it");
    PASS(![files fileExistsAtPath:[root stringByAppendingPathComponent:@"var/db/zoneinfo"]],
      "a file this system does not keep is not made");
    PASS(SAInstallTimeZone(@"Asia/Tokyo", root) != nil, "a zone that is not installed is not set");
    PASS(SAInstallTimeZone(@"../../etc/passwd", root) != nil, "nor anything else");
    PASS_EQUAL([files pathContentOfSymbolicLinkAtPath:[root stringByAppendingPathComponent:@"etc/localtime"]],
      @"/usr/share/zoneinfo/Europe/Berlin", "which leaves the time zone as it was");
    [files removeItemAtPath:root error:NULL];

    NSArray *zoneSteps = SARootSteps([NSDictionary dictionaryWithObjectsAndKeys:
        @"Europe/Berlin", SARequestTimeZone, [NSNumber numberWithBool:YES], SARequestTurnOffRemoteLogin,
        @"de", SARequestKeyboardLayout, nil], @"admin");
    PASS_EQUAL([zoneSteps valueForKey:@"name"], ([NSArray arrayWithObjects:@"keyboard", @"time-zone", @"sftp-stop", @"remote-login", nil]),
      "the time zone is set after the keyboard and before Remote Login");
    PASS_EQUAL([[zoneSteps objectAtIndex:1] objectForKey:@"zone"], @"Europe/Berlin", "the zone chosen");
    PASS(SARootSteps([NSDictionary dictionaryWithObject:@"../x" forKey:SARequestTimeZone], @"admin") == nil,
      "a zone that is no zone name is refused");
  END_SET("the time zone")

  START_SET("finding sudo")
    NSFileManager *files = [NSFileManager defaultManager];
    NSString *bin = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat:@"sa-path-%d", getpid()]];
    NSString *empty = [bin stringByAppendingPathComponent:@"empty"];
    NSString *tools = [bin stringByAppendingPathComponent:@"tools"];
    [files createDirectoryAtPath:empty withIntermediateDirectories:YES attributes:nil error:NULL];
    [files createDirectoryAtPath:[tools stringByAppendingPathComponent:@"sudo-dir/sudo"]
       withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *program = [tools stringByAppendingPathComponent:@"sudo"];
    [files createFileAtPath:program contents:[NSData data]
                 attributes:[NSDictionary dictionaryWithObject:[NSNumber numberWithShort:0755]
                                                        forKey:NSFilePosixPermissions]];
    NSString *path = [NSString stringWithFormat:@"relative:%@:%@", empty, tools];
    PASS_EQUAL(SAProgramInPath(@"sudo", path), program, "the first one in the search path");
    [files setAttributes:[NSDictionary dictionaryWithObject:[NSNumber numberWithShort:0644]
                                                     forKey:NSFilePosixPermissions]
            ofItemAtPath:program error:NULL];
    PASS(![SAProgramInPath(@"sudo", path) isEqualToString:program], "not one that cannot run");
    PASS(SAProgramInPath(@"sa-no-such-program", path) == nil, "nil without one");
    PASS([SAProgramInPath(@"sh", @"") hasSuffix:@"bin/sh"], "the usual places without a search path");
    [files removeItemAtPath:bin error:NULL];
  END_SET("finding sudo")

  START_SET("running a program in the session")
    int status = -1;
    NSData *echoed = SARunInSession(@"/bin/sh", [NSArray arrayWithObjects:@"-c", @"cat; exit 3", nil],
                                    [@"request" dataUsingEncoding:NSUTF8StringEncoding], &status);
    PASS_EQUAL([[[NSString alloc] initWithData:echoed encoding:NSUTF8StringEncoding] autorelease], @"request",
      "it gets the input and its output comes back");
    PASS(status == 3, "with its exit status");
    NSData *session = SARunInSession(@"/bin/sh", [NSArray arrayWithObjects:@"-c", @"ps -o sid= -p $$", nil],
                                     [NSData data], &status);
    NSString *sid = [[[[NSString alloc] initWithData:session encoding:NSUTF8StringEncoding] autorelease]
      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    PASS([sid intValue] == (int)getsid(0), "in the same session, so sudo remembers its password");
    SARunInSession(@"/bin/sh", [NSArray arrayWithObjects:@"-c", @"exit 0", nil],
                   [[@"" stringByPaddingToLength:4000 withString:@"x" startingAtIndex:0]
                     dataUsingEncoding:NSUTF8StringEncoding], &status);
    PASS(status == 0, "a program that does not read its input is no trouble");
    PASS(SARunInSession(@"/nonexistent/program", [NSArray array], [NSData data], &status) == nil && status == -1,
      "one that cannot start says so");
  END_SET("running a program in the session")

  START_SET("leaving the greeting with the music")
    PASS(SAWelcomeAdvanceDelay(13.5) == 10.5, "three seconds before the music ends");
    PASS(SAWelcomeAdvanceDelay(3.0) == 0.0, "music of three seconds leaves no time to wait for");
    PASS(SAWelcomeAdvanceDelay(0.0) == 0.0, "no music, no timed advance");
  END_SET("leaving the greeting with the music")

  [arp release];
  return 0;
}
