/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTCommandLine.h"
#import "BTProgramFolder.h"
#import "BTProgramEnd.h"
#import "BTQuestion.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static NSString * const errorDomain = @"io.github.gershwin-desktop.Bottler.CommandLine";

static NSError *errorWithText(NSString *text)
{
    return [NSError errorWithDomain:errorDomain code:1 userInfo:@{NSLocalizedDescriptionKey: text}];
}

static void say(NSString *text)
{
    printf("%s\n", [text UTF8String]);
    fflush(stdout);
}

@implementation BTCommandLine

@synthesize openPath = _openPath;
@synthesize catalogName = _catalogName;
@synthesize program = _program;
@synthesize isSilent = _isSilent;
@synthesize startsProgram = _startsProgram;
@synthesize installsMissing = _installsMissing;
@synthesize keepsUnfinished = _keepsUnfinished;
@synthesize wantsHelp = _wantsHelp;
@synthesize isOpenedWithFile = _isOpenedWithFile;
@synthesize task = _task;

- (BOOL)usesWindows
{
    return !_wantsHelp && !_isSilent && !_endsPrograms;
}

+ (NSString *)usage
{
    return @"Usage: Bottler [-openPath <file> | -catalogBottleName <winget id>] [options]\n"
           @"\n"
           @"Turns a Windows program into an application in ~/Applications.  Without a\n"
           @"program it shows the list of programs that can be installed.\n"
           @"\n"
           @"  -openPath <file>          An installer (.exe, .msi) or a program that needs none,\n"
           @"                            also inside a zip file or a folder\n"
           @"  -catalogBottleName <id>   A program from the winget list, such as Notepad++.Notepad++\n"
           @"  -restoreLayers <app>      Get the shared software an application in ~/Applications needs\n"
           @"                            when it is missing, as after moving it to another computer\n"
           @"  -program <name>           Which program to use when there are several, such as psftp.exe\n"
           @"  -noGui                    Do it in the terminal and without the installer's windows;\n"
           @"                            they appear only when it fails or hangs without them\n"
           @"  -autoInstallLaunch        Start the application when it is ready\n"
           @"  -installMissing           Install required parts of Windows without asking\n"
           @"  -keepBottleDir            Keep the unfinished application when something fails\n"
           @"  -endAll                   End all Windows programs of this user at once; unsaved work\n"
           @"                            is lost\n"
           @"  -h                        Show this help\n"
           @"\n"
           @"Exit status: 0 done, 1 failed, 2 canceled.";
}

