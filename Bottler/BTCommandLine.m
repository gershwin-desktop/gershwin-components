/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTCommandLine.h"
#import "BTCatalogStore.h"
#import "BTInstallation.h"
#import "BTProgramFolder.h"
#import "BTTestedPrograms.h"
#import "BTWineStore.h"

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

static BOOL isCancellation(NSError *error)
{
    return ([[error domain] isEqual:BTInstallationErrorDomain] && [error code] == BTInstallationErrorCanceled)
        || ([[error domain] isEqual:BTDownloadErrorDomain] && [error code] == BTDownloadErrorCanceled);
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

+ (NSString *)usage
{
    return @"Usage: Bottler -openPath <file> [options]\n"
           @"       Bottler -catalogBottleName <winget id> [options]\n"
           @"\n"
           @"Turns a Windows program into an application in ~/Applications.\n"
           @"\n"
           @"  -openPath <file>          An installer (.exe, .msi) or a program that needs none,\n"
           @"                            also inside a zip file or a folder\n"
           @"  -catalogBottleName <id>   A program from the winget list, such as Notepad++.Notepad++\n"
           @"  -program <name>           Which program to use when there are several, such as psftp.exe\n"
           @"  -noGui                    Install without the installer's windows; they appear only\n"
           @"                            when it fails or hangs without them\n"
           @"  -autoInstallLaunch        Start the application when it is ready\n"
           @"  -installMissing           Install required parts of Windows without asking\n"
           @"  -keepBottleDir            Keep the unfinished application when something fails\n"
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
    for (NSUInteger i = 0; i < [arguments count] && problem == nil; i++) {
        NSString *argument = [arguments objectAtIndex:i];
        NSString **value = NULL;
        if ([argument isEqual:@"-openPath"] || [argument isEqual:@"-GSFilePath"]) {
            value = &_openPath;
        } else if ([argument isEqual:@"-catalogBottleName"]) {
            value = &_catalogName;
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
        } else if ([argument isEqual:@"-h"] || [argument isEqual:@"-help"] || [argument isEqual:@"--help"]) {
            _wantsHelp = YES;
        } else {
            problem = [NSString stringWithFormat:
                NSLocalizedString(@"\"%@\" is not an option.", @"Command line error"), argument];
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
    if (problem == nil && !_wantsHelp && (_openPath == nil) == (_catalogName == nil)) {
        problem = NSLocalizedString(@"Either -openPath or -catalogBottleName is needed.", @"Command line error");
    }
    if (problem != nil) {
        if (error != NULL) {
            *error = errorWithText(problem);
        }
        [self release];
        return nil;
    }
    return self;
}

- (void)dealloc
{
    [_openPath release];
    [_catalogName release];
    [_program release];
    [_installation release];
    [super dealloc];
}

- (void)cancel
{
    @synchronized (self) {
        _isCanceled = YES;
        [_installation cancel];
    }
}

- (BOOL)isCanceled
{
    @synchronized (self) {
        return _isCanceled;
    }
}

- (BTDownloadProgress)progress
{
    _shownPercent = -1;
    return [[^BOOL (long long done, long long total) {
        int percent = total > 0 ? (int)(done * 100 / total) : 0;
        /* Every tenth is enough where lines are kept, as in a log. */
        if (percent / 10 != _shownPercent / 10 || _shownPercent < 0) {
            _shownPercent = percent;
            say([NSString stringWithFormat:@"  %d%%", percent]);
        }
        return ![self isCanceled];
    } copy] autorelease];
}

- (BTProgramChoice *)askForOneOf:(NSArray *)choices
{
    say(NSLocalizedString(@"Which program should the application start?", @"Question"));
    NSUInteger number = 0;
    for (BTProgramChoice *choice in choices) {
        number++;
        say([NSString stringWithFormat:@"  %lu  %@  (%@)", (unsigned long)number, [choice name],
            [[[choice program] componentsSeparatedByString:@"\\"] lastObject]]);
    }
    char line[32];
    while (![self isCanceled]) {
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

- (BTPartsAnswer)askForParts:(NSArray *)parts
{
    say(NSLocalizedString(@"The program needs parts of Windows that are missing:", @"Question, a list follows"));
    for (BTPartMatch *part in parts) {
        say([NSString stringWithFormat:@"  %@", [part titleWithSize]]);
    }
    char line[32];
    while (![self isCanceled]) {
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

#pragma mark - Steps

- (BTWineStore *)storeWithError:(NSError **)error
{
#if !defined(__linux__) || !defined(__x86_64__)
    /* Better than 110 MB of programs this computer cannot run. */
    *error = errorWithText(NSLocalizedString(@"Windows programs cannot be used on this kind of computer yet.", @"Error"));
    return nil;
#endif
    NSString *path = [[NSBundle mainBundle] pathForResource:@"Wine" ofType:@"plist"];
    NSDictionary *wine = [NSDictionary dictionaryWithContentsOfFile:path];
    BTWineStore *store = [[[BTWineStore alloc] initWithDirectory:[BTWineStore defaultDirectory]
                                                         version:[wine objectForKey:@"Version"]] autorelease];
    if (![store isInstalled] || [[store changedFiles] count] > 0) {
        say(NSLocalizedString(@"Downloading the software needed for Windows programs...", @"Status"));
        if (![store installParts:[wine objectForKey:@"Parts"] progress:[self progress] error:error]) {
            return nil;
        }
    }
    return store;
}

- (BTCatalogEntry *)entryInCatalog:(BTCatalog *)catalog error:(NSError **)error
{
    BTCatalogEntry *entry = [catalog entryWithIdentifier:_catalogName];
    if (entry == nil) {
        NSMutableArray *similar = [NSMutableArray array];
        for (BTCatalogEntry *other in [catalog programs]) {
            if ([similar count] < 10
                && ([[other name] rangeOfString:_catalogName options:NSCaseInsensitiveSearch].length > 0
                    || [[other moniker] isEqual:[_catalogName lowercaseString]])) {
                [similar addObject:[other identifier]];
            }
        }
        NSString *text = [NSString stringWithFormat:
            NSLocalizedString(@"There is no program \"%@\" in the list.", @"Error"), _catalogName];
        if ([similar count] > 0) {
            text = [text stringByAppendingFormat:@" %@", [NSString stringWithFormat:
                NSLocalizedString(@"Did you mean one of these: %@?", @"Error, with a list"),
                [similar componentsJoinedByString:@", "]]];
        }
        *error = errorWithText(text);
    }
    return entry;
}

/* Downloads into the folder and returns what is left to be done. */
- (BTInstallation *)installationFromCatalogWithStore:(BTWineStore *)store
                                            launcher:(NSString *)launcher
                                              folder:(NSString *)folder
                                               error:(NSError **)error
{
    BTCatalogStore *list = [[[BTCatalogStore alloc] initWithDirectory:[BTCatalogStore defaultDirectory]] autorelease];
    say(NSLocalizedString(@"Looking for the program...", @"Status"));
    if (![list refreshWithError:error]) {
        return nil;
    }
    BTCatalog *catalog = [list catalogWithError:error];
    BTCatalogEntry *entry = catalog == nil ? nil : [self entryInCatalog:catalog error:error];
    BTManifest *manifest = entry == nil ? nil : [list manifestForEntry:entry error:error];
    if (manifest == nil) {
        return nil;
    }
    NSString *language = [[[NSUserDefaults standardUserDefaults] stringArrayForKey:@"NSLanguages"] firstObject];
    BTInstaller *installer = [manifest bestInstallerForLanguage:[NSLocale canonicalLanguageIdentifierFromString:
        language ?: @"en"]];
    if (installer == nil) {
        *error = errorWithText([NSString stringWithFormat:
            NSLocalizedString(@"%@ comes in a form that cannot be installed here.", @"Error with a program name"),
            [manifest name]]);
        return nil;
    }
    say([NSString stringWithFormat:NSLocalizedString(@"Downloading %@ %@...", @"Status with name and version"),
        [manifest name], [manifest version]]);
    NSString *path = [list downloadInstaller:installer intoFolder:folder progress:[self progress] error:error];
    if (path == nil) {
        return nil;
    }
    BTTestedPrograms *tested = [[[BTTestedPrograms alloc]
        initWithPath:[[NSBundle mainBundle] pathForResource:@"TestedPrograms" ofType:@"plist"] error:error] autorelease];
    if (tested == nil) {
        return nil;
    }
    BTInstallation *installation = [[[BTInstallation alloc] initWithPath:path store:store
                                                            launcherPath:launcher] autorelease];
    [installation setIsInstaller:![[installer effectiveType] isEqual:@"portable"]];
    if ([[installer type] isEqual:@"zip"]) {
        [installation setPathInside:[[installer nestedPaths] firstObject]];
    }
    [installation setName:[BTInstalledPrograms plainNameOfProduct:[manifest name]]];
    [installation setVersion:[manifest version]];
    [installation setCatalogIdentifier:[manifest identifier]];
    [installation setKnownParts:[tested partsForIdentifier:[manifest identifier]]];
    [installation setEnvironment:[tested environmentForIdentifier:[manifest identifier]]];
    [installation setHiddenLibraries:[tested hiddenLibrariesForIdentifier:[manifest identifier]]];
    [installation setPackageDependencies:[installer packageDependencies]];
    [installation setSuccessCodes:[installer successCodes]];
    [installation setInstallerArguments:[installer customArguments]];
    [installation setSilentArguments:_isSilent ? [installer silentArguments] : nil];
    return installation;
}

- (NSString *)makeApplicationWithError:(NSError **)error folder:(NSString *)folder
{
    NSString *launcher = [[NSBundle mainBundle] pathForResource:@"BottlerLauncher" ofType:nil];
    NSString *given = _openPath;
    if (given != nil && ![given isAbsolutePath]) {
        given = [[[NSFileManager defaultManager] currentDirectoryPath] stringByAppendingPathComponent:given];
    }
    if (given != nil && ![BTInstallation checkFileAtPath:given error:error]) {
        return nil;
    }
    BTWineStore *store = [self storeWithError:error];
    if (store == nil) {
        return nil;
    }
    BTInstallation *installation = nil;
    if (_openPath != nil) {
        installation = [[[BTInstallation alloc] initWithPath:given store:store
                                                launcherPath:launcher] autorelease];
        if (_isSilent) {
            [installation setSilentArguments:
                [BTInstaller silentArgumentsForType:[BTInstallation installerTypeOfFileAtPath:given]]];
        }
    } else {
        installation = [self installationFromCatalogWithStore:store launcher:launcher folder:folder error:error];
    }
    BTPartInstaller *parts = [[[BTPartInstaller alloc]
        initWithScriptPath:[[store wineDirectory] stringByAppendingPathComponent:@"share/bottler/winetricks"]
                 rulesPath:[[NSBundle mainBundle] pathForResource:@"PartRules" ofType:@"plist"]
            cacheDirectory:[[BTCatalogStore defaultDirectory] stringByAppendingPathComponent:@"Parts"]
                     error:error] autorelease];
    if (installation == nil || parts == nil) {
        return nil;
    }
    [installation setPartInstaller:parts];
    if (!_installsMissing) {
        [installation setPartsQuestion:^BTPartsAnswer (NSArray *missing) {
            return [self askForParts:missing];
        }];
    }
    [installation setWantedProgram:_program];
    [installation setKeepsUnfinished:_keepsUnfinished];
    [installation setStatus:^(NSString *text) {
        say(text);
    }];
    [installation setChooser:^BTProgramChoice *(NSArray *choices) {
        return [self askForOneOf:choices];
    }];
    @synchronized (self) {
        _installation = [installation retain];
        if (_isCanceled) {
            [_installation cancel];
        }
    }
    NSString *path = [installation runWithError:error];
    for (BTMissingFile *file in [installation missingFiles]) {
        if ([file isNeededByProgram]) {
            say([NSString stringWithFormat:
                NSLocalizedString(@"The program needs the file \"%@\", which is missing.", @"Message with a file name"),
                [file fileName]]);
        }
    }
    return path;
}

- (BTExitStatus)run
{
    if (_wantsHelp) {
        say([BTCommandLine usage]);
        return BTExitDone;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *error = nil;
    NSString *path = nil;
    if (getenv("DISPLAY") == NULL) {
        error = errorWithText(NSLocalizedString(
            @"There is no display. Windows installers need one, even when they show nothing.", @"Error"));
    } else {
        NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"Bottler-%@", [[NSProcessInfo processInfo] globallyUniqueString]]];
        if ([fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:&error]) {
            path = [self makeApplicationWithError:&error folder:folder];
            [fm removeItemAtPath:folder error:NULL];
        }
    }
    if (path == nil) {
        fprintf(stderr, "%s\n", [[error localizedDescription] UTF8String]);
        return isCancellation(error) ? BTExitCanceled : BTExitFailed;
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
