/*
 * Copyright 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BuildApplication.h"
#import "BuildController.h"
#import "GWBundleSources.h"
#include <fcntl.h>
#include <sys/file.h>
#import "BWToolPath.h"
#import "CatalogController.h"
#import "CatalogEntry.h"

@implementation BuildApplication

- (id)init
{
    self = [super init];
    if (self) {
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(applicationWillTerminate:)
                                                     name:NSApplicationWillTerminateNotification
                                                   object:nil];
    }
    return self;
}

@synthesize makefilePath;
@synthesize extraArgs;
@synthesize catalogBuildName;
@synthesize buildPlistPath;
@synthesize buildBundlePath;
@synthesize autoInstallLaunch;
@synthesize keepBuildDir;
@synthesize currentController = _currentController;

/* Window > Progress, also once the progress window is closed and no
   window of the build is left to pass the action on. */
- (void)showProgress:(id)sender
{
    if ([_currentController isKindOfClass:[BuildController class]]) {
        [(BuildController *)_currentController showProgress:sender];
    }
}

- (BOOL)applicationShouldOpenUntitledFile:(NSApplication *)sender
{
    return NO;
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender
{
    return NO;
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
    NSLog(@"BuildApplication: willTerminate (reason=%@)", [notification userInfo]);
}

- (BOOL)isMakefileName:(NSString *)name
{
    return [name isEqualToString:@"GNUmakefile"]
        || [name isEqualToString:@"GNUmakefile.in"]
        || [name isEqualToString:@"Makefile"]
        || [name isEqualToString:@"makefile"];
}

- (BOOL)application:(NSApplication *)sender openFile:(NSString *)filename
{
    NSString *name = [filename lastPathComponent];
    if (![self isMakefileName:name]) {
        return NO;
    }
    self.makefilePath = filename;
    self.extraArgs = @[];
    return YES;
}

- (void)application:(NSApplication *)sender openFiles:(NSArray *)filenames
{
    for (NSString *filename in filenames) {
        NSString *name = [filename lastPathComponent];
        if ([self isMakefileName:name]) {
            self.makefilePath = filename;
            self.extraArgs = @[];
            return;
        }
    }
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    /* Build's main menu must be present for every launch path (the catalog
     * window and the makefile workflow alike); the catalog path never created
     * a BuildController before showing its window, so without this the app
     * ran with no menu bar. */
    [BuildController setupMainMenu];
}

/* Compiles the program an application lacks from the sources it carries.
   Ends the process with 1 when nothing gets built. */
- (void)buildBundle:(NSString *)path
{
    NSString *name = [[path lastPathComponent] stringByDeletingPathExtension];
    GWBundleSources *sources = [GWBundleSources sourcesInBundle:path];
    /* Two launches at once must not compile into the same application.  The
       lock ends with the process, however that happens. */
    NSString *lockPath = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"build-%lu.lock", (unsigned long)[path hash]]];
    int lock = open([lockPath fileSystemRepresentation], O_RDWR | O_CREAT | O_CLOEXEC, 0600);
    NSString *problem = nil;
    if (!sources) {
        problem = NSLocalizedString(@"The application carries no sources.", @"Alert: no sources");
    } else if (lock < 0 || flock(lock, LOCK_EX | LOCK_NB) != 0) {
        problem = NSLocalizedString(@"The application is already being built.", @"Alert: build running");
    }
    if (problem) {
        NSAlert *alert = [[[NSAlert alloc] init] autorelease];
        [alert setMessageText:name];
        [alert setInformativeText:problem];
        [alert addButtonWithTitle:NSLocalizedString(@"OK", @"OK button")];
        [alert runModal];
        exit(1);
    }

    /* The sources bring their own makefiles, so running them is the user's
       decision. */
    NSAlert *question = [[[NSAlert alloc] init] autorelease];
    [question setMessageText:[NSString stringWithFormat:NSLocalizedString(@"%@ must be built for this computer.", @"Alert title: build missing program"), name]];
    [question setInformativeText:NSLocalizedString(@"It is compiled from the sources it carries. Only build applications you trust.", @"Alert: build missing program")];
    [question addButtonWithTitle:NSLocalizedString(@"Build", @"Build button")];
    [question addButtonWithTitle:NSLocalizedString(@"Cancel", @"Cancel button")];
    if ([question runModal] != NSAlertFirstButtonReturn) {
        exit(1);
    }

    char template[] = "/tmp/Build-bundle-XXXXXXXX";
    if (!mkdtemp(template)) {
        exit(1);
    }
    NSString *work = [NSString stringWithUTF8String:template];
    NSString *root = sources.directory;
    NSString *makefile = sources.makefilePath;
    /* A tree that cannot be written to is compiled from a copy. */
    if (access([root fileSystemRepresentation], W_OK) != 0) {
        NSString *copy = [work stringByAppendingPathComponent:@"Sources"];
        if (![[NSFileManager defaultManager] copyItemAtPath:root toPath:copy error:NULL]) {
            exit(1);
        }
        makefile = [copy stringByAppendingString:[makefile substringFromIndex:[root length]]];
        root = copy;
    }

    /* "make clean" enters this folder before removing *.app; were it missing,
       the removal would happen among the sources. */
    NSString *output = [work stringByAppendingPathComponent:@"build"];
    if (![[NSFileManager defaultManager] createDirectoryAtPath:output
                                   withIntermediateDirectories:NO
                                                    attributes:nil
                                                         error:NULL]) {
        exit(1);
    }

    BuildController *controller = [[BuildController alloc] init];
    [controller setMakefilePath:makefile];
    [controller setBundlePath:path];
    [controller setSourceRoot:root];
    [controller setExtraArgs:[(sources.makeArgs ?: @[]) arrayByAddingObject:
        [@"GNUSTEP_BUILD_DIR=" stringByAppendingString:output]]];
    self.currentController = controller;
    [controller showProgressWindow];
    [controller startBuild];
}