- (id)initWithArguments:(NSArray *)arguments error:(NSError **)error
{
    self = [super init];
    if (self == nil) {
        return nil;
    }
    NSString *problem = nil;
    NSString *unknown = nil;
    for (NSUInteger i = 0; i < [arguments count] && problem == nil; i++) {
        NSString *argument = [arguments objectAtIndex:i];
        NSString **value = NULL;
        if ([argument isEqual:@"-openPath"]) {
            value = &_openPath;
        } else if ([argument isEqual:@"-catalogBottleName"]) {
            value = &_catalogName;
        } else if ([argument isEqual:@"-restoreLayers"]) {
            value = &_applicationPath;
        } else if ([argument isEqual:@"-program"]) {
            value = &_program;
        } else if ([argument isEqual:@"-noGui"]) {
            _isSilent = YES;
        } else if ([argument isEqual:@"-autoInstallLaunch"]) {
            _startsProgram = YES;
        } else if ([argument isEqual:@"-installMissing"]) {
            _installsMissing = YES;
        } else if ([argument isEqual:@"-keepBottleDir"]) {
            _keepsUnfinished = YES;
        } else if ([argument isEqual:@"-endAll"]) {
            _endsPrograms = YES;
        } else if ([argument isEqual:@"-h"] || [argument isEqual:@"-help"] || [argument isEqual:@"--help"]) {
            _wantsHelp = YES;
        } else if ([argument hasPrefix:@"-"] && i + 1 < [arguments count]) {
            /* A setting of AppKit, which the desktop may add; only windows have them. */
            _isOpenedWithFile = _isOpenedWithFile || [argument isEqual:@"-GSFilePath"];
            unknown = argument;
            i++;
        } else {
            unknown = argument;
            problem = @"";
        }
        if (value != NULL) {
            i++;
            if (i == [arguments count]) {
                problem = [NSString stringWithFormat:
                    NSLocalizedString(@"%@ needs a value.", @"Command line error with an option"), argument];
            } else {
                [*value release];
                *value = [[arguments objectAtIndex:i] copy];
            }
        }
    }
    if ([problem length] == 0 && unknown != nil && (problem != nil || _isSilent)) {
        problem = [NSString stringWithFormat:
            NSLocalizedString(@"\"%@\" is not an option.", @"Command line error"), unknown];
    }
    if (problem == nil && _openPath != nil && _catalogName != nil) {
        problem = NSLocalizedString(@"Only one of -openPath and -catalogBottleName can be used.", @"Command line error");
    }
    if (problem == nil && _isSilent && !_wantsHelp && _openPath == nil && _catalogName == nil
        && _applicationPath == nil) {
        problem = NSLocalizedString(@"Either -openPath or -catalogBottleName is needed.", @"Command line error");
    }
    if (problem != nil) {
        if (error != NULL) {
            *error = errorWithText(problem);
        }
        [self release];
        return nil;
    }
    if (_openPath != nil) {
        NSString *path = [_openPath isAbsolutePath] ? _openPath
            : [[[NSFileManager defaultManager] currentDirectoryPath] stringByAppendingPathComponent:_openPath];
        _task = [[BTTask alloc] initWithPath:path];
    } else if (_applicationPath != nil) {
        _task = [[BTTask alloc] initWithApplicationPath:_applicationPath];
    } else if (_catalogName != nil) {
        _task = [[BTTask alloc] initWithCatalogIdentifier:_catalogName];
    }
    return self;
}

- (void)dealloc
{
    [_openPath release];
    [_catalogName release];
    [_applicationPath release];
    [_program release];
    [_task release];
    [super dealloc];
}

- (void)cancel
{
    [_task cancel];
}

#pragma mark - What the task tells and asks

- (void)task:(BTTask *)task didBegin:(NSString *)status
{
    (void)task;
    _shownPercent = -1;
    say(status);
}

- (void)task:(BTTask *)task didDownload:(long long)done of:(long long)total
{
    (void)task;
    int percent = total > 0 ? (int)(done * 100 / total) : 0;
    /* Every tenth is enough where lines are kept, as in a log. */
    if (percent / 10 != _shownPercent / 10 || _shownPercent < 0) {
        _shownPercent = percent;
        say([NSString stringWithFormat:@"  %d%%", percent]);
    }
}

- (void)task:(BTTask *)task installerIsShown:(BOOL)isShown
{
    /* Whoever types can also press Control-C. */
    (void)task;
    (void)isShown;
}

- (void)taskDidLearnName:(BTTask *)task
{
    (void)task;
}

/* Unlike a download, this changes the system, so silence is no yes. */
- (BOOL)task:(BTTask *)task mayPrepareComputerInstallingRuntime:(BOOL)installingRuntime
{
    (void)task;
    BTQuestion *question = [BTQuestion preparationQuestionInstallingRuntime:installingRuntime];
    say([question title]);
    say([question text]);
    printf("%s ", [NSLocalizedString(@"Prepare it now? (y)es, (n)o:", @"Question") UTF8String]);
    fflush(stdout);
    char line[32];
    return fgets(line, sizeof(line), stdin) != NULL && line[0] != '\0' && strchr("yYjJ", line[0]) != NULL;
}

- (BOOL)task:(BTTask *)task mayDownloadSupportOfSize:(long long)size withProgram:(BTDownloadSize *)all
{
    (void)task;
    (void)all;
    (void)size;
    return YES;
}

