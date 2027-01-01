/* t_CommandLine.m - what the options of Bottler mean.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "Testing.h"
#import "BTCatalogStore.h"
#import "BTCommandLine.h"
#import "BTTestFolder.h"
#include <string.h>
#include <unistd.h>

@interface BTTask (Download)
- (BTDownloadUnexpectedFile)unexpectedFileFromURL:(NSURL *)url;
@end

static BTCommandLine *commandLine(NSArray *arguments)
{
    NSError *error = nil;
    BTCommandLine *line = [[[BTCommandLine alloc] initWithArguments:arguments error:&error] autorelease];
    return (line == nil) == ([[error localizedDescription] length] > 0) ? line : (id)[NSNull null];
}

static void type(NSString *typed)
{
    int ends[2];
    if (pipe(ends) != 0) {
        abort();
    }
    const char *text = [typed UTF8String];
    if (write(ends[1], text, strlen(text)) < 0) {
        abort();
    }
    close(ends[1]);
    dup2(ends[0], STDIN_FILENO);
    close(ends[0]);
    clearerr(stdin);
}

static BTUnexpectedFileAnswer answerTo(NSString *typed, NSArray *arguments)
{
    BTCommandLine *line = commandLine([@[@"-catalogBottleName", @"Some.Program"] arrayByAddingObjectsFromArray:arguments]);
    type(typed);
    return [line taskDidGetUnexpectedFile:[line task]];
}

static BOOL triesFailed(NSString *typed, NSArray *arguments)
{
    BTCommandLine *line = commandLine([@[@"-catalogBottleName", @"Some.Program"] arrayByAddingObjectsFromArray:arguments]);
    type(typed);
    return [line taskMayInstallFailedProgram:[line task]];
}

static BTFolderAnswer folderFor(NSString *typed, NSArray *arguments)
{
    BTCommandLine *line = commandLine([@[@"-openPath", @"/a/tool.exe"] arrayByAddingObjectsFromArray:arguments]);
    type(typed);
    return [line task:[line task] askForFolder:nil];
}

/* The error for a downloaded file with this text, or nil when it is kept. */
static NSError *errorFor(NSString *path, NSString *typed)
{
    BTCommandLine *line = commandLine(@[@"-catalogBottleName", @"Some.Program"]);
    [[line task] setDelegate:line];
    type(typed);
    NSError *error = nil;
    BOOL isKept = [[line task] unexpectedFileFromURL:[NSURL URLWithString:@"https://example.com/setup.exe"]](path, &error);
    return isKept ? nil : error ?: [NSError errorWithDomain:@"none" code:0 userInfo:nil];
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
    PASS([line usesWindows] && [[[line task] catalogIdentifier] isEqual:@"Some.Program"], "with windows unless told otherwise");
    line = commandLine(@[@"-GSFilePath", @"/x.msi", @"-NXAutoLaunch", @"NO"]);
    PASS([line isOpenedWithFile] && [line task] == nil && [line usesWindows], "a file opened from the desktop");
    line = commandLine(@[]);
    PASS(line != nil && [line task] == nil && [line usesWindows] && ![line isOpenedWithFile], "the list");
    PASS([[[commandLine(@[@"-restoreLayers", @"/a b/Pad.app"]) task] applicationPath] isEqual:@"/a b/Pad.app"]
         && [commandLine(@[@"-restoreLayers", @"/a b/Pad.app", @"-noGui"]) usesWindows] == NO,
         "an application whose layers are missing");
    PASS([commandLine(@[@"-h"]) wantsHelp] && [commandLine(@[@"-h"]) run] == BTExitDone, "help needs nothing else");
    NSArray *wrong = @[@[@"-unknown"], @[@"-noGui"], @[@"-openPath"], @[@"-openPath", @"/a", @"-catalogBottleName", @"b"],
                       @[@"/setup.exe"], @[@"-openPath", @"/a", @"-unknown"],
                       @[@"-noGui", @"-openPath", @"/a", @"-GSTheme", @"Eau"]];
    for (NSArray *arguments in wrong) {
        PASS(commandLine(arguments) == nil, "refused: %s", [[arguments componentsJoinedByString:@" "] UTF8String]);
    }

    PASS(answerTo(@"y\n", @[]) == BTUnexpectedFileInstall, "yes installs another file than the expected one");
    PASS(answerTo(@"what\nY\n", @[]) == BTUnexpectedFileInstall, "it asks again");
    PASS(answerTo(@"\n", @[]) == BTUnexpectedFileCancel, "Return alone does not");
    PASS(answerTo(@"n\n", @[]) == BTUnexpectedFileCancel, "no does not");
    PASS(answerTo(@"", @[]) == BTUnexpectedFileRefuse, "nobody to answer: refused");
    PASS(answerTo(@"y\n", @[@"-installMissing"]) == BTUnexpectedFileRefuse, "no questions wanted: refused");

    PASS(triesFailed(@"y\n", @[]) && !triesFailed(@"n\n", @[]) && !triesFailed(@"", @[]),
         "a program that failed our test is tried only with yes");
    PASS(triesFailed(@"", @[@"-installMissing"]), "or when no questions are wanted");

    PASS(folderFor(@"y\n", @[]) == BTFolderAnswerWhole && folderFor(@"\n", @[]) == BTFolderAnswerWhole,
         "yes or Return uses the whole folder");
    PASS(folderFor(@"n\n", @[]) == BTFolderAnswerOnlyFile && folderFor(@"c\n", @[]) == BTFolderAnswerCancel,
         "no only the file, and it can be canceled");
    PASS(folderFor(@"", @[]) == BTFolderAnswerOnlyFile && folderFor(@"y\n", @[@"-installMissing"]) == BTFolderAnswerOnlyFile,
         "without an answer only what was named is used");

    NSString *folder = newTestFolder();
    NSString *page = putFile(folder, @"setup.exe", @"<!DOCTYPE html><title>Not found</title>");
    PASS([[errorFor(page, @"y\n") localizedDescription] hasPrefix:@"example.com sent something else than an installer"],
         "a web page is no installer, whatever is typed");
    NSString *program = @"../../WindowsMenus/Built/MenuHelper64.exe";
    PASS(errorFor(program, @"y\n") == nil, "a program is kept with yes");
    PASS([BTTask isCancellation:errorFor(program, @"n\n")], "no is a cancellation");
    PASS([[errorFor(program, @"") domain] isEqual:@"none"], "without an answer the usual error stays");
    [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];

    NSData *history = [@"[{\"sha\":\"1\",\"commit\":{\"committer\":{\"date\":\"2025-10-07T08:00:00Z\"}}}]"
        dataUsingEncoding:NSUTF8StringEncoding];
    PASS([[BTCatalogStore dateWithHistory:history] timeIntervalSince1970] == 1759824000, "the date of the list's entry");
    for (NSString *odd in @[@"", @"[]", @"{\"message\":\"rate limit\"}", @"[{\"commit\":[1]}]", @"<html>"]) {
        PASS([BTCatalogStore dateWithHistory:[odd dataUsingEncoding:NSUTF8StringEncoding]] == nil,
             "no date in: %s", [odd UTF8String]);
    }
    PASS([BTCatalogStore dateWithHistory:nil] == nil, "no answer, no date");
    unsetenv("DISPLAY");
    PASS([commandLine(@[@"-openPath", @"/x.exe"]) run] == BTExitFailed, "without a display it fails");
    [pool release];
    return 0;
}