- (void)startBuildWorkflow
{
    if (self.buildBundlePath) {
        [self buildBundle:self.buildBundlePath];
    } else if (self.buildPlistPath) {
        CatalogEntry *entry = [CatalogEntry entryFromInstallPlist:self.buildPlistPath];
        if (!entry) {
            NSAlert *alert = [[NSAlert alloc] init];
            [alert setMessageText:NSLocalizedString(@"Nothing to Build", @"Alert title: placeholder without recipe")];
            [alert setInformativeText:[NSString stringWithFormat:NSLocalizedString(@"%@ does not say what to build.", @"Alert: placeholder without recipe"), self.buildPlistPath]];
            [alert addButtonWithTitle:NSLocalizedString(@"OK", @"OK button")];
            [alert runModal];
            [NSApp terminate:self];
            return;
        }
        [self buildEntry:entry];
    } else if (self.catalogBuildName) {
        [self buildCatalogAppWithName:self.catalogBuildName];
    } else if (self.makefilePath) {
        BuildController *controller = [[BuildController alloc] init];
        [controller setMakefilePath:self.makefilePath];
        [controller setExtraArgs:self.extraArgs];
        [controller setAutoInstallLaunch:self.autoInstallLaunch];
        [controller setKeepBuildDir:self.keepBuildDir];
        self.currentController = controller;
        [controller showWindow];
    } else {
        CatalogController *catalog = [[CatalogController alloc] init];
        self.currentController = catalog;
        [catalog showWindow];
    }
}

- (void)buildCatalogAppWithName:(NSString *)name
{
    NSArray *entries = [CatalogEntry loadCatalog];
    CatalogEntry *entry = nil;
    for (CatalogEntry *e in entries) {
        if ([[e.name lowercaseString] isEqualToString:[name lowercaseString]]) {
            entry = e;
            break;
        }
    }
    if (!entry) {
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:NSLocalizedString(@"Catalog Entry Not Found", @"Alert title: catalog entry missing")];
        [alert setInformativeText:[NSString stringWithFormat:NSLocalizedString(@"No catalog entry named '%@'.", @"Alert: no entry with name"), name]];
        [alert addButtonWithTitle:NSLocalizedString(@"OK", @"OK button")];
        [alert runModal];
        return;
    }
    [self buildEntry:entry];
}

