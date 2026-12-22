/* t_CommandLine.m - what the options of Bottler mean.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "Testing.h"
#import "BTCommandLine.h"

static BTCommandLine *commandLine(NSArray *arguments)
{
    NSError *error = nil;
    BTCommandLine *line = [[[BTCommandLine alloc] initWithArguments:arguments error:&error] autorelease];
    return (line == nil) == ([[error localizedDescription] length] > 0) ? line : (id)[NSNull null];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    BTCommandLine *line = commandLine(@[@"-openPath", @"/a b/setup.exe", @"-noGui", @"-program", @"-odd.exe",
                                        @"-autoInstallLaunch", @"-installMissing", @"-keepBottleDir"]);
    PASS_EQUAL([line openPath], @"/a b/setup.exe", "a file to open");
    PASS_EQUAL([line program], @"-odd.exe", "a value may begin with a hyphen");
    PASS([line isSilent] && [line startsProgram] && [line keepsUnfinished] && [line installsMissing] && ![line wantsHelp], "all switches");
    line = commandLine(@[@"-catalogBottleName", @"Some.Program"]);
    PASS([[line catalogName] isEqual:@"Some.Program"] && ![line isSilent] && ![line startsProgram]
         && [line program] == nil, "a program from the list, nothing else set");
    PASS_EQUAL([commandLine(@[@"-GSFilePath", @"/x.msi"]) openPath], @"/x.msi", "a file opened from the desktop");
    PASS([commandLine(@[@"-h"]) wantsHelp] && [commandLine(@[@"-h"]) run] == BTExitDone, "help needs nothing else");
    NSArray *wrong = @[@[], @[@"-noGui"], @[@"-openPath"], @[@"-openPath", @"/a", @"-catalogBottleName", @"b"],
                       @[@"/setup.exe"], @[@"-openPath", @"/a", @"-unknown"]];
    for (NSArray *arguments in wrong) {
        PASS(commandLine(arguments) == nil, "refused: %s", [[arguments componentsJoinedByString:@" "] UTF8String]);
    }
    unsetenv("DISPLAY");
    PASS([commandLine(@[@"-openPath", @"/x.exe"]) run] == BTExitFailed, "without a display it fails");
    [pool release];
    return 0;
}