- (BOOL)task:(BTTask *)task mayDownloadInstallerOfSize:(long long)size changedAt:(NSDate *)date
{
    /* Whoever types can also press Control-C. */
    say([[BTQuestion changedInstallerQuestionForName:[task name] size:size date:date] text]);
    return YES;
}

/* Refuse when nobody answers. */
static BTUnexpectedFileAnswer answerToInstallAnyway(BTTask *task)
{
    char line[32];
    while (![task isCanceled]) {
        printf("%s ", [NSLocalizedString(@"Install it anyway? (y)es, (n)o:", @"Question") UTF8String]);
        fflush(stdout);
        if (fgets(line, sizeof(line), stdin) == NULL) {
            say(NSLocalizedString(@"\nNobody answers, so it is not installed.", @"Message"));
            return BTUnexpectedFileRefuse;
        }
        switch (line[0]) {
            case 'y':
            case 'Y':
            case 'j':
            case 'J':
                return BTUnexpectedFileInstall;
            case 'n':
            case 'N':
            case '\n':
                return BTUnexpectedFileCancel;
            default:
                break;
        }
    }
    return BTUnexpectedFileCancel;
}

- (BOOL)taskMayInstallFailedProgram:(BTTask *)task
{
    say([[BTQuestion failedProgramQuestionForName:[task name]] text]);
    /* Whoever wants no questions can still see the reason of a failure. */
    return _installsMissing || answerToInstallAnyway(task) == BTUnexpectedFileInstall;
}

- (BOOL)taskMayInstallForThisUserOnly:(BTTask *)task
{
    say([[BTQuestion administratorQuestion] text]);
    return _installsMissing || answerToInstallAnyway(task) == BTUnexpectedFileInstall;
}

- (BTUnexpectedFileAnswer)taskDidGetUnexpectedFile:(BTTask *)task
{
    /* Whoever wants no questions gets no such file either. */
    if (_installsMissing) {
        return BTUnexpectedFileRefuse;
    }
    say([[BTQuestion unexpectedFileQuestionForName:[task name]] text]);
    return answerToInstallAnyway(task);
}

- (BTProgramChoice *)task:(BTTask *)task chooseProgram:(NSArray *)choices
{
    say(NSLocalizedString(@"Which program do you want to use?", @"Question"));
    NSUInteger number = 0;
    for (BTProgramChoice *choice in choices) {
        number++;
        say([NSString stringWithFormat:@"  %lu  %@  (%@)", (unsigned long)number, [choice name],
            [[[choice program] componentsSeparatedByString:@"\\"] lastObject]]);
    }
    char line[32];
    while (![task isCanceled]) {
        printf("%s ", [NSLocalizedString(@"Number (1):", @"Question, 1 is the answer when nothing is typed") UTF8String]);
        fflush(stdout);
        if (fgets(line, sizeof(line), stdin) == NULL) {
            say(NSLocalizedString(@"\nNobody answers. Use -program to name it.", @"Message"));
            return nil;
        }
        long answer = line[0] == '\n' ? 1 : strtol(line, NULL, 10);
        if (answer >= 1 && answer <= (long)[choices count]) {
            return [choices objectAtIndex:(NSUInteger)answer - 1];
        }
    }
    return nil;
}

- (BTFolderAnswer)task:(BTTask *)task askForFolder:(BTProgramNeighbors *)neighbors
{
    say([[BTQuestion folderQuestionForFile:[[task path] lastPathComponent] neighbors:neighbors] text]);
    NSString *unanswered = NSLocalizedString(
        @"Only this file is used. Name the folder instead of the file to use all of it.", @"Message");
    if (_installsMissing) {
        say(unanswered);
        return BTFolderAnswerOnlyFile;
    }
    char line[32];
    while (![task isCanceled]) {
        printf("%s ", [NSLocalizedString(@"Use the whole folder? (y)es, (n)o, (c)ancel:", @"Question") UTF8String]);
        fflush(stdout);
        if (fgets(line, sizeof(line), stdin) == NULL) {
            say([@"\n" stringByAppendingString:unanswered]);
            return BTFolderAnswerOnlyFile;
        }
        switch (line[0]) {
            case 'y':
            case 'Y':
            case 'j':
            case 'J':
            case '\n':
                return BTFolderAnswerWhole;
            case 'n':
            case 'N':
                return BTFolderAnswerOnlyFile;
            case 'c':
            case 'C':
                return BTFolderAnswerCancel;
            default:
                break;
        }
    }
    return BTFolderAnswerCancel;
}