- (void)buildEntry:(CatalogEntry *)entry
{
    NSString *template = [NSString stringWithFormat:@"/tmp/Build-catalog-%@-XXXXXXXX",
                          [entry.name stringByReplacingOccurrencesOfString:@" " withString:@"_"]];
    char *tmpPath = strdup([template UTF8String]);
    if (!mkdtemp(tmpPath)) {
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:NSLocalizedString(@"Clone Failed", @"Alert title: clone failed")];
        [alert setInformativeText:NSLocalizedString(@"Could not create temporary directory.", @"Alert: temp dir error")];
        [alert addButtonWithTitle:NSLocalizedString(@"OK", @"OK button")];
        [alert runModal];
        free(tmpPath);
        return;
    }
    NSString *cloneDir = [[NSString stringWithUTF8String:tmpPath] stringByStandardizingPath];
    free(tmpPath);

    NSString *guessedMakefile = [cloneDir stringByAppendingPathComponent:@"GNUmakefile"];

    BuildController *controller = [[BuildController alloc] init];
    [controller setMakefilePath:guessedMakefile];
    /* Explicit command-line arguments win; otherwise use whatever the catalog
       entry asks for (e.g. OMD_SKIP_TESTS=1 to skip an unbuildable test
       subproject in an aggregate). */
    NSArray *args = self.extraArgs;
    if (!args || [args count] == 0) args = entry.makeArgs;
    [controller setExtraArgs:args ?: @[]];
    [controller setAutoInstallLaunch:self.autoInstallLaunch];
    [controller setKeepBuildDir:self.keepBuildDir];
    [controller setBuildDir:cloneDir];
    [controller setCatalogIconURL:entry.iconURL];
    self.currentController = controller;
    [controller showProgressWindow];
    [NSApp updateWindows];

    /* Clone the repository on a background queue to keep GUI responsive */
    dispatch_async(buildQueue(), ^{
        NSTask *gitTask = [[NSTask alloc] init];
        [gitTask setLaunchPath:BWToolPath(@"git")];
        [gitTask setArguments:[entry cloneArgumentsForURL:entry.gitURL directory:cloneDir]];
        [gitTask setEnvironment:[[NSProcessInfo processInfo] environment]];

    NSPipe *gitPipe = [[NSPipe alloc] init];
    [gitTask setStandardOutput:gitPipe];
    [gitTask setStandardError:gitPipe];
    [gitTask setStandardInput:[NSFileHandle fileHandleWithNullDevice]];

        NSString *logMsg = [NSString stringWithFormat:NSLocalizedString(@"=== Cloning %@ ===\n", @"Log: cloning repo"), entry.gitURL];
        [controller.buildOutput appendString:logMsg];
        dispatch_async(dispatch_get_main_queue(), ^{
            [controller.logController appendLog:logMsg];
        });
        write(STDOUT_FILENO, [logMsg UTF8String], [logMsg length]);

        BOOL cloneOK = YES;
        @try {
            [gitTask launch];

            NSFileHandle *handle = [gitPipe fileHandleForReading];
            while ([gitTask isRunning]) {
                NSData *data = [handle availableData];
                if ([data length] > 0) {
                    NSString *outStr = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
                    [controller.buildOutput appendString:outStr];
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [controller.logController appendLog:outStr];
                    });
                    write(STDOUT_FILENO, [data bytes], [data length]);
                }
            }
            NSData *remaining = [handle readDataToEndOfFile];
            if ([remaining length] > 0) {
                NSString *outStr = [[NSString alloc] initWithData:remaining encoding:NSUTF8StringEncoding];
                [controller.buildOutput appendString:outStr];
                dispatch_async(dispatch_get_main_queue(), ^{
                    [controller.logController appendLog:outStr];
                });
                write(STDOUT_FILENO, [remaining bytes], [remaining length]);
            }
        } @catch (NSException *e) {
            cloneOK = NO;
            dispatch_sync(dispatch_get_main_queue(), ^{
                [controller hideProgressWindow];
                NSAlert *alert = [[NSAlert alloc] init];
                [alert setMessageText:NSLocalizedString(@"Clone Failed", @"Alert title: clone failed")];
                [alert setInformativeText:[NSString stringWithFormat:NSLocalizedString(@"git clone failed: %@", @"Alert: git clone error with reason"), [e reason]]];
                [alert addButtonWithTitle:NSLocalizedString(@"OK", @"OK button")];
                [alert runModal];
                [BuildController scheduleQuit];
            });
        }

        if (cloneOK && [gitTask terminationStatus] != 0) {
            cloneOK = NO;
            dispatch_sync(dispatch_get_main_queue(), ^{
                [controller hideProgressWindow];
                NSAlert *alert = [[NSAlert alloc] init];
                [alert setMessageText:NSLocalizedString(@"Clone Failed", @"Alert title: clone failed")];
                [alert setInformativeText:NSLocalizedString(@"git clone returned an error.", @"Alert: git clone error")];
                [alert addButtonWithTitle:NSLocalizedString(@"OK", @"OK button")];
                [alert runModal];
                [BuildController scheduleQuit];
            });
        }

        /* Libraries kept in repositories of their own go to Libraries/,
           where the build compiles and installs them before the app. */
        if (cloneOK) {
            cloneOK = [entry fetchLibrariesIntoDirectory:cloneDir output:^(NSString *line) {
                NSString *text = [line stringByAppendingString:@"\n"];
                [controller.buildOutput appendString:text];
                dispatch_async(dispatch_get_main_queue(), ^{
                    [controller.logController appendLog:text];
                });
                write(STDOUT_FILENO, [text UTF8String], strlen([text UTF8String]));
            }];
            if (!cloneOK) {
                dispatch_sync(dispatch_get_main_queue(), ^{
                    [controller hideProgressWindow];
                    NSAlert *alert = [[NSAlert alloc] init];
                    [alert setMessageText:NSLocalizedString(@"Clone Failed", @"Alert title: clone failed")];
                    [alert setInformativeText:NSLocalizedString(@"A library the application needs could not be downloaded.", @"Alert: library clone error")];
                    [alert addButtonWithTitle:NSLocalizedString(@"OK", @"OK button")];
                    [alert runModal];
                    [BuildController scheduleQuit];
                });
            }
        }

        if (cloneOK) {
            NSFileManager *fm = [NSFileManager defaultManager];
            NSString *resolvedMakefile = nil;

            if (entry.makefilePath) {
                NSString *mf = [cloneDir stringByAppendingPathComponent:entry.makefilePath];
                if ([fm fileExistsAtPath:mf]) {
                    resolvedMakefile = mf;
                }
            }

            if (!resolvedMakefile) {
                for (NSString *mfName in @[@"GNUmakefile", @"GNUmakefile.in", @"Makefile"]) {
                    NSString *mf = [cloneDir stringByAppendingPathComponent:mfName];
                    if ([fm fileExistsAtPath:mf]) {
                        resolvedMakefile = mf;
                        break;
                    }
                }
            }

            if (!resolvedMakefile) {
                dispatch_sync(dispatch_get_main_queue(), ^{
                    [controller hideProgressWindow];
                    NSAlert *alert = [[NSAlert alloc] init];
                    [alert setMessageText:NSLocalizedString(@"No Makefile Found", @"Alert title: no makefile")];
                    [alert setInformativeText:NSLocalizedString(@"The cloned repository does not contain a GNUmakefile or Makefile.", @"Alert: no makefile in clone")];
                    [alert addButtonWithTitle:NSLocalizedString(@"OK", @"OK button")];
                    [alert runModal];
                    [BuildController scheduleQuit];
                });
            } else {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [controller setMakefilePath:resolvedMakefile];
                    [controller reloadIcon];
                    [controller startBuild];
                });
            }
        }
    });
}

@end