- (BTPartsAnswer)task:(BTTask *)task askForParts:(NSArray *)parts
{
    if (_installsMissing) {
        return BTPartsInstall;
    }
    say(NSLocalizedString(@"The program needs parts of Windows that are missing:", @"Question, a list follows"));
    for (BTPartMatch *part in parts) {
        say([NSString stringWithFormat:@"  %@", [part titleWithSize]]);
    }
    char line[32];
    while (![task isCanceled]) {
        printf("%s ", [NSLocalizedString(@"Install them? (y)es, (s)kip, (c)ancel:", @"Question") UTF8String]);
        fflush(stdout);
        if (fgets(line, sizeof(line), stdin) == NULL) {
            say(NSLocalizedString(@"\nNobody answers, so they are left out. Use -installMissing to install them.",
                                  @"Message"));
            return BTPartsSkip;
        }
        switch (line[0]) {
            case 'y':
            case 'Y':
            case 'j':
            case 'J':
            case '\n':
                return BTPartsInstall;
            case 's':
            case 'S':
                return BTPartsSkip;
            case 'c':
            case 'C':
                return BTPartsCancel;
            default:
                break;
        }
    }
    return BTPartsCancel;
}

- (BTExitStatus)endPrograms
{
    for (NSString *name in [BTProgramEnd programNames]) {
        say([NSString stringWithFormat:NSLocalizedString(@"Ending %@", @"Message with a program name"), name]);
    }
    NSArray *left = [BTProgramEnd endAll];
    if ([left count] == 0) {
        say(NSLocalizedString(@"No Windows program is running.", @"Message"));
        return BTExitDone;
    }
    fprintf(stderr, "%s\n%s\n", [NSLocalizedString(@"Some programs could not be ended.", @"Error") UTF8String],
            [[left componentsJoinedByString:@"\n"] UTF8String]);
    return BTExitFailed;
}

- (BTExitStatus)run
{
    if (_wantsHelp) {
        say([BTCommandLine usage]);
        return BTExitDone;
    }
    if (_endsPrograms) {
        return [self endPrograms];
    }
    [_task setDelegate:self];
    [_task setWantedProgram:_program];
    [_task setIsSilent:_isSilent];
    [_task setKeepsUnfinished:_keepsUnfinished];
    NSError *error = nil;
    NSString *path = [_task runWithError:&error];
    for (BTMissingFile *file in [_task missingFiles]) {
        if ([file isNeededByProgram]) {
            say([NSString stringWithFormat:
                NSLocalizedString(@"The program needs the file \"%@\", which is missing.", @"Message with a file name"),
                [file fileName]]);
        }
    }
    if (path == nil) {
        fprintf(stderr, "%s\n", [[error localizedDescription] UTF8String]);
        return [BTTask isCancellation:error] ? BTExitCanceled : BTExitFailed;
    }
    say([NSString stringWithFormat:NSLocalizedString(@"%@ is ready: %@", @"Message with name and path"),
        [[path lastPathComponent] stringByDeletingPathExtension], path]);
    if (_startsProgram) {
        NSTask *task = [[[NSTask alloc] init] autorelease];
        [task setLaunchPath:[NSTask launchPathForTool:@"openapp"]];
        [task setArguments:@[path]];
        [task launch];
    }
    return BTExitDone;
}

@end
