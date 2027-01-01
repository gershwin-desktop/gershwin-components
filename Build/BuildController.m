/*
 * Copyright 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BuildController.h"
#import "GWBundleSources.h"
#import "CatalogEntry.h"
#import "GWBuildEnvironment.h"
#import "GWBuildPreflight.h"
#import "GWBuildFailure.h"
#import "GWProjectLabel.h"
#import "BWProgressEstimate.h"
#import "BWProgressPanel.h"
#import "BWToolPath.h"
#import "GWBuildOutput.h"
#import <PackageManager/GWHeaderDatabase.h>
#import <PackageManager/GWPackageManager.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/wait.h>

#pragma mark - Background queue

dispatch_queue_t buildQueue(void)
{
    static dispatch_queue_t _buildQueue = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        _buildQueue = dispatch_queue_create("Build.buildQueue", DISPATCH_QUEUE_SERIAL);
    });
    return _buildQueue;
}

static NSString *const kProgressFrameName = @"BuildProgress";

#pragma mark - BuildController

@interface BuildController ()
@property (strong) NSTask *preparationTask;
@property (strong, nonatomic) NSArray *blacklist;
@property (strong, nonatomic) NSDictionary *gnustepInfo;
@property (strong) NSString *pendingLibrary;
@property (assign) BOOL headerInstallOffered;
@property (assign) BOOL preflightInstalledPackages;
/* A task's end and the end of its output arrive separately; its result is
   handled only after both, or the last lines - usually why a build failed -
   are lost. */
@property (strong) NSTask *endedTask;
@property (assign) BOOL outputEnded;
@property (assign) BOOL waitingForInstall;
- (BOOL)isItemBlacklisted:(NSString *)item;
@end

/* Interface objects belong to the main thread; preparation runs off it. */
static void onMain(dispatch_block_t block)
{
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_sync(dispatch_get_main_queue(), block);
    }
}

@implementation BuildController

@synthesize makefilePath;
@synthesize logController = _logController;

- (id)init
{
    self = [super init];
    if (self) {
        self.buildOutput = [[NSMutableString alloc] init];
        self.consoleMode = NO;
        _logController = [[BWLogWindowController alloc]
            initWithTitle:NSLocalizedString(@"Build Log", @"Title of the build log window")];
        [[_logController window] setDelegate:self];
    }
    return self;
}

/* Build's main menu is set once at application startup (see
 * BuildApplication applicationDidFinishLaunching), so every window - the
 * catalog and the build workflow alike - has a working menu bar with the
 * standard Cmd+Q quit.  Menu auto-validation is disabled so the items are
 * never greyed out; the actions are standard responder-chain actions. */
+ (void)setupMainMenu
{
    if ([NSApp mainMenu] != nil) return;   /* built once in applicationDidFinishLaunching */

    NSMenu *mainMenu = [[NSMenu alloc] initWithTitle:@""];
    [mainMenu setAutoenablesItems:NO];

    /* Application Menu */
    NSString *appName = [[NSProcessInfo processInfo] processName];
    NSMenuItem *appMenuItem = [[NSMenuItem alloc] initWithTitle:appName
                                                         action:nil
                                                  keyEquivalent:@""];
    [mainMenu addItem:appMenuItem];
    NSMenu *appMenu = [[NSMenu alloc] initWithTitle:appName];
    [appMenu addItemWithTitle:[NSString stringWithFormat:NSLocalizedString(@"About %@", @"About menu item"), appName]
                       action:@selector(orderFrontStandardAboutPanel:)
                keyEquivalent:@""];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:[NSString stringWithFormat:NSLocalizedString(@"Hide %@", @"Hide menu item"), appName]
                       action:@selector(hide:)
                keyEquivalent:@"h"];
    [appMenu addItemWithTitle:NSLocalizedString(@"Hide Others", @"Hide Others menu item")
                       action:@selector(hideOtherApplications:)
                keyEquivalent:@""];
    [appMenu addItemWithTitle:NSLocalizedString(@"Show All", @"Show All menu item")
                       action:@selector(unhideAllApplications:)
                keyEquivalent:@""];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:[NSString stringWithFormat:NSLocalizedString(@"Quit %@", @"Quit menu item"), appName]
                       action:@selector(terminate:)
                keyEquivalent:@"q"];
    [appMenuItem setSubmenu:appMenu];

    /* Edit Menu */
    NSMenuItem *editMenuItem = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Edit", @"Edit menu title")
                                                          action:nil
                                                   keyEquivalent:@""];
    [mainMenu addItem:editMenuItem];
    NSMenu *editMenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Edit", @"Edit menu title")];
    [editMenu addItemWithTitle:NSLocalizedString(@"Undo", @"Undo menu item") action:@selector(undo:) keyEquivalent:@"z"];
    [editMenu addItemWithTitle:NSLocalizedString(@"Redo", @"Redo menu item") action:@selector(redo:) keyEquivalent:@"Z"];
    [editMenu addItem:[NSMenuItem separatorItem]];
    [editMenu addItemWithTitle:NSLocalizedString(@"Cut", @"Cut menu item") action:@selector(cut:) keyEquivalent:@"x"];
    [editMenu addItemWithTitle:NSLocalizedString(@"Copy", @"Copy menu item") action:@selector(copy:) keyEquivalent:@"c"];
    [editMenu addItemWithTitle:NSLocalizedString(@"Paste", @"Paste menu item") action:@selector(paste:) keyEquivalent:@"v"];
    [editMenu addItemWithTitle:NSLocalizedString(@"Select All", @"Select All menu item") action:@selector(selectAll:) keyEquivalent:@"a"];
    [editMenuItem setSubmenu:editMenu];

    /* Window Menu */
    NSMenuItem *windowMenuItem = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Window", @"Window menu title")
                                                           action:nil
                                                    keyEquivalent:@""];
    [mainMenu addItem:windowMenuItem];
    NSMenu *windowMenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Window", @"Window menu title")];
    [windowMenu addItemWithTitle:NSLocalizedString(@"Minimize", @"Minimize menu item")
                          action:@selector(performMiniaturize:)
                   keyEquivalent:@"m"];
    [windowMenu addItemWithTitle:NSLocalizedString(@"Zoom", @"Zoom menu item")
                          action:@selector(performZoom:)
                   keyEquivalent:@""];
    [windowMenu addItem:[NSMenuItem separatorItem]];
    [windowMenu addItemWithTitle:NSLocalizedString(@"Build Log", @"Build Log menu item")
                          action:@selector(showLog:)
                   keyEquivalent:@"l"];
    [windowMenu addItemWithTitle:NSLocalizedString(@"Progress", @"Title of the progress window")
                          action:@selector(showProgress:)
                   keyEquivalent:@""];
    [windowMenu addItem:[NSMenuItem separatorItem]];
    [windowMenu addItemWithTitle:NSLocalizedString(@"Bring All to Front", @"Bring All to Front menu item")
                          action:@selector(arrangeInFront:)
                   keyEquivalent:@""];
    [windowMenu addItem:[NSMenuItem separatorItem]];
    [windowMenu addItemWithTitle:NSLocalizedString(@"Close", @"Close menu item")
                          action:@selector(performClose:)
                   keyEquivalent:@"w"];
    [windowMenuItem setSubmenu:windowMenu];
    [NSApp setWindowsMenu:windowMenu];

    [NSApp setMainMenu:mainMenu];
}

/* "Building TextEdit": the row's title says what the build makes, its
   status line how far it got. */
- (NSString *)buildingTitle
{
    NSString *name = [self displayNameFromMakefile];
    return name ? [NSString stringWithFormat:NSLocalizedString(@"Building %@", @"Window title while building"), name]
                : NSLocalizedString(@"Building...", @"Status: building (no name)");
}

/* The window of the file manager's long-running operations, with the one
   row a build needs, so a build reads like a copy. */
- (void)createProgressWindow
{
    if (_window) return;

    // Closing only puts the window away while the build goes on; Window >
    // Progress brings it back.
    BWProgressPanel *panel = [[BWProgressPanel alloc] initWithRowDelegate:self
                                                             autosaveName:kProgressFrameName];
    _window = panel;
    _row = [panel row];
    [_row setTitle:[self buildingTitle]];
    [self reloadIcon];
    [_window setDelegate:self];
    [_window orderFront:nil];
}

- (void)showWindow
{
    NSLog(@"showWindow: DISPLAY=%s makefilePath=%@", getenv("DISPLAY"), makefilePath);
    if (!getenv("DISPLAY")) {
        if (makefilePath) {
            [self startBuild];
        }
        return;
    }

    NSLog(@"showWindow: calling setupMenu");
    [BuildController setupMainMenu];

    if (makefilePath) {
        NSLog(@"showWindow: calling createProgressWindow");
        [self createProgressWindow];
        NSLog(@"showWindow: calling startBuild");
        [self startBuild];
    } else {
        [self showFileOpenDialog];
    }
}

- (void)showProgressWindow
{
    NSLog(@"showProgressWindow: DISPLAY=%s makefilePath=%@", getenv("DISPLAY"), makefilePath);
    if (!getenv("DISPLAY")) {
        return;
    }

    NSLog(@"showProgressWindow: calling setupMenu");
    [BuildController setupMainMenu];

    NSLog(@"showProgressWindow: calling createProgressWindow");
    [self createProgressWindow];
}

- (void)hideProgressWindow
{
    if (_window) {
        [_window orderOut:nil];
    }
}

- (void)showProgress:(id)sender
{
    BOOL busy = [self.preparationTask isRunning] || (buildTask && [buildTask isRunning]) || (installTask && [installTask isRunning]);
    if (_window && busy) {
        [_window makeKeyAndOrderFront:nil];
    }
}

/* The list the user picked the program from shows the catalog's icon, so the
   windows about that program show it too. Many makefiles name no icon that can
   be read without running make, and nothing is cloned yet when the progress
   window opens. */
- (NSImage *)productIcon
{
    if ([self.catalogIconURL length] > 0) {
        if (!_iconLoader) {
            _iconLoader = [[BWIconLoader alloc] initWithCacheDirectory:[CatalogEntry iconCachePath]];
            __block BuildController *controller = self;
            _iconLoader.didLoad = ^{ [controller reloadIcon]; };
        }
        NSImage *icon = [_iconLoader iconForURLString:self.catalogIconURL];
        if (icon) {
            return icon;
        }
    }
    return [self productIconFromMakefile];
}

- (void)reloadIcon
{
    NSImage *icon = [self productIcon];
    if (!icon) {
        icon = [[NSWorkspace sharedWorkspace] iconForFileType:@"app"];
    }
    [_row setIcon:icon];
}

#pragma mark - Actions

- (void)progressRowDidRequestStop:(BWProgressRow *)row
{
    [_row setStopEnabled:NO];
    [_row setStatus:NSLocalizedString(@"Stopping...", @"Status: the build is being stopped")];
    if ([self.preparationTask isRunning]) {
        [self.preparationTask terminate];
    }
    if (buildTask && [buildTask isRunning]) {
        [buildTask terminate];
    }
    if (installTask && [installTask isRunning]) {
        [installTask terminate];
    }
    // Cancelling aborts the build/install, so mark the project as failed and
    // quit the app cleanly, whether a task was running or not.
    [self labelProjectForResult:GWBuildResultFailed];
    [self quitCleanly];
}

- (void)showLog:(id)sender
{
    NSLog(@"showLog: called");
    if (!_logController) {
        NSLog(@"showLog: _logController is nil");
        return;
    }
    NSWindow *logWin = [_logController window];
    if (!logWin) {
        NSLog(@"showLog: logWin is nil");
        return;
    }
    NSLog(@"showLog: ordering front log window %@", logWin);
    dispatch_async(dispatch_get_main_queue(), ^{
        [logWin orderFront:nil];
        [logWin makeKeyWindow];
        NSLog(@"showLog: window shown");
    });
    NSLog(@"showLog: done (deferred)");
}

#pragma mark - Build

- (BOOL)runSyncTask:(NSString *)launchPath arguments:(NSArray *)args
           directory:(NSString *)dir logPrefix:(NSString *)prefix
{
    NSTask *task = [[NSTask alloc] init];
    [task setCurrentDirectoryPath:dir];
    [task setLaunchPath:launchPath];
    [task setArguments:args];
    [task setEnvironment:[GWBuildEnvironment processEnvironment]];

    NSPipe *pipe = [[NSPipe alloc] init];
    [task setStandardOutput:pipe];
    [task setStandardError:pipe];
    [task setStandardInput:[NSFileHandle fileHandleWithNullDevice]];

    NSString *log = [NSString stringWithFormat:@"=== %@ ===\n", prefix];
    dispatch_async(dispatch_get_main_queue(), ^{
        [_logController appendLog:log];
    });
    write(STDOUT_FILENO, [log UTF8String], [log length]);

    @try {
        [task launch];
        self.preparationTask = task;

        NSFileHandle *handle = [pipe fileHandleForReading];
        while ([task isRunning]) {
            NSData *data = [handle availableData];
            if ([data length] > 0) {
                NSString *outStr = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
                [self.buildOutput appendString:outStr];
                dispatch_async(dispatch_get_main_queue(), ^{
                    [_logController appendLog:outStr];
                });
                write(STDOUT_FILENO, [data bytes], [data length]);
            }
        }
        // Read remaining data
        NSData *remaining = [handle readDataToEndOfFile];
        if ([remaining length] > 0) {
            NSString *outStr = [[NSString alloc] initWithData:remaining encoding:NSUTF8StringEncoding];
            [self.buildOutput appendString:outStr];
            dispatch_async(dispatch_get_main_queue(), ^{
                [_logController appendLog:outStr];
            });
            write(STDOUT_FILENO, [remaining bytes], [remaining length]);
        }

        return [task terminationStatus] == 0;
    } @catch (NSException *exception) {
        NSString *err = [NSString stringWithFormat:@"%@ failed: %@\n", prefix, [exception reason]];
        dispatch_async(dispatch_get_main_queue(), ^{
            [_logController appendLog:err];
        });
        write(STDOUT_FILENO, [err UTF8String], [err length]);
        return NO;
    }
}

- (NSString *)resolveMakePath
{
    NSString *path = BWToolPath(@"gmake");
    return path ?: BWToolPath(@"make");
}

/* Look under both Libraries/ and libs/ for library GNUmakefiles */
- (NSArray *)libraryMakefilesInRepoRoot:(NSString *)repoRoot
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *result = [NSMutableArray array];

    for (NSString *dirName in @[@"Libraries", @"libs"])
    {
        NSString *libsDir = [repoRoot stringByAppendingPathComponent:dirName];
        /* Sorted, so libraries a catalog entry lists are built in order. */
        NSArray *contents = [[fm contentsOfDirectoryAtPath:libsDir error:NULL]
            sortedArrayUsingSelector:@selector(compare:)];
        for (NSString *item in contents)
        {
            NSString *mf = [libsDir stringByAppendingPathComponent:item];
            mf = [mf stringByAppendingPathComponent:@"GNUmakefile"];
            if ([fm fileExistsAtPath:mf])
                [result addObject:mf];
        }
    }
    return result;
}

- (NSString *)findRepoRootFromMakefileDir:(NSString *)makefileDir buildDir:(NSString *)buildDir
{
    /* For catalog builds, buildDir is the clone root */
    if (buildDir && [[self libraryMakefilesInRepoRoot:buildDir] count] > 0)
        return buildDir;

    /* Walk up from the makefile directory looking for Libraries/, libs/, or .git */
    NSString *candidate = makefileDir;
    NSFileManager *fm = [NSFileManager defaultManager];
    while (candidate && [candidate length] > 1)
    {
        if ([[self libraryMakefilesInRepoRoot:candidate] count] > 0
            || [fm fileExistsAtPath:[candidate stringByAppendingPathComponent:@".git"]])
            return candidate;
        candidate = [candidate stringByDeletingLastPathComponent];
    }
    return nil;
}

- (void)buildLibraryDependenciesInDirectory:(NSString *)directory makePath:(NSString *)makePath repoRoot:(NSString *)repoRoot
{
    if (!repoRoot)
        repoRoot = [self findRepoRootFromMakefileDir:directory buildDir:self.buildDir];
    if (!repoRoot)
        return;

    NSArray *libMakefiles = [self libraryMakefilesInRepoRoot:repoRoot];
    if ([libMakefiles count] == 0)
        return;

    for (NSString *fullLibPath in libMakefiles)
    {
        NSString *libDir = [fullLibPath stringByDeletingLastPathComponent];
        NSString *libName = [[libDir lastPathComponent] stringByDeletingPathExtension];
        NSString *logMsg = [NSString stringWithFormat:@"=== Building library: %@ ===\n", libName];
        [self.buildOutput appendString:logMsg];
        onMain(^{ [_logController appendLog:logMsg]; });
        write(STDOUT_FILENO, [logMsg UTF8String], [logMsg length]);

        NSTask *libTask = [[NSTask alloc] init];
        [libTask setCurrentDirectoryPath:libDir];
        [libTask setLaunchPath:@"/bin/sh"];
        [libTask setArguments:[GWBuildEnvironment
            shellArgumentsForCleanBuildWithMake:makePath
                                      arguments:@[@"-f", fullLibPath]
                                           jobs:[GWBuildEnvironment jobs]]];
        [libTask setEnvironment:[GWBuildEnvironment processEnvironment]];

        NSPipe *libPipe = [[NSPipe alloc] init];
        [libTask setStandardOutput:libPipe];
        [libTask setStandardError:libPipe];

        @try {
            [libTask launch];
            self.preparationTask = libTask;

            NSFileHandle *handle = [libPipe fileHandleForReading];
            while ([libTask isRunning]) {
                NSData *data = [handle availableData];
                if ([data length] > 0) {
                    NSString *outStr = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
                    [self.buildOutput appendString:outStr];
                    onMain(^{ [_logController appendLog:outStr]; });
                    write(STDOUT_FILENO, [data bytes], [data length]);
                }
            }
            NSData *remaining = [handle readDataToEndOfFile];
            if ([remaining length] > 0) {
                NSString *outStr = [[NSString alloc] initWithData:remaining encoding:NSUTF8StringEncoding];
                [self.buildOutput appendString:outStr];
                onMain(^{ [_logController appendLog:outStr]; });
                write(STDOUT_FILENO, [remaining bytes], [remaining length]);
            }
        } @catch (NSException *e) {
            NSString *errMsg = [NSString stringWithFormat:@"Failed to build library %@: %@\n", libName, [e reason]];
            [self.buildOutput appendString:errMsg];
            onMain(^{ [_logController appendLog:errMsg]; });
            write(STDOUT_FILENO, [errMsg UTF8String], [errMsg length]);
            return;
        }

        if ([libTask terminationStatus] != 0) {
            NSString *errMsg = [NSString stringWithFormat:@"Library %@ build failed with status %d\n", libName, [libTask terminationStatus]];
            [self.buildOutput appendString:errMsg];
            onMain(^{ [_logController appendLog:errMsg]; });
            write(STDOUT_FILENO, [errMsg UTF8String], [errMsg length]);
            return;
        }

        /* The application install goes through sudo, and so must the
           library's, or it cannot reach the system domain and the
           application then fails to find it. */
        NSTask *libInstallTask = [[NSTask alloc] init];
        [libInstallTask setCurrentDirectoryPath:libDir];
        NSString *sudoPath = (getuid() == 0) ? nil : BWToolPath(@"sudo");
        if (sudoPath) {
            [libInstallTask setLaunchPath:sudoPath];
            [libInstallTask setArguments:@[@"-E", makePath, @"-f", fullLibPath, @"install", BUILD_INSTALL_DOMAIN_ARGUMENT]];
            [libInstallTask setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
        } else {
            [libInstallTask setLaunchPath:makePath];
            [libInstallTask setArguments:@[@"-f", fullLibPath, @"install", BUILD_INSTALL_DOMAIN_ARGUMENT]];
        }
        [libInstallTask setEnvironment:[GWBuildEnvironment processEnvironment]];
        @try {
            [libInstallTask launch];
            self.preparationTask = libInstallTask;
            [libInstallTask waitUntilExit];
        } @catch (NSException *e) {
            NSString *errMsg = [NSString stringWithFormat:@"Failed to install library %@: %@\n", libName, [e reason]];
            [self.buildOutput appendString:errMsg];
            onMain(^{ [_logController appendLog:errMsg]; });
            return;
        }

        NSString *doneMsg = [NSString stringWithFormat:@"=== Library %@ built and installed ===\n", libName];
        [self.buildOutput appendString:doneMsg];
        onMain(^{ [_logController appendLog:doneMsg]; });
        write(STDOUT_FILENO, [doneMsg UTF8String], [doneMsg length]);
    }
}

- (void)runPrebuildStepsInDirectory:(NSString *)directory
                     forceConfigure:(BOOL)forceConfigure
{
    NSFileManager *fm = [NSFileManager defaultManager];

    // 1. autoreconf if needed
    BOOL needsAutoreconf = NO;
    NSString *configureAc = [directory stringByAppendingPathComponent:@"configure.ac"];
    NSString *configureIn = [directory stringByAppendingPathComponent:@"configure.in"];
    NSString *configure = [directory stringByAppendingPathComponent:@"configure"];
    NSString *makefileIn = [directory stringByAppendingPathComponent:@"GNUmakefile.in"];

    if ([fm fileExistsAtPath:configureAc] || [fm fileExistsAtPath:configureIn]) {
        NSString *src = [fm fileExistsAtPath:configureAc] ? configureAc : configureIn;
        if (![fm fileExistsAtPath:configure]) {
            needsAutoreconf = YES;
        } else {
            NSDictionary *srcAttr = [fm attributesOfItemAtPath:src error:NULL];
            NSDictionary *cfgAttr = [fm attributesOfItemAtPath:configure error:NULL];
            if (srcAttr && cfgAttr &&
                [[srcAttr fileModificationDate] laterDate:[cfgAttr fileModificationDate]] == [srcAttr fileModificationDate]) {
                needsAutoreconf = YES;
            }
        }
    }

    if (needsAutoreconf) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (_row) [_row setStatus:NSLocalizedString(@"Running autoreconf...", @"Status: running autoreconf")];
        });
        NSString *autoreconfPath = BWToolPath(@"autoreconf");
        if (autoreconfPath) {
            BOOL ok = [self runSyncTask:autoreconfPath
                              arguments:@[@"-i"]
                              directory:directory
                              logPrefix:@"autoreconf"];
            if (!ok) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (_row) [_row setStatus:NSLocalizedString(@"autoreconf failed", @"Status: autoreconf failed")];
                });
                return;
            }
        }
    }

    // 2. Run configure if present (checks GNUmakefile.in and other .in files)
    if ([fm fileExistsAtPath:makefileIn] || [self hasInFiles:directory]) {
        // If GNUmakefile.in exists but no GNUmakefile yet (or .in is newer), run configure
        NSString *makefilePathLocal = [directory stringByAppendingPathComponent:@"GNUmakefile"];
        BOOL needsConfigure = ![fm fileExistsAtPath:makefilePathLocal];
        if (!needsConfigure) {
            NSDictionary *inAttr = [fm attributesOfItemAtPath:makefileIn error:NULL];
            NSDictionary *mkAttr = [fm attributesOfItemAtPath:makefilePathLocal error:NULL];
            if (inAttr && mkAttr &&
                [[inAttr fileModificationDate] laterDate:[mkAttr fileModificationDate]] == [inAttr fileModificationDate]) {
                needsConfigure = YES;
            }
        }
        // Force a re-configure after the package preflight installed new
        // packages: the earlier configure ran before those headers / tools
        // were present, so its output may be stale.
        if (forceConfigure) needsConfigure = YES;
        if (needsConfigure) {
            if ([fm isExecutableFileAtPath:configure]) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (_row) [_row setStatus:NSLocalizedString(@"Running configure...", @"Status: running configure")];
                });
                [self runSyncTask:configure
                        arguments:@[]
                        directory:directory
                        logPrefix:@"configure"];
            } else if ([fm fileExistsAtPath:configure]) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (_row) [_row setStatus:NSLocalizedString(@"Running configure (sh)...", @"Status: running configure via sh")];
                });
                [self runSyncTask:@"/bin/sh"
                        arguments:@[configure]
                        directory:directory
                        logPrefix:@"configure"];
            }
        }
    }
}

- (BOOL)hasInFiles:(NSString *)directory
{
    NSArray *contents = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:directory error:NULL];
    for (NSString *name in contents) {
        if ([name hasSuffix:@".in"] && ![[name lastPathComponent] hasPrefix:@"."]) {
            return YES;
        }
    }
    return NO;
}

- (void)startBuild
{
    [self.buildOutput setString:@""];
    [_logController clearLog];

    if (!makefilePath) {
        if (_row) [_row setStatus:NSLocalizedString(@"Error: No GNUmakefile specified", @"Status: no makefile given")];
        else fprintf(stderr, "Error: No GNUmakefile specified\n");
        return;
    }

    if (![makefilePath hasPrefix:@"/"]) {
        NSString *currentDir = [[NSFileManager defaultManager] currentDirectoryPath];
        makefilePath = [currentDir stringByAppendingPathComponent:makefilePath];
        makefilePath = [makefilePath stringByStandardizingPath];
        self.makefilePath = makefilePath;
    }

    if (![[NSFileManager defaultManager] fileExistsAtPath:makefilePath]) {
        NSString *msg = [NSString stringWithFormat:@"Error: GNUmakefile not found: %@", makefilePath];
        if (_row) [_row setStatus:msg];
        else fprintf(stderr, "%s\n", [msg UTF8String]);
        return;
    }

    NSString *directory = [makefilePath stringByDeletingLastPathComponent];
    if ([directory length] == 0) directory = @".";

    /* Configure, preflight and dependency builds take minutes. On the main
       thread they would freeze the progress bar, so with a window they run on
       the build queue. Console mode has no run loop to come back to. */
    if (_window) {
        [_row setIndeterminate:YES];
        dispatch_async(buildQueue(), ^{
            [self prepareBuildInDirectory:directory];
        });
    } else {
        [self prepareBuildInDirectory:directory];
    }
}

- (void)prepareBuildInDirectory:(NSString *)directory
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    /* Taken before configure or make write into the tree. */
    if (!self.bundlePath && [defaults boolForKey:@"BuildCopiesSources"]) {
        if (![self snapshotSourcesInDirectory:directory]) {
            return;
        }
        if ([defaults boolForKey:@"BuildSourcesOnly"]) {
            [self createSourcesOnlyApplicationInDirectory:directory];
            return;
        }
    }

    // If source is read-only, copy to a temp directory for building
    if (access([directory UTF8String], W_OK) != 0) {
        NSString *template = @"/tmp/Build-XXXXXXXX";
        char *tmpPath = strdup([template UTF8String]);
        if (mkdtemp(tmpPath)) {
            _objDir = [[NSString stringWithUTF8String:tmpPath] stringByStandardizingPath];

            onMain(^{ if (_row) [_row setStatus:NSLocalizedString(@"Copying source to temp directory...", @"Status: copying source files")]; });

            NSTask *cpTask = [[NSTask alloc] init];
            [cpTask setLaunchPath:BWToolPath(@"cp")];
            [cpTask setArguments:@[@"-a", directory, _objDir]];
            [cpTask launch];
            [cpTask waitUntilExit];

            NSString *srcName = [directory lastPathComponent];
            NSString *destDir = [_objDir stringByAppendingPathComponent:srcName];
            directory = destDir;
            makefilePath = [destDir stringByAppendingPathComponent:
                [makefilePath lastPathComponent]];
            self.makefilePath = makefilePath;
        }
        free(tmpPath);
    }

    NSString *makePath = [self resolveMakePath];
    if (!makePath) {
        if (_row) {
            onMain(^{ [_row setStatus:NSLocalizedString(@"Error: neither gmake nor make found in PATH", @"Status: make tool not found")]; });
        } else {
            fprintf(stderr, "Error: neither gmake nor make found in PATH\n");
        }
        return;
    }

    // Initialize per-project progress tracking
    _projectFileCounts = [[NSMutableArray alloc] init];
    _projectCompiledCounts = [[NSMutableArray alloc] init];
    _currentProjectIndex = -1;
    [_estimate release];
    _estimate = nil;

    [self runPrebuildStepsInDirectory:directory forceConfigure:NO];

    // Install missing system headers before resolving GNUstep dependencies,
    // so the build does not fail on a missing <gphoto2/gphoto2.h>.
    if (![self runPackagePreflightInDirectory:directory]) {
        return;
    }

    // The prebuild steps above ran before any packages were installed, so
    // configure may have missed headers / tools the packages now provide.
    // Re-run configure so its output reflects the fresh environment.
    if (self.preflightInstalledPackages) {
        [self runPrebuildStepsInDirectory:directory forceConfigure:YES];
    }

    // Resolve GNUstep dependencies before building
    [self resolveDependenciesBeforeBuildInDirectory:directory];

    // Build bundled Libraries/ from the same repo (detected automatically)
    [self buildLibraryDependenciesInDirectory:directory makePath:makePath repoRoot:self.sourceRoot];

    onMain(^{
        [self launchBuildInDirectory:directory makePath:makePath];
    });
}

- (void)launchBuildInDirectory:(NSString *)directory makePath:(NSString *)makePath
{
    // Add main project as last progress segment
    NSString *mainTarget = [self productNameFromMakefile];
    NSInteger mainCount = [self countSourceFilesInMakefile:makefilePath
                                                    target:mainTarget
                                                     depth:0];
    [_projectFileCounts addObject:@(mainCount)];
    [_projectCompiledCounts addObject:@(0)];
    _currentProjectIndex = [_projectFileCounts count] - 1;

    [self startFileCountOfTotal:[self totalEstimatedFiles]];

    if (_row) {
        [_row setTitle:[self buildingTitle]];
        [_row setStatus:nil];
    } else {
        fprintf(stderr, "Building…\n");
    }
    [_logController appendLog:[NSString stringWithFormat:NSLocalizedString(@"=== Build started in %@ ===\n", @"Log: build started"), directory]];
    NSLog(@"build: directory=%@ makefilePath=%@", directory, makefilePath);

    buildTask = [[NSTask alloc] init];
    [buildTask setCurrentDirectoryPath:directory];
    [buildTask setLaunchPath:@"/bin/sh"];
    NSMutableArray *taskArgs = [NSMutableArray arrayWithObjects:@"-f", makefilePath, nil];
    if (self.extraArgs) {
        [taskArgs addObjectsFromArray:self.extraArgs];
    }

    // Add dependency include/lib paths to build command (reliable approach)
    NSString *depDir = [directory stringByAppendingPathComponent:@"GNUstepDependencies"];
    if (_dependencyResolved) {
        NSFileManager *fm = [NSFileManager defaultManager];
        NSArray *subs = [fm contentsOfDirectoryAtPath:depDir error:NULL];
        if (subs) {
            NSMutableString *cppFlags = [NSMutableString string];
            NSMutableString *ldFlags = [NSMutableString string];
            NSMutableString *guiLibs = [NSMutableString string];
            for (NSString *sub in subs) {
                // Installed dependencies are found in their domain.
                if ([self isInstalledDependency:sub]) continue;
                NSString *libDir = [depDir stringByAppendingPathComponent:sub];
                NSString *subName = [sub lastPathComponent];
                NSDictionary *subInfo = [[self gnustepInfo] objectForKey:subName];
                NSArray *hdrPrefixes = [subInfo objectForKey:@"headers"];
                NSString *libName = subName;
                if ([hdrPrefixes count] > 0) {
                    libName = [hdrPrefixes objectAtIndex:0];
                }
                // Header path
                NSArray *hdrCandidates = @[
                    [libDir stringByAppendingPathComponent:@"Headers"],
                    libDir
                ];
                for (NSString *hdrDir in hdrCandidates) {
                    if ([fm fileExistsAtPath:hdrDir]) {
                        NSArray *contents = [fm contentsOfDirectoryAtPath:hdrDir error:NULL];
                        for (NSString *f in contents) {
                            if ([[f pathExtension] isEqualToString:@"h"]) {
                                if ([cppFlags length] > 0) [cppFlags appendString:@" "];
                                [cppFlags appendFormat:@"-I%@", hdrDir];
                                break;
                            }
                        }
                        break;
                    }
                }
                // Library path and link flags
                NSString *objDir = [libDir stringByAppendingPathComponent:@"obj"];
                if ([fm fileExistsAtPath:objDir]) {
                    if ([ldFlags length] > 0) [ldFlags appendString:@" "];
                    [ldFlags appendFormat:@"-L%@", objDir];
                    if ([guiLibs length] > 0) [guiLibs appendString:@" "];
                    [guiLibs appendFormat:@"-l%@", libName];
                }
            }
            // Add rpath for runtime: libraries will be in Resources/
            NSString *appName = [self productNameFromMakefile];
            if (appName) {
                if ([ldFlags length] > 0) [ldFlags appendString:@" "];
                [ldFlags appendFormat:@"-Wl,-rpath,'$$ORIGIN/Resources'"];
            }
            if ([cppFlags length] > 0) {
                [taskArgs addObject:[NSString stringWithFormat:@"CPPFLAGS=%@", cppFlags]];
            }
            if ([ldFlags length] > 0) {
                [taskArgs addObject:[NSString stringWithFormat:@"ADDITIONAL_LDFLAGS=%@", ldFlags]];
            }
            if ([guiLibs length] > 0) {
                [taskArgs addObject:[NSString stringWithFormat:@"ADDITIONAL_GUI_LIBS=%@", guiLibs]];
            }
        }
    }
    [buildTask setArguments:[GWBuildEnvironment
        shellArgumentsForCleanBuildWithMake:makePath
                                  arguments:taskArgs
                                       jobs:[GWBuildEnvironment jobs]]];
    [buildTask setEnvironment:[GWBuildEnvironment processEnvironment]];

    outputPipe = [[NSPipe alloc] init];
    [buildTask setStandardOutput:outputPipe];
    [buildTask setStandardError:outputPipe];
    [buildTask setStandardInput:[NSFileHandle fileHandleWithNullDevice]];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(taskDidTerminate:)
                                                 name:NSTaskDidTerminateNotification
                                               object:buildTask];

    NSFileHandle *outputHandle = [outputPipe fileHandleForReading];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(outputAvailable:)
                                                 name:NSFileHandleReadCompletionNotification
                                               object:outputHandle];
    [outputHandle readInBackgroundAndNotify];
    [self waitForTaskAndOutputOfInstall:NO];

    @try {
        [buildTask launch];
    } @catch (NSException *exception) {
        [_row setStatus:[NSString stringWithFormat:NSLocalizedString(@"Error: Failed to start build: %@", @"Status: build failed to start"), [exception reason]]];
    }
}

- (void)showFileOpenDialog
{
    NSOpenPanel *openPanel = [NSOpenPanel openPanel];
    [openPanel setTitle:NSLocalizedString(@"Select GNUmakefile", @"Open panel title")];
    [openPanel setCanChooseFiles:YES];
    [openPanel setCanChooseDirectories:YES];
    [openPanel setAllowsMultipleSelection:NO];

    NSString *defaultDir = @"/Developer/Library/Sources";
    if ([[NSFileManager defaultManager] fileExistsAtPath:defaultDir]) {
        [openPanel setDirectoryURL:[NSURL fileURLWithPath:defaultDir]];
    }

    NSInteger result = [openPanel runModal];
    if (result != NSModalResponseOK) {
        [self quitCleanly];
        return;
    }

    NSArray *urls = [openPanel URLs];
    if ([urls count] > 0) {
        NSString *path = [[urls objectAtIndex:0] path];
        BOOL isDir = NO;
        [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isDir];
        if (isDir) {
            for (NSString *name in @[@"GNUmakefile", @"GNUmakefile.in"]) {
                NSString *mf = [path stringByAppendingPathComponent:name];
                if ([[NSFileManager defaultManager] fileExistsAtPath:mf]) {
                    self.makefilePath = mf;
                    [self createProgressWindow];
                    [self startBuild];
                    return;
                }
            }
        } else {
            self.makefilePath = path;
            [self createProgressWindow];
            [self startBuild];
        }
    }
}

- (void)outputAvailable:(NSNotification *)notification
{
    NSData *data = [[notification userInfo] objectForKey:NSFileHandleNotificationDataItem];
    if ([data length] > 0) {
        NSString *output = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        [self.buildOutput appendString:output];

        write(STDOUT_FILENO, [data bytes], [data length]);

        dispatch_async(dispatch_get_main_queue(), ^{
            [_logController appendLog:output];
        });

        NSInteger percent = [GWBuildOutput percentInOutput:output];
        if (percent >= 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self showPartProgress:percent];
            });
        }

        if ([_projectFileCounts count] > 0) {
            // Count "Compiling file" lines for progress
            NSUInteger compiled = 0;
            NSUInteger pos = 0;
            while (pos < [output length]) {
                NSRange r = [output rangeOfString:@"Compiling file "
                                         options:0
                                           range:NSMakeRange(pos, [output length] - pos)];
                if (r.location == NSNotFound) break;
                compiled++;
                pos = r.location + r.length;
            }
            if (compiled > 0) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self updateProgressForCompiledFiles:compiled
                                              taskRunning:[buildTask isRunning]];
                });
            }
        }

        [[notification object] readInBackgroundAndNotify];
    } else {
        [self noteOutputEnded];
    }
}

/* A part built by another tool counts itself; the files counted ahead say
   nothing about it. */
- (void)showPartProgress:(NSInteger)percent
{
    [_row setIndeterminate:NO];
    [_row setMaxValue:100];
    [_row setDoubleValue:percent];
    [_row setStatus:[NSString stringWithFormat:
        NSLocalizedString(@"%ld%%", @"Status: how far one part of the build is"), (long)percent]];
}

- (void)taskDidTerminate:(NSNotification *)notification
{
    NSTask *task = [notification object];
    dispatch_async(dispatch_get_main_queue(), ^{
        [self noteTaskEnded:task];
    });
}

- (void)waitForTaskAndOutputOfInstall:(BOOL)install
{
    self.endedTask = nil;
    self.outputEnded = NO;
    self.waitingForInstall = install;
}

- (void)noteOutputEnded
{
    self.outputEnded = YES;
    [self finishIfTaskAndOutputEnded];
}

- (void)noteTaskEnded:(NSTask *)task
{
    self.endedTask = task;
    if (!self.outputEnded) {
        /* A process the build started in the background may keep the pipe
           open long after the build itself ended. */
        [self performSelector:@selector(noteOutputEnded) withObject:nil afterDelay:2.0];
    }
    [self finishIfTaskAndOutputEnded];
}

- (void)finishIfTaskAndOutputEnded
{
    NSTask *task = self.endedTask;

    if (!task || !self.outputEnded) {
        return;
    }
    [NSObject cancelPreviousPerformRequestsWithTarget:self
                                             selector:@selector(noteOutputEnded)
                                               object:nil];
    self.endedTask = nil;
    if (self.waitingForInstall) {
        [self installFinished:task];
    } else {
        [self buildFinished:task];
    }
}

- (void)buildFinished:(NSTask *)task
{
    int status = [task terminationStatus];

    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:NSTaskDidTerminateNotification
                                                  object:task];
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:NSFileHandleReadCompletionNotification
                                                  object:nil];

    [_row setIndeterminate:NO];

    if (self.bundlePath) {
        [self finishBundleBuildWithStatus:status];
        return;
    }

    if (self.consoleMode) {
        exit(status == 0 ? 0 : status);
    }

    if (self.autoInstallLaunch) {
        if (status == 0) {
            NSString *ext = [self productExtensionFromMakefile];
            BOOL canLaunch = [ext isEqualToString:@"app"] || [ext isEqualToString:@"prefPane"];
            NSLog(@"autoInstallLaunch: status=0, canLaunch=%d", canLaunch);
            [self startInstallWithLaunch:canLaunch];
        } else {
            [_logController appendLog:[NSString stringWithFormat:
                @"\n=== Build failed (exit %d) ===\n\n", status]];
            [self quitCleanly];
        }
        return;
    }

    // After successful build, embed dependency libraries into the app bundle
    if (status == 0 && _dependencyResolved) {
        NSString *appName = [self productNameFromMakefile];
        if (appName) {
            NSString *dir = [makefilePath stringByDeletingLastPathComponent];
            NSString *appBundle = [[dir stringByAppendingPathComponent:appName]
                stringByAppendingPathExtension:@"app"];
            NSString *resDir = [appBundle stringByAppendingPathComponent:@"Resources"];
            NSString *depDir = [dir stringByAppendingPathComponent:@"GNUstepDependencies"];
            NSFileManager *fm = [NSFileManager defaultManager];
            if ([fm fileExistsAtPath:depDir] && [fm fileExistsAtPath:resDir]) {
                NSArray *subs = [fm contentsOfDirectoryAtPath:depDir error:NULL];
                for (NSString *sub in subs) {
                    // Installed dependencies stay where they were installed.
                    if ([self isInstalledDependency:sub]) continue;
                    NSString *objDir = [[depDir stringByAppendingPathComponent:sub]
                        stringByAppendingPathComponent:@"obj"];
                    NSArray *objects = [fm contentsOfDirectoryAtPath:objDir error:NULL];
                    for (NSString *obj in objects) {
                        if ([[obj pathExtension] isEqualToString:@"so"] ||
                            [obj hasPrefix:@"lib"]) {
                            NSString *src = [objDir stringByAppendingPathComponent:obj];
                            NSString *dst = [resDir stringByAppendingPathComponent:obj];
                            [fm copyItemAtPath:src toPath:dst error:NULL];
                            NSLog(@"embed: copied %@ -> %@", [obj lastPathComponent], dst);
                        }
                    }
                }
            }
        }
    }

    NSString *dName = [self displayNameFromMakefile];

    if (status == 0) {
        [_row setDoubleValue:[_row maxValue]];
        [_row setStatus:dName ? [NSString stringWithFormat:NSLocalizedString(@"%@ built successfully", @"Status: build succeeded for app"), dName] : NSLocalizedString(@"Build completed successfully", @"Status: build succeeded (no name)")];
    } else {
        [_row setStatus:dName ? [NSString stringWithFormat:NSLocalizedString(@"Failed to build %@", @"Status: build failed for app"), dName] : NSLocalizedString(@"Build failed", @"Status: build failed (no name)")];
    }

    [_logController appendLog:[NSString stringWithFormat:
        NSLocalizedString(@"\n=== Build %@ (exit %d) ===\n\n", @"Log: build result"), status == 0 ? NSLocalizedString(@"succeeded", @"Build status") : NSLocalizedString(@"failed", @"Build status"), status]];

    if (_window) [_window orderOut:nil];

    // If the compiler could not find a header that the header database maps
    // to an installable package, offer to install it and rebuild. On decline
    // or install failure, fall through to the plain error dialog.
    if (status != 0 && [self offerPackageInstallForMissingHeaders]) {
        return;
    }

    if (status != 0) {
        [self labelProjectForResult:GWBuildResultFailed];
    }

    NSString *succeededMsg = dName ? [NSString stringWithFormat:NSLocalizedString(@"%@ built successfully.", @"Dialog: build succeeded for app"), dName] : NSLocalizedString(@"The build completed successfully.", @"Dialog: build succeeded (no name)");
    NSString *failedTitle = dName ? [NSString stringWithFormat:NSLocalizedString(@"Failed to build %@", @"Dialog title: build failed for app"), dName] : NSLocalizedString(@"Build Failed", @"Dialog title: build failed (no name)");

    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:(status == 0) ? NSLocalizedString(@"Build Succeeded", @"Alert title: build succeeded") : failedTitle];
    [alert setInformativeText:(status == 0)
        ? succeededMsg
        : [self formatErrorOutput:self.buildOutput]];
    if (status == 0) {
        NSImage *check = [NSImage imageNamed:@"check"];
        if (check) [alert setIcon:check];
    }

    BOOL canLaunch = NO;
    if (status == 0) {
        NSString *ext = [self productExtensionFromMakefile];
        canLaunch = [ext isEqualToString:@"app"] || [ext isEqualToString:@"prefPane"];
    }

    // Auto-resolve missing GNUstep libraries without dialog
    if (status != 0 && !_dependencyResolved) {
        NSLog(@"buildFinished: no dependencies to resolve, showing dialog");
    }

    if (status == 0) {
        if (canLaunch) {
            [alert addButtonWithTitle:NSLocalizedString(@"Install and Launch", @"Button: install and launch app")];
        }
        [alert addButtonWithTitle:NSLocalizedString(@"Install", @"Button: install app")];
    }
    [alert addButtonWithTitle: (status == 0) ? NSLocalizedString(@"OK", @"OK button") : NSLocalizedString(@"Cancel", @"Cancel button")];
    if (status != 0) {
        [alert addButtonWithTitle:NSLocalizedString(@"Show Build Log", @"Button: show build log")];
    }

    NSInteger button = [alert runModal];
    NSLog(@"buildFinished: button=%ld (status=%d, canLaunch=%d)", (long)button, status, canLaunch);

    if (status == 0 && canLaunch && button == NSAlertFirstButtonReturn) {
        NSLog(@"buildFinished: Install and Launch");
        [self startInstallWithLaunch:YES];
    } else if (status == 0 && button == (canLaunch ? NSAlertSecondButtonReturn : NSAlertFirstButtonReturn)) {
        NSLog(@"buildFinished: Install");
        [self startInstallWithLaunch:NO];
    } else if (status == 0) {
        NSLog(@"buildFinished: OK");
        [self labelProjectForResult:GWBuildResultBuilt];
        NSString *revealed = [self revealBuiltProduct];
        /* Deleting the temp copy would empty the viewer we just opened. */
        if (!(revealed && _objDir && [revealed hasPrefix:_objDir])) {
            [self cleanupTempDir];
        }
        [self quitCleanly];
    } else if (status != 0 && button == NSAlertSecondButtonReturn) {
        NSLog(@"buildFinished: Show Build Log");
        [self showLog:nil];
    } else {
        NSLog(@"buildFinished: Cancel");
        [self cleanupTempDir];
        [self quitCleanly];
    }
    NSLog(@"buildFinished: done");
}

/* Quit the app after the result alert has fully unwound.  The Eau alert
 * panel stops its modal on the next run loop pass and the panel is still
 * being torn down while the button handler runs; terminating synchronously
 * then closes the panel mid-teardown and the window churn crashes the
 * desktop's window tracking (Workspace/Menu die flooded with BadWindow).
 * Terminating from a later, idle run loop pass (the same state a SIGTERM
 * finds) is clean.  Every finish path - OK/Cancel, install, launch, clone
 * failure - quits through here. */
- (void)quitCleanly
{
    [BuildController scheduleQuit];
}

+ (void)scheduleQuit
{
    [NSApp performSelector:@selector(terminate:)
                withObject:nil
                afterDelay:0.5
                   inModes:[NSArray arrayWithObjects:
                     NSDefaultRunLoopMode,
                     NSModalPanelRunLoopMode,
                     NSEventTrackingRunLoopMode,
                     nil]];
}

#pragma mark - Sources in the application

- (void)failWithMessage:(NSString *)message
{
    [self.buildOutput appendFormat:@"%@\n", message];
    fprintf(stderr, "%s\n", [message UTF8String]);
    onMain(^{
        [_logController appendLog:[message stringByAppendingString:@"\n"]];
        [_row setIndeterminate:NO];
        [_row setStatus:message];
    });
}

- (BOOL)snapshotSourcesInDirectory:(NSString *)directory
{
    char template[] = "/tmp/Build-sources-XXXXXXXX";
    if (!mkdtemp(template)) {
        [self failWithMessage:NSLocalizedString(@"Could not create temporary directory.", @"Alert: temp dir error")];
        return NO;
    }
    _snapshotDir = [[NSString stringWithUTF8String:template] copy];

    NSError *error = nil;
    if (![GWBundleSources copyTreeAt:(self.buildDir ?: directory)
                        makefilePath:makefilePath
                            makeArgs:self.extraArgs
                                  to:_snapshotDir
                               error:&error]) {
        [self failWithMessage:[NSString stringWithFormat:NSLocalizedString(@"The sources could not be copied: %@", @"Status: copying sources failed"), [error localizedDescription]]];
        return NO;
    }
    return YES;
}

/* Runs a tool to its end and adds what it says to the build log. */
- (BOOL)runLogged:(NSString *)tool arguments:(NSArray *)arguments directory:(NSString *)directory
{
    NSTask *task = [[[NSTask alloc] init] autorelease];
    NSPipe *pipe = [NSPipe pipe];
    [task setLaunchPath:tool];
    [task setArguments:arguments];
    if (directory) {
        [task setCurrentDirectoryPath:directory];
    }
    [task setEnvironment:[GWBuildEnvironment processEnvironment]];
    [task setStandardOutput:pipe];
    [task setStandardError:pipe];
    [task setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
    @try {
        [task launch];
    } @catch (NSException *e) {
        [self failWithMessage:[e reason]];
        return NO;
    }
    NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    NSString *output = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
    if ([output length] > 0) {
        [self.buildOutput appendString:output];
        write(STDOUT_FILENO, [data bytes], [data length]);
        onMain(^{ [_logController appendLog:output]; });
    }
    return [task terminationStatus] == 0;
}

/* Runs platform-install.sh, as root where the target needs it. */
- (BOOL)runPlatformScript:(NSArray *)arguments asRoot:(BOOL)asRoot
{
    NSString *script = [[NSBundle mainBundle] pathForResource:@"platform-install" ofType:@"sh"];
    NSString *sudo = asRoot ? BWToolPath(@"sudo") : nil;
    if (!script || (asRoot && !sudo)) {
        [self failWithMessage:NSLocalizedString(@"Error: platform-install.sh is missing", @"Status: broken installation of Build")];
        return NO;
    }
    NSMutableArray *all = [NSMutableArray array];
    if (sudo) {
        [all addObjectsFromArray:@[@"-E", @"/bin/sh"]];
    }
    [all addObject:script];
    [all addObjectsFromArray:arguments];
    return [self runLogged:(sudo ? sudo : @"/bin/sh") arguments:all directory:nil];
}

/* Only the property list, resources and sources; gnustep-make can produce the
   first two without compiling anything. */
- (void)createSourcesOnlyApplicationInDirectory:(NSString *)directory
{
    NSString *name = [self productNameFromMakefile];
    char template[] = "/tmp/Build-bundle-XXXXXXXX";
    if ([name length] == 0 || ![[self productExtensionFromMakefile] isEqualToString:@"app"]
        || !mkdtemp(template)) {
        [self failWithMessage:NSLocalizedString(@"Only applications can be created without compiling.", @"Status: not an application")];
        return;
    }
    NSString *staging = [NSString stringWithUTF8String:template];
    NSString *app = [[staging stringByAppendingPathComponent:name] stringByAppendingPathExtension:@"app"];
    NSString *resources = [app stringByAppendingPathComponent:@"Resources"];
    NSMutableArray *arguments = [NSMutableArray arrayWithObjects:
        @"-f", makefilePath,
        [@"GNUSTEP_INSTANCE=" stringByAppendingString:name],
        @"GNUSTEP_TYPE=app", @"GNUSTEP_OPERATION=all", @"_GNUSTEP_MAKE_PARALLEL=no",
        [@"GNUSTEP_BUILD_DIR=" stringByAppendingString:staging], nil];
    if (self.extraArgs) {
        [arguments addObjectsFromArray:self.extraArgs];
    }
    [arguments addObjectsFromArray:@[resources,
        [resources stringByAppendingPathComponent:@"Info-gnustep.plist"],
        @"shared-instance-bundle-all"]];

    NSString *root = [NSSearchPathForDirectoriesInDomains(NSApplicationDirectory, NSLocalDomainMask, YES) firstObject];
    BOOL ok = [self runLogged:[self resolveMakePath] arguments:arguments directory:directory]
        && [self runPlatformScript:@[@"--skeleton", app, root, _snapshotDir] asRoot:(getuid() != 0)];
    [[NSFileManager defaultManager] removeItemAtPath:staging error:NULL];
    if (!ok) {
        [self failWithMessage:NSLocalizedString(@"Install failed", @"Status: install failed")];
        return;
    }

    onMain(^{
        [_window orderOut:nil];
        NSAlert *alert = [[[NSAlert alloc] init] autorelease];
        [alert setMessageText:[NSString stringWithFormat:NSLocalizedString(@"%@ was installed.", @"Alert title: sources only"), name]];
        [alert setInformativeText:NSLocalizedString(@"It is compiled when you open it for the first time.", @"Alert: sources only")];
        [alert addButtonWithTitle:NSLocalizedString(@"Show", @"Button: show the application")];
        [alert addButtonWithTitle:NSLocalizedString(@"OK", @"OK button")];
        if ([alert runModal] == NSAlertFirstButtonReturn) {
            NSString *installed = [root stringByAppendingPathComponent:[app lastPathComponent]];
            if (![[NSWorkspace sharedWorkspace] selectFile:installed inFileViewerRootedAtPath:root]) {
                NSLog(@"createSourcesOnlyApplication: Filer did not show %@", installed);
            }
        }
        [self cleanupTempDir];
        [self cleanupCatalogBuildDir];
        [self quitCleanly];
    });
}

/* The launcher that started Build looks for the program again when this
   process ends, so the exit status is the result. */
- (void)finishBundleBuildWithStatus:(int)status
{
    NSString *leaf = [self.bundlePath lastPathComponent];
    NSString *buildRoot = self.sourceRoot;
    /* Aggregate projects put the application in a subproject. */
    NSString *built = nil;
    NSDirectoryEnumerator *walk = [[NSFileManager defaultManager] enumeratorAtPath:buildRoot];
    NSString *item;
    while ((item = [walk nextObject]) != nil) {
        if ([[item lastPathComponent] isEqualToString:leaf]) {
            built = [buildRoot stringByAppendingPathComponent:item];
            break;
        }
    }

    BOOL ok = status == 0 && built
        && [self runPlatformScript:@[@"--adopt", self.bundlePath, built]
                            asRoot:(access([self.bundlePath fileSystemRepresentation], W_OK) != 0)];
    [[NSFileManager defaultManager] removeItemAtPath:[buildRoot stringByDeletingLastPathComponent] error:NULL];
    [self cleanupTempDir];
    if (ok) {
        exit(0);
    }

    [_window orderOut:nil];
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    [alert setMessageText:NSLocalizedString(@"Build Failed", @"Dialog title: build failed (no name)")];
    [alert setInformativeText:[self formatErrorOutput:self.buildOutput]];
    [alert addButtonWithTitle:NSLocalizedString(@"OK", @"OK button")];
    [alert runModal];
    exit(1);
}

#pragma mark - Install

- (void)startInstallWithLaunch:(BOOL)shouldLaunch
{
    if (!makefilePath) return;

    installShouldLaunch = shouldLaunch;

    /* This runs from the result alert's button handler.  The Eau alert panel
     * is still tearing down at this point, and ordering the progress window
     * in underneath it churns the window list while the panel's own window
     * is being destroyed: the desktop answers with BadPicture and the app
     * dies with SIGSEGV a few milliseconds later.  Wait for the panel to go
     * away first, the same way scheduleQuit does before terminating. */
    [self performSelector:@selector(beginInstallWithLaunch)
               withObject:nil
               afterDelay:0.5
                  inModes:[NSArray arrayWithObjects:
                            NSDefaultRunLoopMode,
                            NSModalPanelRunLoopMode,
                            NSEventTrackingRunLoopMode,
                            nil]];
}

- (void)beginInstallWithLaunch
{
    if (!makefilePath) return;

    [_window orderFront:nil];
    [_row setTitle:NSLocalizedString(@"Installing...", @"Status: installing")];
    [_row setStatus:nil];
    [_row setIndeterminate:YES];
    [self.buildOutput setString:@""];
    [_logController appendLog:@"\n=== Install started ===\n"];

    NSString *directory = [makefilePath stringByDeletingLastPathComponent];
    if ([directory length] == 0) directory = @".";

    NSString *sudoPath = BWToolPath(@"sudo");
    if (!sudoPath) {
        [_row setStatus:NSLocalizedString(@"Error: sudo not found in PATH", @"Status: sudo not found")];
        return;
    }
    NSString *gmakePath = BWToolPath(@"gmake");
    if (!gmakePath) {
        [_row setStatus:NSLocalizedString(@"Error: gmake not found in PATH", @"Status: gmake not found")];
        return;
    }

    installTask = [[NSTask alloc] init];
    [installTask setCurrentDirectoryPath:directory];
    [installTask setLaunchPath:sudoPath];
    /* The script runs gmake and then moves each installed program into its
       platform directory, which needs the same rights as the install. */
    NSString *script = [[NSBundle mainBundle] pathForResource:@"platform-install" ofType:@"sh"];
    if (!script) {
        [_row setStatus:NSLocalizedString(@"Error: platform-install.sh is missing", @"Status: broken installation of Build")];
        return;
    }
    NSString *roots = [NSSearchPathForDirectoriesInDomains(NSApplicationDirectory,
                                                           NSLocalDomainMask, YES)
                          componentsJoinedByString:@":"];
    NSMutableArray *arguments = [NSMutableArray arrayWithObjects:@"-E", @"/bin/sh", script, nil];
    if (_snapshotDir) {
        [arguments addObjectsFromArray:@[@"--sources", _snapshotDir]];
    }
    [arguments addObjectsFromArray:@[roots, gmakePath, @"-f", makefilePath,
                                     @"install", BUILD_INSTALL_DOMAIN_ARGUMENT]];
    [installTask setArguments:arguments];
    [installTask setEnvironment:[GWBuildEnvironment processEnvironment]];

    installPipe = [[NSPipe alloc] init];
    [installTask setStandardOutput:installPipe];
    [installTask setStandardError:installPipe];
    [installTask setStandardInput:[NSFileHandle fileHandleWithNullDevice]];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(installDidTerminate:)
                                                 name:NSTaskDidTerminateNotification
                                               object:installTask];

    NSFileHandle *handle = [installPipe fileHandleForReading];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(installOutputAvailable:)
                                                 name:NSFileHandleReadCompletionNotification
                                               object:handle];
    [handle readInBackgroundAndNotify];
    [self waitForTaskAndOutputOfInstall:YES];

    @try {
        [installTask launch];
    } @catch (NSException *exception) {
        [_row setStatus:[NSString stringWithFormat:NSLocalizedString(@"Install failed: %@", @"Status: install failed with reason"), [exception reason]]];
        installTask = nil;
        installPipe = nil;
    }
}

- (void)installOutputAvailable:(NSNotification *)notification
{
    NSData *data = [[notification userInfo] objectForKey:NSFileHandleNotificationDataItem];
    if ([data length] > 0) {
        NSString *output = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        [self.buildOutput appendString:output];

        write(STDOUT_FILENO, [data bytes], [data length]);

        dispatch_async(dispatch_get_main_queue(), ^{
            [_logController appendLog:output];
        });

        [[notification object] readInBackgroundAndNotify];
    } else {
        [self noteOutputEnded];
    }
}

- (void)installDidTerminate:(NSNotification *)notification
{
    NSTask *task = [notification object];
    dispatch_async(dispatch_get_main_queue(), ^{
        [self noteTaskEnded:task];
    });
}

- (void)installFinished:(NSTask *)task
{
    int status = [task terminationStatus];

    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:NSTaskDidTerminateNotification
                                                  object:task];
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:NSFileHandleReadCompletionNotification
                                                  object:nil];
    installTask = nil;
    installPipe = nil;

    [_row setIndeterminate:NO];

    [_logController appendLog:[NSString stringWithFormat:
        NSLocalizedString(@"\n=== Install %@ (exit %d) ===\n", @"Log: install result"), status == 0 ? NSLocalizedString(@"succeeded", @"Build status") : NSLocalizedString(@"failed", @"Build status"), status]];

    if (_window) [_window orderOut:nil];

    if (status != 0) {
        [_row setStatus:NSLocalizedString(@"Install failed", @"Status: install failed")];
        [self labelProjectForResult:GWBuildResultFailed];

        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:NSLocalizedString(@"Install Failed", @"Alert title: install failed")];
        [alert setInformativeText:[self formatErrorOutput:self.buildOutput]];
        [alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"Cancel button")];
        [alert addButtonWithTitle:NSLocalizedString(@"Show Build Log", @"Button: show build log")];
        NSInteger button = [alert runModal];

        if (button == NSAlertSecondButtonReturn) {
            [self showLog:nil];
            return;
        }
        [self cleanupTempDir];
        [self quitCleanly];
        return;
    }

    [_row setStatus:NSLocalizedString(@"Install completed", @"Status: install finished")];

    if (installShouldLaunch) {
        NSString *name = [self productNameFromMakefile];
        NSString *ext = [self productExtensionFromMakefile];
        if (name) {
            NSString *productPath = nil;
            if ([ext isEqualToString:@"prefPane"]) {
                NSString *bundlesDir = [NSSearchPathForDirectoriesInDomains(
                    NSLibraryDirectory, NSSystemDomainMask, YES) lastObject];
                bundlesDir = [bundlesDir stringByAppendingPathComponent:@"Bundles"];
                productPath = [[bundlesDir stringByAppendingPathComponent:name]
                    stringByAppendingPathExtension:ext];
                if (![[NSFileManager defaultManager] fileExistsAtPath:productPath]) {
                    productPath = nil;
                }
            } else {
                /* Resolve the real install location instead of guessing via the
                   workspace application index, which does not know a freshly
                   installed app (it lands in the LOCAL domain's
                   Applications dir, e.g. /Local/Applications). */
                productPath = [self installedAppPathForName:name];
            }
            if (productPath) {
                /* Launch off the main thread so the UI does not freeze while the
                   freshly installed app starts. The launch result decides the
                   project's green/red label. */
                [NSThread detachNewThreadWithBlock: ^{
                    BOOL launched = [self launchInstalledAppAtPath:productPath
                                                         extension:ext];
                    [self performSelectorOnMainThread: @selector(finishLaunchAndExit:)
                                           withObject: [NSNumber numberWithBool:launched]
                                        waitUntilDone: NO];
                }];
                return;
            }
        }

        [self labelProjectForResult:GWBuildResultFailed];
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:NSLocalizedString(@"Launch Failed", @"Alert title: launch failed")];
        [alert setInformativeText:NSLocalizedString(@"The application was installed, but could not be launched.", @"Alert: installed but failed to launch")];
        [alert addButtonWithTitle:NSLocalizedString(@"OK", @"OK button")];
        [alert runModal];
    } else {
        [self labelProjectForResult:GWBuildResultBuilt];
    }

    [self cleanupTempDir];
    [self quitCleanly];
}

/* Path of the product this build just produced.  It sits next to the
   GNUmakefile, or in the subproject directory that declares it; tools are
   linked into obj/ instead of a bundle. */
- (NSString *)builtProductPath
{
    NSString *name = [self productNameFromMakefile];
    NSString *ext = [self productExtensionFromMakefile];
    if ([name length] == 0 || [ext length] == 0) return nil;

    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = [makefilePath stringByDeletingLastPathComponent];

    if ([ext isEqualToString:@"tool"]) {
        NSString *tool = [[dir stringByAppendingPathComponent:@"obj"]
            stringByAppendingPathComponent:name];
        return [fm fileExistsAtPath:tool] ? tool : nil;
    }

    NSString *leaf = [name stringByAppendingPathExtension:ext];
    NSString *product = [dir stringByAppendingPathComponent:leaf];
    if ([fm fileExistsAtPath:product]) return product;

    for (NSString *entry in [fm contentsOfDirectoryAtPath:dir error:NULL]) {
        NSString *nested = [[dir stringByAppendingPathComponent:entry]
            stringByAppendingPathComponent:leaf];
        if ([fm fileExistsAtPath:nested]) return nested;
    }
    return nil;
}

/* OK ends the session without installing, so the only thing left to do with
   the result is to find it: select it in Workspace, like "Show In File
   Viewer" does.  Returns the revealed path, or nil if there was none. */
- (NSString *)revealBuiltProduct
{
    NSString *product = [self builtProductPath];
    if (!product) {
        NSLog(@"revealBuiltProduct: no product found for %@", makefilePath);
        return nil;
    }
    if (![[NSWorkspace sharedWorkspace]
            selectFile:product
            inFileViewerRootedAtPath:[product stringByDeletingLastPathComponent]]) {
        NSLog(@"revealBuiltProduct: Workspace did not show %@", product);
    }
    return product;
}

/* After `gmake install` the product sits in one of the standard Applications
   directories of the SYSTEM/LOCAL/USER/NETWORK domains (Build installs into
   the LOCAL domain, i.e. /Local/Applications). The workspace
   application index does not know about a just-installed bundle, so resolve the
   actual path ourselves by scanning those directories. */
- (NSString *)installedAppPathForName:(NSString *)name
{
    if (!name) return nil;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *appName = [name stringByAppendingPathExtension:@"app"];

    NSMutableArray *roots = [NSMutableArray array];
    NSSearchPathDomainMask domains[] = { NSSystemDomainMask, NSLocalDomainMask,
                                         NSUserDomainMask, NSNetworkDomainMask };
    for (int i = 0; i < 4; i++) {
        [roots addObjectsFromArray:
            NSSearchPathForDirectoriesInDomains(NSApplicationDirectory, domains[i], YES)];
        NSArray *libDirs = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory,
                                                               domains[i], YES);
        for (NSString *ld in libDirs) {
            [roots addObject:[ld stringByAppendingPathComponent:@"CoreServices/Applications"]];
            [roots addObject:[ld stringByAppendingPathComponent:@"Bundles"]];
        }
    }
    [roots addObject:@"/System/Applications"];
    [roots addObject:@"/System/Library/Applications"];
    [roots addObject:@"/System/Library/CoreServices/Applications"];
    [roots addObject:@"/Local/Applications"];
    [roots addObject:@"/Local/Library/Applications"];
    [roots addObject:[@"~/Applications" stringByExpandingTildeInPath]];

    for (NSString *root in roots) {
        if ([root length] == 0) continue;
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:root isDirectory:&isDir] || !isDir) continue;

        /* Direct child <name>.app ... */
        NSString *cand = [root stringByAppendingPathComponent:appName];
        if ([fm fileExistsAtPath:cand]) return cand;

        /* ... and one level deep, e.g. <root>/<subdir>/<name>.app. */
        NSArray *entries = [fm contentsOfDirectoryAtPath:root error:NULL];
        for (NSString *e in entries) {
            NSString *nested = [[root stringByAppendingPathComponent:e]
                stringByAppendingPathComponent:appName];
            if ([fm fileExistsAtPath:nested]) return nested;
        }
    }
    return nil;
}

/* Close every inherited descriptor above stderr in a freshly forked child.
   Build is an X client, so the child would otherwise inherit the display
   connection (and its MIT-SHM segments) across exec.  openapp would then
   share one X socket with Build: both processes read and write the same
   connection, the reply stream desynchronises, and the desktop sees
   BadPicture/BadWindow storms before Build dies with SIGSEGV.  Closing the
   descriptors before exec is the standard fork/exec hygiene and leaves the
   launched app to open its own connection. */
static void closeInheritedDescriptors(int keep)
{
    /* Cap the walk so a huge RLIMIT_NOFILE cannot turn this into a long
       loop; the descriptors Build actually holds are all low numbers. */
    long max = sysconf(_SC_OPEN_MAX);
    if (max <= 0 || max > 4096) max = 4096;
    for (int fd = STDERR_FILENO + 1; fd < (int)max; fd++) {
        if (fd != keep) {
            close(fd);
        }
    }
}

/* Launch an installed product by its actual path.  For apps we fork/exec
   openapp in a new session (setsid) so the launched app is completely
   detached from Build.app.  openapp execs the application itself rather
   than exiting, so the exec happens in a grandchild: the child exits at
   once and Build is never the application's parent waiting for it to quit.
   A close-on-exec pipe tells whether the exec worked: it closes unread when
   it did, and carries errno when it did not. */
- (BOOL)launchInstalledAppAtPath:(NSString *)productPath extension:(NSString *)ext
{
    if ([ext isEqualToString:@"prefPane"]) {
        return [[NSWorkspace sharedWorkspace] launchApplication:@"SystemPreferences"];
    }
    NSString *openapp = [NSTask launchPathForTool:@"openapp"];
    if (!openapp) return NO;

    /* Resolve the paths to C strings before forking: this runs on a
       background thread of a process that has other threads, and only
       async-signal-safe work may touch state between fork() and exec. */
    const char *execPath = strdup([openapp fileSystemRepresentation]);
    const char *execArg = strdup([productPath fileSystemRepresentation]);
    if (!execPath || !execArg) {
        free((void *)execPath);
        free((void *)execArg);
        return NO;
    }

    int report[2];
    if (pipe(report) != 0) {
        free((void *)execPath);
        free((void *)execArg);
        return NO;
    }
    fcntl(report[1], F_SETFD, FD_CLOEXEC);

    pid_t pid = fork();
    if (pid < 0) {
        close(report[0]);
        close(report[1]);
        free((void *)execPath);
        free((void *)execArg);
        return NO;
    }

    if (pid == 0) {
        /* Child: new session so the launched app is fully detached. */
        setsid();
        pid_t grandchild = fork();
        if (grandchild != 0) {
            _exit(grandchild < 0 ? 1 : 0);
        }
        closeInheritedDescriptors(report[1]);
        int fd = open("/dev/null", O_RDONLY);
        if (fd >= 0) { dup2(fd, STDIN_FILENO); close(fd); }
        char *argv[] = {(char *)execPath, (char *)execArg, NULL};
        execvp(execPath, argv);
        int failure = errno;
        ssize_t written = write(report[1], &failure, sizeof(failure));
        (void)written;
        _exit(1);
    }

    /* Parent: the child exits as soon as it has forked the grandchild. */
    close(report[1]);
    int status = 0;
    while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {
        /* a signal arrived; keep waiting for our child */
    }
    int failure = 0;
    ssize_t got;
    do {
        got = read(report[0], &failure, sizeof(failure));
    } while (got < 0 && errno == EINTR);
    close(report[0]);
    free((void *)execPath);
    free((void *)execArg);
    /* Nothing to read means the pipe closed on exec: the app is starting. */
    return WIFEXITED(status) && WEXITSTATUS(status) == 0 && got == 0;
}

- (NSString *)displayNameFromMakefile
{
    NSString *content = [NSString stringWithContentsOfFile:makefilePath
                                                  encoding:NSUTF8StringEncoding
                                                     error:NULL];
    if (!content) return nil;

    // Prefer the actual product name (descends into subprojects for aggregate
    // makefiles, e.g. the AddressManager app inside an "Addresses" aggregate)
    // over the aggregate's PACKAGE_NAME.
    NSString *product = [self productNameFromMakefile:makefilePath];
    if ([product length] > 0) return product;

    NSArray *lines = [content componentsSeparatedByString:@"\n"];
    for (NSString *varName in @[@"APP_NAME", @"PACKAGE_NAME"]) {
        for (NSString *line in lines) {
            NSString *trimmed = [line stringByTrimmingCharactersInSet:
                [NSCharacterSet whitespaceCharacterSet]];
            if ([trimmed hasPrefix:varName]) {
                NSString *val = [self parseVariableValue:trimmed];
                if ([val length] > 0) return val;
            }
        }
    }
    return nil;
}

- (NSImage *)productIconFromMakefile
{
    NSString *content = [NSString stringWithContentsOfFile:makefilePath
                                                  encoding:NSUTF8StringEncoding
                                                     error:NULL];
    if (!content) return nil;

    NSString *target = [self productNameFromMakefile];
    NSString *dir = [makefilePath stringByDeletingLastPathComponent];

    // Join backslash continuations
    NSMutableString *joined = [NSMutableString stringWithString:content];
    [joined replaceOccurrencesOfString:@"\\\n"
                            withString:@" "
                               options:0
                                 range:NSMakeRange(0, [joined length])];
    NSArray *joinedLines = [joined componentsSeparatedByString:@"\n"];

    // Step 1: try APPLICATION_ICON from makefile
    NSString *imgName = nil;
    for (NSString *line in joinedLines) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceCharacterSet]];
        NSArray *vars = @[[NSString stringWithFormat:@"%@_APPLICATION_ICON", target],
                          @"APPLICATION_ICON"];
        for (NSString *var in vars) {
            if ([trimmed hasPrefix:var]) {
                imgName = [self parseVariableValue:trimmed];
                if ([imgName length] > 0) break;
            }
        }
        if (imgName) break;
    }

    if (imgName) {
        NSArray *exts = @[@"png", @"tiff", @"jpg", @"jpeg", @"icns", @"tif",
                          [imgName pathExtension]];
        NSArray *locations = @[dir, [dir stringByAppendingPathComponent:@"Resources"]];
        NSString *stem = [imgName stringByDeletingPathExtension];

        for (NSString *location in locations) {
            for (NSString *ext in exts) {
                NSString *path = [[location stringByAppendingPathComponent:stem]
                    stringByAppendingPathExtension:ext];
                if ([[NSFileManager defaultManager] fileExistsAtPath:path]) {
                    NSLog(@"icon: found at %@", path);
                    return [[NSImage alloc] initWithContentsOfFile:path];
                }
                NSLog(@"icon: not at %@", path);
            }
            NSString *exactPath = [location stringByAppendingPathComponent:imgName];
            if ([[NSFileManager defaultManager] fileExistsAtPath:exactPath]) {
                NSLog(@"icon: found at %@", exactPath);
                return [[NSImage alloc] initWithContentsOfFile:exactPath];
            }
            NSLog(@"icon: not at %@", exactPath);
        }

        // Try RESOURCE_FILES entries matching imgName
        for (NSString *line in joinedLines) {
            NSString *trimmed = [line stringByTrimmingCharactersInSet:
                [NSCharacterSet whitespaceCharacterSet]];
            if (![trimmed hasPrefix:@"RESOURCE_FILES"] &&
                (target && ![trimmed hasPrefix:[NSString stringWithFormat:@"%@_RESOURCE_FILES", target]])) continue;
            NSString *val = [self parseVariableValue:trimmed];
            if ([val length] == 0) continue;
            NSArray *parts = [val componentsSeparatedByCharactersInSet:
                [NSCharacterSet whitespaceCharacterSet]];
            for (NSString *part in parts) {
                if ([part length] == 0 || [part isEqualToString:@"\\"]) continue;
                if ([[part lastPathComponent] isEqualToString:imgName]) {
                    NSString *fullPath = [dir stringByAppendingPathComponent:part];
                    fullPath = [fullPath stringByStandardizingPath];
                    if ([[NSFileManager defaultManager] fileExistsAtPath:fullPath]) {
                        NSLog(@"icon: found via RESOURCE_FILES at %@", fullPath);
                        return [[NSImage alloc] initWithContentsOfFile:fullPath];
                    }
                    NSLog(@"icon: RESOURCE_FILES entry %@ not found at %@", part, fullPath);
                }
            }
        }
    }

    // Step 2: scan RESOURCE_FILES for icon-like filenames
    for (NSString *line in joinedLines) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceCharacterSet]];
        if (![trimmed hasPrefix:@"RESOURCE_FILES"] &&
            (target && ![trimmed hasPrefix:[NSString stringWithFormat:@"%@_RESOURCE_FILES", target]])) continue;
        NSString *val = [self parseVariableValue:trimmed];
        if ([val length] == 0) continue;
        NSArray *parts = [val componentsSeparatedByCharactersInSet:
            [NSCharacterSet whitespaceCharacterSet]];
        for (NSString *part in parts) {
            if ([part length] == 0 || [part isEqualToString:@"\\"]) continue;
            NSString *fn = [part lastPathComponent];
            NSString *fnLower = [fn lowercaseString];
            if ([fnLower hasPrefix:@"appicon"] || [fnLower hasPrefix:@"icon"] ||
                [fnLower hasPrefix:@"icon_"]) {
                NSString *fullPath = [dir stringByAppendingPathComponent:part];
                fullPath = [fullPath stringByStandardizingPath];
                if ([[NSFileManager defaultManager] fileExistsAtPath:fullPath]) {
                    NSLog(@"icon: found icon-like resource at %@", fullPath);
                    return [[NSImage alloc] initWithContentsOfFile:fullPath];
                }
            }
        }
    }

    // Step 3: look for pre-built .app bundles in source tree
    NSArray *subDirs = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL];
    for (NSString *sub in subDirs) {
        if ([[sub pathExtension] isEqualToString:@"app"]) {
            NSString *appBundle = [dir stringByAppendingPathComponent:sub];
            NSImage *icon = [[NSWorkspace sharedWorkspace] iconForFile:appBundle];
            if (icon) {
                NSLog(@"icon: from pre-built .app %@", appBundle);
                return icon;
            }
        }
    }

    // Step 4: look for .app bundles in SUBPROJECTS directories
    for (NSString *line in joinedLines) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceCharacterSet]];
        if ([trimmed hasPrefix:@"SUBPROJECTS"]) {
            NSString *val = [self parseVariableValue:trimmed];
            if ([val length] == 0) continue;
            NSArray *subs = [val componentsSeparatedByCharactersInSet:
                [NSCharacterSet whitespaceCharacterSet]];
            for (NSString *sub in subs) {
                if ([sub length] == 0 || [sub isEqualToString:@"\\"]) continue;
                NSString *subDir = [dir stringByAppendingPathComponent:sub];
                NSArray *subContents = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:subDir error:NULL];
                for (NSString *item in subContents) {
                    if ([[item pathExtension] isEqualToString:@"app"]) {
                        NSString *appBundle = [subDir stringByAppendingPathComponent:item];
                        NSImage *icon = [[NSWorkspace sharedWorkspace] iconForFile:appBundle];
                        if (icon) {
                            NSLog(@"icon: from SUBPROJECTS .app %@", appBundle);
                            return icon;
                        }
                    }
                }
            }
        }
    }

    // Step 5: try pre-built .app bundle matching target name
    if (target) {
        NSString *appBundle = [[dir stringByAppendingPathComponent:target]
            stringByAppendingPathExtension:@"app"];
        if ([[NSFileManager defaultManager] fileExistsAtPath:appBundle]) {
            NSImage *icon = [[NSWorkspace sharedWorkspace] iconForFile:appBundle];
            if (icon) {
                NSLog(@"icon: from pre-built .app %@", appBundle);
                return icon;
            }
        }
    }

    NSLog(@"icon: not found");
    return nil;
}

#pragma mark - Helpers

- (NSString *)productNameFromMakefile
{
    return [self productNameFromMakefile:makefilePath];
}

- (NSString *)productNameFromMakefile:(NSString *)path
{
    return [self productNameFromMakefile:path depth:0];
}

- (NSString *)productNameFromMakefile:(NSString *)path depth:(NSInteger)depth
{
    NSString *content = [NSString stringWithContentsOfFile:path
                                                  encoding:NSUTF8StringEncoding
                                                     error:NULL];
    if (!content) return nil;

    // Join backslash continuations so multi-line SUBPROJECTS / file lists
    // appear on a single logical line.
    NSMutableString *joined = [NSMutableString stringWithString:content];
    [joined replaceOccurrencesOfString:@"\\\n"
                            withString:@" "
                               options:0
                                 range:NSMakeRange(0, [joined length])];
    NSArray *lines = [joined componentsSeparatedByString:@"\n"];

    NSMutableArray *subprojects = [NSMutableArray array];
    for (NSString *line in lines) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceCharacterSet]];
        if ([trimmed hasPrefix:@"APP_NAME"] || [trimmed hasPrefix:@"BUNDLE_NAME"] ||
            [trimmed hasPrefix:@"TOOL_NAME"]) {
            NSString *name = [self parseVariableValue:trimmed];
            if ([name length] > 0) return name;
        } else if ([trimmed hasPrefix:@"SUBPROJECTS"] && depth < 3) {
            NSString *vals = [self parseVariableValue:trimmed];
            if ([vals length] > 0) {
                [subprojects addObjectsFromArray:[vals componentsSeparatedByString:@" "]];
            }
        }
    }

    // Aggregate makefiles (SUBPROJECTS, no direct product): descend into each
    // subproject's GNUmakefile until an app/tool/bundle name is found.
    if (depth < 3) {
        NSString *dir = [path stringByDeletingLastPathComponent];
        for (NSString *sub in subprojects) {
            if ([sub length] == 0) continue;
            NSString *subMakefile = [[dir stringByAppendingPathComponent:sub]
                stringByAppendingPathComponent:@"GNUmakefile"];
            if (![[NSFileManager defaultManager] fileExistsAtPath:subMakefile]) continue;
            NSString *name = [self productNameFromMakefile:subMakefile depth:depth + 1];
            if (name) return name;
        }
    }

    return nil;
}

- (NSInteger)countSourceFilesInMakefile:(NSString *)path
                                  target:(NSString *)target
                                   depth:(NSInteger)depth
{
    if (depth > 3) return 0;
    NSString *content = [NSString stringWithContentsOfFile:path
                                                  encoding:NSUTF8StringEncoding
                                                     error:NULL];
    if (!content) return 0;

    // Join backslash continuation lines
    NSMutableString *joined = [NSMutableString stringWithString:content];
    [joined replaceOccurrencesOfString:@"\\\n"
                            withString:@" "
                               options:0
                                 range:NSMakeRange(0, [joined length])];

    NSInteger count = 0;
    NSString *dir = [path stringByDeletingLastPathComponent];
    NSArray *varNames = @[
        @"OBJC_FILES", @"OBJCXX_FILES", @"C_FILES", @"CC_FILES",
        @"CPP_FILES", @"CXX_FILES", @"OBJCPP_FILES"
    ];
    NSArray *lines = [joined componentsSeparatedByString:@"\n"];

    for (NSString *line in lines) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceCharacterSet]];

        // Variable name on the left-hand side of an assignment, if any.
        NSString *varName = nil;
        NSRange eqRange = [trimmed rangeOfString:@"="];
        if (eqRange.location != NSNotFound) {
            varName = [trimmed substringToIndex:eqRange.location];
            varName = [varName stringByTrimmingCharactersInSet:
                [NSCharacterSet whitespaceCharacterSet]];
            // Strip assignment modifiers such as ':' (:=) and '+' (+=).
            NSCharacterSet *modifiers = [NSCharacterSet characterSetWithCharactersInString:@":+"];
            while ([varName length] > 0 &&
                   [modifiers characterIsMember:
                       [varName characterAtIndex:[varName length] - 1]]) {
                varName = [varName substringToIndex:[varName length] - 1];
            }
            varName = [varName stringByTrimmingCharactersInSet:
                [NSCharacterSet whitespaceCharacterSet]];
        }

        if ([varName length] > 0) {
            // Count source file variables.  Match the bare name (OBJC_FILES),
            // the target-prefixed form (TheUnarchiver_OBJC_FILES), or any
            // _OBJC_FILES-style variable: gnustep-make compiles all of them
            // (LIBRARY_OBJC_FILES and the tool lists from Makefile.common,
            // per-target SUBPROJECTS, etc.), so counting only the bare or
            // target-prefixed form under-counts badly for library projects.
            for (NSString *var in varNames) {
                NSString *prefixed = target ? [NSString stringWithFormat:@"%@_%@", target, var] : nil;
                if ([varName isEqualToString:var]
                    || (prefixed && [varName isEqualToString:prefixed])
                    || [varName hasSuffix:[@"_" stringByAppendingString:var]]) {
                    NSString *value = [self parseVariableValue:trimmed];
                    if ([value length] > 0) {
                        NSArray *parts = [value componentsSeparatedByCharactersInSet:
                            [NSCharacterSet whitespaceCharacterSet]];
                        for (NSString *part in parts) {
                            if ([part length] > 0 && ![part isEqualToString:@"\\"]) {
                                count++;
                            }
                        }
                    }
                    break;
                }
            }
        }

        // Recurse into local includes (skip system includes with $()
        if ([trimmed hasPrefix:@"include "]) {
            NSString *incPath = [[trimmed substringFromIndex:8]
                stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if ([incPath hasPrefix:@"$("]) continue;
            if (![incPath isAbsolutePath]) {
                incPath = [dir stringByAppendingPathComponent:incPath];
            }
            incPath = [incPath stringByStandardizingPath];
            if ([[NSFileManager defaultManager] fileExistsAtPath:incPath]) {
                count += [self countSourceFilesInMakefile:incPath
                                                   target:target
                                                    depth:depth + 1];
            }
        }

        // Recurse into SUBPROJECTS, including the per-target xxx_SUBPROJECTS
        // form (e.g. TheUnarchiver_SUBPROJECTS) used by many apps.
        if ([varName isEqualToString:@"SUBPROJECTS"]
            || (varName && [varName hasSuffix:@"_SUBPROJECTS"])) {
            NSString *val = [self parseVariableValue:trimmed];
            if ([val length] > 0) {
                NSArray *subs = [val componentsSeparatedByCharactersInSet:
                    [NSCharacterSet whitespaceCharacterSet]];
                for (NSString *sub in subs) {
                    if ([sub length] == 0 || [sub isEqualToString:@"\\"]) continue;
                    NSString *subMf = [[dir stringByAppendingPathComponent:sub]
                        stringByAppendingPathComponent:@"GNUmakefile"];
                    subMf = [subMf stringByStandardizingPath];
                    if ([[NSFileManager defaultManager] fileExistsAtPath:subMf]) {
                        NSString *subTarget = [self productNameFromMakefile:subMf];
                        count += [self countSourceFilesInMakefile:subMf
                                                           target:subTarget
                                                            depth:depth + 1];
                    }
                }
            }
        }
    }

    return count;
}

- (NSInteger)totalEstimatedFiles
{
    NSInteger total = 0;
    for (NSNumber *n in _projectFileCounts) {
        total += [n integerValue];
    }
    return total;
}

/* Advance the progress bar by the given number of just-compiled files.
   The bar runs from 0 to totalEstimatedFiles (the sum of all project
   segments).  If the static estimate is exhausted while a build task is
   still running - which happens whenever the estimate under-counts, e.g.
   for makefiles that use $(VAR) indirection - a determinate bar would sit
   at 100% until the build ends.  In that case fall back to an indeterminate
   bar; buildFinished sets it to 100% when the build actually completes. */
- (void)updateProgressForCompiledFiles:(NSInteger)compiled taskRunning:(BOOL)running
{
    if (!_row) return;
    if ([_projectFileCounts count] == 0 || compiled <= 0) return;

    NSInteger curTotal = [_projectFileCounts[_currentProjectIndex] integerValue];
    NSInteger curCompiled = [_projectCompiledCounts[_currentProjectIndex] integerValue] + compiled;
    if (curCompiled > curTotal) curCompiled = curTotal;
    _projectCompiledCounts[_currentProjectIndex] = @(curCompiled);

    NSInteger totalCompiled = 0;
    for (NSNumber *n in _projectCompiledCounts) {
        totalCompiled += [n integerValue];
    }
    NSInteger totalEstimate = [self totalEstimatedFiles];

    if (totalEstimate <= 0 || (running && totalCompiled >= totalEstimate)) {
        [_row setIndeterminate:YES];
        [_row setStatus:[NSString stringWithFormat:NSLocalizedString(@"%ld files", @"Files compiled, total unknown"),
                                                   (long)totalCompiled]];
        return;
    }
    [_estimate setTotal:totalEstimate];
    [_estimate setDone:totalCompiled atTime:[NSDate timeIntervalSinceReferenceDate]];
    [_row setMaxValue:totalEstimate];
    [_row setDoubleValue:totalCompiled];
    [_row setStatus:[BWProgressEstimate descriptionOfFiles:totalCompiled
                                                   ofTotal:totalEstimate
                                          secondsRemaining:[_estimate secondsRemaining]]];
}

/* Compiling starts, of the main project or of a library it bundles: the
   bar runs over every file the build is known to compile so far, and the
   time left is measured from the first project's start, not from the
   configure and download steps before it. */
- (void)startFileCountOfTotal:(NSInteger)totalEstimate
{
    if (totalEstimate <= 0) {
        // Could not estimate the number of source files; fall back to an
        // indeterminate bar for the whole build.
        [_row setIndeterminate:YES];
        return;
    }
    [_row setMaxValue:totalEstimate];
    NSInteger compiledSoFar = 0;
    for (NSNumber *n in _projectCompiledCounts) {
        compiledSoFar += [n integerValue];
    }
    if (compiledSoFar == 0) {
        // A bar at 0% says nothing while the first file still takes a
        // while to compile (or to be reported); it turns determinate when
        // updateProgressForCompiledFiles:taskRunning: sets the first value.
        [_row setIndeterminate:YES];
    }
    if (_estimate == nil) {
        _estimate = [[BWProgressEstimate alloc] initWithTotal:totalEstimate
                                                    startTime:[NSDate timeIntervalSinceReferenceDate]];
    } else {
        [_estimate setTotal:totalEstimate];
    }
}

- (NSString *)productExtensionFromMakefile
{
    NSString *content = [NSString stringWithContentsOfFile:makefilePath
                                                  encoding:NSUTF8StringEncoding
                                                     error:NULL];
    if (!content) return nil;

    NSArray *lines = [content componentsSeparatedByString:@"\n"];
    BOOL hasBundleName = NO;
    NSString *ext = nil;

    for (NSString *line in lines) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceCharacterSet]];
        if ([trimmed hasPrefix:@"BUNDLE_NAME"]) {
            hasBundleName = YES;
        } else if ([trimmed hasPrefix:@"BUNDLE_EXTENSION"]) {
            ext = [self parseVariableValue:trimmed];
        } else if ([trimmed hasPrefix:@"APP_NAME"]) {
            return @"app";
        } else if ([trimmed hasPrefix:@"TOOL_NAME"]) {
            return @"tool";
        }
    }

    if (hasBundleName) {
        if ([ext length] > 0) {
            // Strip leading dot if present
            if ([ext hasPrefix:@"."]) {
                ext = [ext substringFromIndex:1];
            }
            return ext;
        }
        return @"bundle";
    }

    return @"app";
}

- (NSArray *)scanMissingHeadersList:(NSArray *)lines
{
    NSMutableArray *missing = [NSMutableArray array];
    for (NSString *line in lines) {
        NSScanner *scanner = [NSScanner scannerWithString:line];
        NSString *header;
        if ([scanner scanUpToString:@"fatal error: '" intoString:NULL]) {
            if ([scanner scanString:@"fatal error: '" intoString:NULL]) {
                if ([scanner scanUpToString:@"' file not found" intoString:&header]) {
                    if ([header length] > 0 && ![missing containsObject:header]) {
                        [missing addObject:header];
                    }
                }
            }
        }
    }
    return missing;
}

- (NSString *)scanMissingHeaders:(NSArray *)lines
{
    NSArray *missing = [self scanMissingHeadersList:lines];
    if ([missing count] > 0) {
        return [self formatMissingItems:@"header" items:missing];
    }
    return nil;
}

- (NSString *)scanMissingLibraries:(NSArray *)lines
{
    NSMutableArray *missing = [NSMutableArray array];
    for (NSString *line in lines) {
        // GNU ld: /bin/ld: cannot find -lmpv: No such file or directory
        // Apple ld: ld: library not found for -lmpv
        NSScanner *scanner = [NSScanner scannerWithString:line];
        NSString *lib;
        [scanner scanUpToString:@"cannot find -l" intoString:NULL];
        if ([scanner scanString:@"cannot find -l" intoString:NULL]) {
            NSCharacterSet *stop = [NSCharacterSet characterSetWithCharactersInString:@": \t"];
            if ([scanner scanUpToCharactersFromSet:stop intoString:&lib]) {
                if ([lib length] > 0) {
                    [missing addObject:lib];
                }
            }
        } else {
            scanner = [NSScanner scannerWithString:line];
            [scanner scanUpToString:@"library not found for -l" intoString:NULL];
            if ([scanner scanString:@"library not found for -l" intoString:NULL]) {
                NSCharacterSet *stop = [NSCharacterSet characterSetWithCharactersInString:@": \t"];
                if ([scanner scanUpToCharactersFromSet:stop intoString:&lib]) {
                    if ([lib length] > 0) {
                        [missing addObject:lib];
                    }
                }
            }
        }
    }
    if ([missing count] > 0) {
        return [self formatMissingItems:@"library" items:missing];
    }
    return nil;
}

- (NSArray *)blacklist
{
    if (!_blacklist) {
        NSString *path = [[NSBundle mainBundle] pathForResource:@"Blacklist" ofType:@"plist"];
        NSArray *loaded = path ? [NSArray arrayWithContentsOfFile:path] : nil;
        _blacklist = loaded ?: @[];
    }
    return _blacklist;
}

- (BOOL)isItemBlacklisted:(NSString *)item
{
    NSString *stem = [[item lowercaseString] stringByDeletingPathExtension];
    for (NSString *blacklisted in self.blacklist) {
        NSString *b = [blacklisted lowercaseString];
        if ([stem isEqualToString:b]) return YES;
        if ([stem hasPrefix:b]) return YES;
    }
    return NO;
}

- (NSString *)formatMissingItems:(NSString *)kind items:(NSArray *)items
{
    NSMutableArray *allowed = [NSMutableArray array];
    NSMutableArray *blocked = [NSMutableArray array];
    for (NSString *item in items) {
        if ([self isItemBlacklisted:item]) {
            [blocked addObject:item];
        } else {
            [allowed addObject:item];
        }
    }

    NSMutableString *friendly = [NSMutableString string];

    if ([blocked count] > 0) {
        [friendly appendString:NSLocalizedString(@"The build failed because it requires an unsupported technology:\n\n", @"Error: unsupported technology")];
        for (NSString *item in blocked) {
            [friendly appendFormat:@"  • %@\n", item];
        }
    }

    if ([allowed count] > 0) {
        if ([blocked count] > 0) {
            [friendly appendString:NSLocalizedString(@"\nAdditionally, a required package is missing:\n\n", @"Error: also missing package")];
        } else {
            [friendly appendFormat:NSLocalizedString(@"The build failed because a required %@ is missing:\n\n", @"Error: missing item of kind"), kind];
        }
        for (NSString *item in allowed) {
            [friendly appendFormat:@"  • %@\n", item];
        }
    }

    if ([allowed count] > 0) {
        [friendly appendString:NSLocalizedString(@"\nAfter installing the corresponding development package, try building again.", @"Hint: install dev package")];
    } else if ([blocked count] > 0) {
        [friendly appendString:NSLocalizedString(@"\nPlease consider an alternative, as this technology is not planned to be supported on this system.", @"Hint: use alternative")];
    }
    return friendly;
}

- (NSString *)formatErrorOutput:(NSString *)output
{
    NSArray *lines = [output componentsSeparatedByString:@"\n"];

    NSString *headerMsg = [self scanMissingHeaders:lines];
    if (headerMsg) return headerMsg;

    NSString *libMsg = [self scanMissingLibraries:lines];
    if (libMsg) return libMsg;

    NSArray *reason = [GWBuildFailure reasonLinesInOutput:output];
    if ([reason count] > 0) {
        return [reason componentsJoinedByString:@"\n"];
    }

    NSMutableArray *cleanLines = [NSMutableArray array];
    for (NSString *line in lines) {
        if ([line length] > 0) {
            [cleanLines addObject:line];
        }
    }

    NSUInteger totalLines = [cleanLines count];
    if (totalLines == 0) {
        return NSLocalizedString(@"No output captured", @"Error: no build output");
    }

    NSMutableString *formattedOutput = [NSMutableString string];

    NSUInteger firstCount = MIN(5, totalLines);
    for (NSUInteger i = 0; i < firstCount; i++) {
        [formattedOutput appendFormat:@"%@\n", [cleanLines objectAtIndex:i]];
    }

    if (totalLines > 5) {
        [formattedOutput appendString:@"...\n"];

        NSUInteger lastCount = MIN(25, totalLines - 5);
        NSUInteger startIndex = totalLines - lastCount;
        for (NSUInteger i = startIndex; i < totalLines; i++) {
            [formattedOutput appendFormat:@"%@\n", [cleanLines objectAtIndex:i]];
        }
    }

    return formattedOutput;
}

- (BOOL)offerPackageInstallForMissingHeaders
{
    // Console builds run through main.m and never reach this dialog; the
    // preflight already prompts there before building.
    if (!_window || _headerInstallOffered) return NO;

    NSArray *lines = [self.buildOutput componentsSeparatedByString:@"\n"];
    NSArray *missing = [self scanMissingHeadersList:lines];
    if ([missing count] == 0) return NO;

    GWHeaderDatabase *db = [GWHeaderDatabase sharedDatabase];
    if (!db || ![db isOpen]) return NO;
    NSString *distro = [db databaseDistroForCurrentOS];
    if (!distro) return NO;

    NSMutableArray *packages = [NSMutableArray array];
    for (NSString *header in missing) {
        // If the header already exists on the system, the compiler's failure
        // is a project-side build-system problem (e.g. a dead -config tool),
        // so reinstalling a package would not help. Only offer packages that
        // provide a header genuinely absent from disk.
        if ([db isHeaderInstalled:header distro:distro]) continue;
        NSError *error = nil;
        NSString *pkg = [db packageForHeader:header distro:distro error:&error];
        if (pkg && ![packages containsObject:pkg]) {
            [packages addObject:pkg];
        }
    }
    if ([packages count] == 0) return NO;

    _headerInstallOffered = YES;

    NSString *list = [packages componentsJoinedByString:@"\n"];
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:NSLocalizedString(@"Install missing packages and rebuild?", @"Alert title: install missing packages and rebuild")];
    [alert setInformativeText:[NSString stringWithFormat:
        NSLocalizedString(@"The build needs headers from these packages:\n\n%@\n\nInstall them now and try building again?", @"Alert message: install packages to fix build"), list]];
    [alert addButtonWithTitle:NSLocalizedString(@"Install and Rebuild", @"Button: install packages and rebuild")];
    [alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"Cancel button")];
    NSImage *icon = [self productIcon] ?: [NSApp applicationIconImage];
    if (icon) [alert setIcon:icon];

    if ([alert runModal] != NSAlertFirstButtonReturn) return NO;

    NSError *error = nil;
    BOOL ok = [[GWPackageManager sharedManager] installPackages:packages
                                                 localFilePaths:@[]
                                                       progress:nil
                                                          error:&error];
    if (!ok) {
        NSLog(@"offerPackageInstallForMissingHeaders: install failed: %@", [error localizedDescription]);
        return NO;
    }

    [self startBuild];
    return YES;
}

- (NSString *)parseVariableValue:(NSString *)line
{
    NSScanner *scanner = [NSScanner scannerWithString:line];
    [scanner scanUpToString:@"=" intoString:NULL];
    [scanner scanString:@"=" intoString:NULL];
    NSString *value = nil;
    [scanner scanUpToString:@"\n" intoString:&value];
    return [value stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceCharacterSet]];
}

- (void)cleanupTempDir
{
    if (_snapshotDir) {
        [[NSFileManager defaultManager] removeItemAtPath:_snapshotDir error:NULL];
        [_snapshotDir release];
        _snapshotDir = nil;
    }
    if (_objDir) {
        [[NSFileManager defaultManager] removeItemAtPath:_objDir error:NULL];
        _objDir = nil;
    }
}

- (void)cleanupCatalogBuildDir
{
    if (self.buildDir) {
        [[NSFileManager defaultManager] removeItemAtPath:self.buildDir error:NULL];
        self.buildDir = nil;
    }
}

/* Runs on the main thread after the launched app has started (see the
   install-and-launch path): finish cleanup and exit.  Split out so the
   potentially blocking NSWorkspace launch can run on a background thread. */
- (void)finishLaunchAndExit:(id)launchResult
{
    /* launchResult wraps launchApplication:'s BOOL; nil means no launch was
       attempted.  The launch outcome is what decides the green/red label. */
    BOOL launched = launchResult ? [launchResult boolValue] : NO;
    [self labelProjectForResult:(launched ? GWBuildResultLaunched : GWBuildResultFailed)];
    if (!self.keepBuildDir) {
        [self cleanupCatalogBuildDir];
    }
    [self cleanupTempDir];
    [self quitCleanly];
}

/* Marks the folder of the built GNUmakefile by the result. A label that
 * cannot be set never gets in the way of the build. */
- (void)labelProjectForResult:(GWBuildResult)result
{
    NSString *folder = [makefilePath stringByDeletingLastPathComponent];
    if ([folder length] == 0) return;

    NSString *error = nil;
    if (![GWProjectLabel labelFolder:folder forResult:result error:&error]) {
        NSLog(@"The label of %@ was not set: %@", folder, error);
    }
}

- (NSDictionary *)gnustepInfo
{
    if (!_gnustepInfo) {
        NSString *path = [[NSBundle mainBundle] pathForResource:@"GNUstep.info" ofType:@"plist"];
        if (path) {
            _gnustepInfo = [NSDictionary dictionaryWithContentsOfFile:path];
        }
        if (!_gnustepInfo) {
            _gnustepInfo = @{};
        }
    }
    return _gnustepInfo;
}

- (NSString *)repoForMissingHeader:(NSString *)header
{
    // Extract the first path component (e.g., "WebServices" from "WebServices/GWSService.h")
    // or first two for paths like "gnustep/gui/XXX.h"
    NSString *first = header;
    NSString *firstTwo = nil;
    NSRange slash = [header rangeOfString:@"/"];
    if (slash.location != NSNotFound) {
        first = [header substringToIndex:slash.location];
        NSRange secondSlash = [header rangeOfString:@"/"
                                            options:0
                                              range:NSMakeRange(slash.location + 1, [header length] - slash.location - 1)];
        if (secondSlash.location != NSNotFound) {
            firstTwo = [header substringToIndex:secondSlash.location];
        }
    }

    // Look for a repo whose headers array contains first or firstTwo
    for (NSString *repo in [self gnustepInfo]) {
        NSDictionary *info = [[self gnustepInfo] objectForKey:repo];
        NSArray *headers = [info objectForKey:@"headers"];
        if ([headers containsObject:first] || (firstTwo && [headers containsObject:firstTwo])) {
            // Offer it only if no domain has it installed yet
            if (![self isHeaderPrefixInstalled:first]) {
                return repo;
            }
        }
    }
    return nil;
}

// Appends a line to the build transcript shown in the log window.
- (void)appendBuildOutputLine:(NSString *)line
{
    NSString *text = [line stringByAppendingString:@"\n"];
    [self.buildOutput appendString:text];
    onMain(^{ [_logController appendLog:text]; });
}

// Scans the project sources for system headers and installs the packages
// that provide the missing ones, with the user's consent.  Returns NO when
// the build must not continue (user cancelled, or an install failed).
- (BOOL)runPackagePreflightInDirectory:(NSString *)directory
{
    self.preflightInstalledPackages = NO;

    // Scan only the directory that is actually built (the makefile's
    // directory).  For catalog entries that point at a subproject inside a
    // larger repository (e.g. gnustep/gap's user-apps/InnerSpace), walking up
    // to the repo root would scan every other app in the checkout and report
    // their optional/foreign backends (CoreAudio, Qt, WebKit, berkelium, ...)
    // as missing headers, even though those files are never compiled for the
    // subproject being built.  The subproject directory is the correct scope.
    // For single-project repos the makefile sits at the root, so this is
    // identical to scanning the whole checkout.
    NSString *scanRoot = directory;
    if (!scanRoot)
        scanRoot = [self findRepoRootFromMakefileDir:directory
                                             buildDir:self.buildDir];

    GWBuildPreflight *preflight = [[GWBuildPreflight alloc]
        initWithSourceRoot:scanRoot makefilePath:makefilePath];
    [preflight setConsoleMode:(self.consoleMode || getenv("DISPLAY") == NULL)];
    [preflight setBlacklist:self.blacklist];
    // Same icon the progress window shows for this project, so the consent
    // dialog and the progress window display the product being built.
    onMain(^{ [preflight setIconImage:[self productIcon]]; });

    __block NSError *preflightError = nil;

    GWPreflightDecision decision = [preflight runWithProgress:^(float progress, NSString *message) {
        if (progress < 1.0) {
            [self appendBuildOutputLine:[NSString stringWithFormat:
                @"[preflight %3.0f%%] %@", progress * 100.0, message]];
        }
    } output:^(NSString *line) {
        [self appendBuildOutputLine:line];
    } error:&preflightError];

    if (decision == GWPreflightDecisionProceed) {
        self.preflightInstalledPackages = [preflight installedPackages];
        if ([[preflight pendingPackages] count] > 0) {
            [self appendBuildOutputLine:[NSString stringWithFormat:
                @"Preflight: installed: %@",
                [[preflight pendingPackages] componentsJoinedByString:@", "]]];
        }
        if ([[preflight unresolvedHeaders] count] > 0) {
            [self appendBuildOutputLine:[NSString stringWithFormat:
                @"Preflight: headers not in database (ignored): %@",
                [[preflight unresolvedHeaders] componentsJoinedByString:@", "]]];
        }
        return YES;
    }

    NSString *detail = [preflightError localizedDescription] ?: @"Preflight cancelled.";
    [self appendBuildOutputLine:[NSString stringWithFormat:@"Preflight aborted: %@", detail]];
    onMain(^{
        if (_row) {
            [_row setStatus:NSLocalizedString(@"Preflight failed; build aborted",
                                                           @"Status: preflight aborted build")];
        }
        [_row setIndeterminate:NO];

        // Surface the reason to the user instead of crashing mid-build.  The
        // message already names the missing header(s) so they know what to install.
        if (_window && preflightError) {
            NSAlert *alert = [[NSAlert alloc] init];
            [alert setMessageText:NSLocalizedString(@"Build cannot start",
                                                    @"Alert title: preflight abort")];
            [alert setInformativeText:detail];
            [alert setAlertStyle:NSWarningAlertStyle];
            [alert addButtonWithTitle:NSLocalizedString(@"OK", @"OK button")];
            [alert runModal];
        }
        /* A build that cannot start is finished like any other: left open, the
           window would only offer Cancel, and a caller waiting for Build to exit
           (AppGarden's Get) would wait for good. */
        if (self.consoleMode) {
            exit(1);
        }
        [self quitCleanly];
    });
    return NO;
}

- (void)resolveDependenciesBeforeBuildInDirectory:(NSString *)dir
{
    if (!makefilePath) return;
    if (_dependencyResolved) return;

    NSString *mfContent = [NSString stringWithContentsOfFile:makefilePath
                                                   encoding:NSUTF8StringEncoding
                                                      error:NULL];
    if (!mfContent) return;

    // Build reverse map: header prefix → repo name
    NSMutableDictionary *headerToRepo = [NSMutableDictionary dictionary];
    for (NSString *repo in [self gnustepInfo]) {
        NSDictionary *info = [[self gnustepInfo] objectForKey:repo];
        for (NSString *hdr in [info objectForKey:@"headers"]) {
            [headerToRepo setObject:repo forKey:hdr];
        }
    }

    NSMutableSet *neededRepos = [NSMutableSet set];

    // Scan ADDITIONAL_*_LIBS and LIBRARIES_DEPEND_UPON for -l<name> references
    NSString *target = [self productNameFromMakefile:makefilePath];
    NSMutableString *joined = [NSMutableString stringWithString:mfContent];
    [joined replaceOccurrencesOfString:@"\\\n"
                            withString:@" "
                               options:0
                                 range:NSMakeRange(0, [joined length])];
    NSArray *lines = [joined componentsSeparatedByString:@"\n"];
    for (NSString *line in lines) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceCharacterSet]];
        if ([trimmed hasPrefix:@"ADDITIONAL_GUI_LIBS"] ||
            [trimmed hasPrefix:@"ADDITIONAL_OBJC_LIBS"] ||
            [trimmed hasPrefix:@"ADDITIONAL_TOOL_LIBS"] ||
            [trimmed hasPrefix:@"LIBRARIES_DEPEND_UPON"] ||
            [trimmed hasPrefix:[NSString stringWithFormat:@"%@_LIBRARIES_DEPEND_UPON", target]]) {
            NSString *val = [self parseVariableValue:trimmed];
            if ([val length] == 0) continue;
            NSArray *parts = [val componentsSeparatedByCharactersInSet:
                [NSCharacterSet whitespaceCharacterSet]];
            for (NSString *part in parts) {
                if ([part hasPrefix:@"-l"]) {
                    NSString *libName = [part substringFromIndex:2];
                    NSString *repo = [headerToRepo objectForKey:libName];
                    if (repo) {
                        [neededRepos addObject:repo];
                    }
                }
            }
        }
    }

    // Also scan OBJC_FILES for #import "X/..." patterns
    NSArray *srcVars = @[@"OBJC_FILES", @"OBJCXX_FILES", @"C_FILES", @"CC_FILES",
                          @"CPP_FILES", @"CXX_FILES", @"OBJCPP_FILES"];
    NSMutableArray *sourceFiles = [NSMutableArray array];
    for (NSString *line in lines) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceCharacterSet]];
        for (NSString *var in srcVars) {
            NSString *prefixed = target ? [NSString stringWithFormat:@"%@_%@", target, var] : nil;
            if ((prefixed && [trimmed hasPrefix:prefixed]) || [trimmed hasPrefix:var]) {
                NSString *val = [self parseVariableValue:trimmed];
                if ([val length] == 0) continue;
                NSArray *parts = [val componentsSeparatedByCharactersInSet:
                    [NSCharacterSet whitespaceCharacterSet]];
                for (NSString *part in parts) {
                    if ([part length] > 0 && ![part isEqualToString:@"\\"]) {
                        [sourceFiles addObject:part];
                    }
                }
            }
        }
    }
    for (NSString *src in sourceFiles) {
        NSString *srcPath = [dir stringByAppendingPathComponent:src];
        NSString *srcContent = [NSString stringWithContentsOfFile:srcPath
                                                         encoding:NSUTF8StringEncoding
                                                            error:NULL];
        if (!srcContent) continue;
        NSScanner *sc = [NSScanner scannerWithString:srcContent];
        while (![sc isAtEnd]) {
            NSString *import;
            if ([sc scanUpToString:@"#import \"" intoString:NULL]) {
                if ([sc scanString:@"#import \"" intoString:NULL]) {
                    if ([sc scanUpToString:@"\"" intoString:&import]) {
                        NSRange slash = [import rangeOfString:@"/"];
                        if (slash.location != NSNotFound) {
                            NSString *prefix = [import substringToIndex:slash.location];
                            NSString *repo = [headerToRepo objectForKey:prefix];
                            if (repo) [neededRepos addObject:repo];
                        }
                    }
                }
            } else {
                // Also check @import X
                if ([sc scanUpToString:@"#import <" intoString:NULL]) {
                    if ([sc scanString:@"#import <" intoString:NULL]) {
                        if ([sc scanUpToString:@">" intoString:&import]) {
                            NSRange slash = [import rangeOfString:@"/"];
                            if (slash.location != NSNotFound) {
                                NSString *prefix = [import substringToIndex:slash.location];
                                NSString *repo = [headerToRepo objectForKey:prefix];
                                if (repo) [neededRepos addObject:repo];
                            }
                        }
                    }
                }
            }
            // Break if no progress to avoid infinite loop
            if ([sc scanLocation] == 0) break;
        }
    }

    // Check each needed repo: if not installed, download & build
    NSMutableSet *visiting = [NSMutableSet set];
    for (NSString *repo in neededRepos) {
        [self provideGNUstepRepo:repo dir:dir visiting:visiting];
    }
}

/* The Headers folders of all GNUstep domains (user, local, network and
   system), as gnustep-config names them for this installation, plus
   /System/Library/Headers.  A library installed into any of them is
   found by the compiler, so it does not have to be built again. */
- (NSArray *)domainHeaderDirectories
{
    static NSArray *dirs = nil;
    if (dirs) return dirs;

    NSMutableArray *found = [NSMutableArray array];
    NSString *config = BWToolPath(@"gnustep-config");
    if (!config && [[NSFileManager defaultManager]
            isExecutableFileAtPath:@"/System/Library/Tools/gnustep-config"]) {
        config = @"/System/Library/Tools/gnustep-config";
    }
    if (config) {
        for (NSString *domain in @[@"USER", @"LOCAL", @"NETWORK", @"SYSTEM"]) {
            NSTask *task = [[NSTask alloc] init];
            NSPipe *pipe = [NSPipe pipe];
            [task setLaunchPath:config];
            [task setArguments:@[[NSString stringWithFormat:
                @"--variable=GNUSTEP_%@_HEADERS", domain]]];
            [task setEnvironment:[GWBuildEnvironment processEnvironment]];
            [task setStandardOutput:pipe];
            [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
            @try {
                [task launch];
                NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
                [task waitUntilExit];
                NSString *path = [[[NSString alloc] initWithData:data
                                                        encoding:NSUTF8StringEncoding]
                    stringByTrimmingCharactersInSet:
                        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
                if ([task terminationStatus] == 0 && [path length] > 0 &&
                    ![found containsObject:path]) {
                    [found addObject:path];
                }
            } @catch (NSException *e) {
                NSLog(@"resolveDeps: gnustep-config failed: %@", [e reason]);
            }
        }
    }
    if (![found containsObject:@"/System/Library/Headers"]) {
        [found addObject:@"/System/Library/Headers"];
    }
    dirs = [found copy];
    return dirs;
}

/* GNUstep.info.plist marks with "install" the repositories that are used
   installed into a domain rather than from their build folder in
   GNUstepDependencies: no -I, -L or -l flags point at their checkout and
   nothing of theirs is copied into the application. */
- (BOOL)isInstalledDependency:(NSString *)repo
{
    NSDictionary *info = [[self gnustepInfo] objectForKey:repo];
    return [[info objectForKey:@"install"] boolValue];
}

- (BOOL)isHeaderPrefixInstalled:(NSString *)prefix
{
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *dir in [self domainHeaderDirectories]) {
        NSString *headerDir = [dir stringByAppendingPathComponent:prefix];
        if ([fm fileExistsAtPath:headerDir]) {
            NSLog(@"resolveDeps: %@ already installed at %@", prefix, headerDir);
            return YES;
        }
    }
    return NO;
}

/* Downloads and builds a repository from GNUstep.info.plist unless it is
   installed already.  The repositories its "depends" key names come first:
   those it is built against without naming them in -l flags (WebKit.framework
   finds the WebKit engine with pkg-config, say). */
- (void)provideGNUstepRepo:(NSString *)repo dir:(NSString *)dir visiting:(NSMutableSet *)visiting
{
    if ([visiting containsObject:repo]) return;
    [visiting addObject:repo];

    NSDictionary *info = [[self gnustepInfo] objectForKey:repo];
    if (!info) return;
    NSArray *headers = [info objectForKey:@"headers"];
    if ([headers count] == 0) return;
    if ([self isHeaderPrefixInstalled:[headers objectAtIndex:0]]) {
        return; // Already installed in a domain
    }

    NSString *depDir = [dir stringByAppendingPathComponent:@"GNUstepDependencies"];
    NSString *cloneDir = [depDir stringByAppendingPathComponent:repo];
    if ([[NSFileManager defaultManager] fileExistsAtPath:cloneDir]) {
        NSLog(@"resolveDeps: %@ already in GNUstepDependencies", repo);
        if (![self isInstalledDependency:repo]) _dependencyResolved = YES;
        return; // Already cloned
    }

    for (NSString *dependency in [info objectForKey:@"depends"]) {
        [self provideGNUstepRepo:dependency dir:dir visiting:visiting];
    }

    NSLog(@"resolveDeps: need to download %@", repo);
    [self buildGNUstepRepo:repo info:info dir:dir cloneDir:cloneDir];
}

- (void)buildGNUstepRepo:(NSString *)repo info:(NSDictionary *)info dir:(NSString *)dir cloneDir:(NSString *)cloneDir
{
    NSString *org = [info objectForKey:@"org"];
    if (!org) org = @"gnustep";
    NSString *url = [NSString stringWithFormat:@"https://github.com/%@/%@", org, repo];

    NSString *depDir = [dir stringByAppendingPathComponent:@"GNUstepDependencies"];

    onMain(^{ [_row setStatus:[NSString stringWithFormat:NSLocalizedString(@"Downloading %@...", @"Status: downloading dependency"), repo]]; });
    onMain(^{ [_logController appendLog:[NSString stringWithFormat:NSLocalizedString(@"=== Downloading %@ from %@ ===\n", @"Log: downloading"), repo, url]]; });

    [[NSFileManager defaultManager] createDirectoryAtPath:depDir
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];

    NSTask *gitTask = [[NSTask alloc] init];
    [gitTask setLaunchPath:BWToolPath(@"git")];
    [gitTask setArguments:@[@"clone", @"--depth=1", url, cloneDir]];
    [gitTask setStandardOutput:[NSFileHandle fileHandleWithNullDevice]];
    [gitTask setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    @try {
        [gitTask launch];
        self.preparationTask = gitTask;
        [gitTask waitUntilExit];
    } @catch (NSException *e) {
        onMain(^{ [_logController appendLog:[NSString stringWithFormat:NSLocalizedString(@"git clone failed: %@\n", @"Log: git clone failed"), [e reason]]]; });
        return;
    }

    if ([gitTask terminationStatus] != 0) {
        onMain(^{ [_logController appendLog:NSLocalizedString(@"git clone failed\n", @"Log: git clone failed")]; });
        return;
    }

    // Resolve transitive dependencies by scanning the dependency's source files
    NSString *depMf = [cloneDir stringByAppendingPathComponent:@"GNUmakefile"];
    NSString *depContent = [NSString stringWithContentsOfFile:depMf
                                                    encoding:NSUTF8StringEncoding
                                                       error:NULL];
    if (depContent) {
        // Derive the library's target name from the first header prefix
        NSString *targetName = nil;
        NSArray *headerPrefixes = [info objectForKey:@"headers"];
        if ([headerPrefixes count] > 0) {
            targetName = [headerPrefixes objectAtIndex:0];
        }

        NSMutableString *depJoined = [NSMutableString stringWithString:depContent];
        [depJoined replaceOccurrencesOfString:@"\\\n"
                                   withString:@" "
                                      options:0
                                        range:NSMakeRange(0, [depJoined length])];
        NSArray *depLines = [depJoined componentsSeparatedByString:@"\n"];
        for (NSString *line in depLines) {
            NSString *trimmed = [line stringByTrimmingCharactersInSet:
                [NSCharacterSet whitespaceCharacterSet]];
            BOOL isLibDep = [trimmed hasPrefix:@"LIBRARIES_DEPEND_UPON"] ||
                (targetName && [trimmed hasPrefix:[NSString stringWithFormat:@"%@_LIBRARIES_DEPEND_UPON", targetName]]);
            BOOL isAddLib = [trimmed hasPrefix:@"ADDITIONAL_GUI_LIBS"] ||
                [trimmed hasPrefix:@"ADDITIONAL_OBJC_LIBS"] ||
                [trimmed hasPrefix:@"ADDITIONAL_TOOL_LIBS"];
            if (isLibDep || isAddLib) {
                NSString *val = [self parseVariableValue:trimmed];
                if ([val length] == 0) continue;
                NSArray *parts = [val componentsSeparatedByCharactersInSet:
                    [NSCharacterSet whitespaceCharacterSet]];
                for (NSString *part in parts) {
                    if ([part hasPrefix:@"-l"]) {
                        NSString *libName = [part substringFromIndex:2];
                        NSDictionary *headerToRepo = [NSMutableDictionary dictionary];
                        for (NSString *r in [self gnustepInfo]) {
                            NSDictionary *inf = [[self gnustepInfo] objectForKey:r];
                            for (NSString *hdr in [inf objectForKey:@"headers"]) {
                                [headerToRepo setValue:r forKey:hdr];
                            }
                        }
                        NSString *depRepo = [headerToRepo objectForKey:libName];
                        if (depRepo && ![depRepo isEqualToString:repo]) {
                            NSString *depDir2 = [dir stringByAppendingPathComponent:@"GNUstepDependencies"];
                            NSString *depCloneDir = [depDir2 stringByAppendingPathComponent:depRepo];
                            NSDictionary *depInfo = [[self gnustepInfo] objectForKey:depRepo];
                            if (depInfo && ![[NSFileManager defaultManager] fileExistsAtPath:depCloneDir]) {
                                onMain(^{ [_logController appendLog:[NSString stringWithFormat:NSLocalizedString(@"=== Resolving transitive dependency %@ ===\n", @"Log: resolving transitive dep"), depRepo]]; });
                                [self buildGNUstepRepo:depRepo info:depInfo dir:dir cloneDir:depCloneDir];
                            }
                        }
                    }
                }
            }
        }
    }

    onMain(^{ [_row setStatus:[NSString stringWithFormat:NSLocalizedString(@"Building %@...", @"Status: building dependency"), repo]]; });
    onMain(^{ [_logController appendLog:[NSString stringWithFormat:NSLocalizedString(@"=== Building %@ ===\n", @"Log: building dep"), repo]]; });

    // Run configure if it exists
    NSString *configure = [cloneDir stringByAppendingPathComponent:@"configure"];
    if ([[NSFileManager defaultManager] isExecutableFileAtPath:configure]) {
        onMain(^{ [_logController appendLog:[NSString stringWithFormat:NSLocalizedString(@"=== Running configure in %@ ===\n", @"Log: running configure in dep"), repo]]; });
        NSPipe *cOut = [NSPipe pipe];
        NSTask *cfgTask = [[NSTask alloc] init];
        [cfgTask setCurrentDirectoryPath:cloneDir];
        [cfgTask setLaunchPath:configure];
        [cfgTask setArguments:@[]];
        [cfgTask setEnvironment:[GWBuildEnvironment processEnvironment]];
        [cfgTask setStandardOutput:cOut];
        [cfgTask setStandardError:cOut];
        @try {
            [cfgTask launch];
            self.preparationTask = cfgTask;
            [cfgTask waitUntilExit];
            NSData *cData = [[cOut fileHandleForReading] readDataToEndOfFile];
            if ([cData length] > 0) {
                NSString *cStr = [[NSString alloc] initWithData:cData encoding:NSUTF8StringEncoding];
                onMain(^{ [_logController appendLog:cStr]; });
            }
        } @catch (NSException *e) {
            onMain(^{ [_logController appendLog:[NSString stringWithFormat:NSLocalizedString(@"configure failed: %@\n", @"Log: configure failed"), [e reason]]]; });
        }
    }

    NSString *gmakePath = BWToolPath(@"gmake");
    if (!gmakePath) gmakePath = BWToolPath(@"make");
    if (!gmakePath) return;

    // Build include/lib path from other deps in GNUstepDependencies
    NSString *depDir2 = [dir stringByAppendingPathComponent:@"GNUstepDependencies"];
    NSMutableDictionary *buildEnv = [[GWBuildEnvironment processEnvironment] mutableCopy];
    NSMutableString *depCppFlags = [NSMutableString string];
    NSMutableString *depLdFlags = [NSMutableString string];
    NSFileManager *fm2 = [NSFileManager defaultManager];
    NSArray *otherDeps = [fm2 contentsOfDirectoryAtPath:depDir2 error:NULL];
    for (NSString *od in otherDeps) {
        if ([od isEqualToString:repo]) continue;
        if ([self isInstalledDependency:od]) continue;
        NSString *odir = [depDir2 stringByAppendingPathComponent:od];
        NSArray *chk = @[
            [odir stringByAppendingPathComponent:@"Headers"],
            odir
        ];
        for (NSString *hd in chk) {
            if ([fm2 fileExistsAtPath:hd]) {
                NSArray *cnt = [fm2 contentsOfDirectoryAtPath:hd error:NULL];
                for (NSString *f in cnt) {
                    if ([[f pathExtension] isEqualToString:@"h"]) {
                        if ([depCppFlags length] > 0) [depCppFlags appendString:@" "];
                        [depCppFlags appendFormat:@"-I%@", hd];
                        break;
                    }
                }
                break;
            }
        }
        // Add library path
        NSString *oDir = [odir stringByAppendingPathComponent:@"obj"];
        if ([fm2 fileExistsAtPath:oDir]) {
            if ([depLdFlags length] > 0) [depLdFlags appendString:@" "];
            [depLdFlags appendFormat:@"-L%@", oDir];
        }
    }
    if ([depCppFlags length] > 0) {
        [buildEnv setObject:depCppFlags forKey:@"ADDITIONAL_CPPFLAGS"];
    }
    if ([depLdFlags length] > 0) {
        [buildEnv setObject:depLdFlags forKey:@"ADDITIONAL_LDFLAGS"];
    }

    // Add this dependency to progress tracking
    NSString *depTarget = [self productNameFromMakefile:depMf];
    NSInteger depCount = [self countSourceFilesInMakefile:depMf
                                                   target:depTarget
                                                    depth:0];
    [_projectFileCounts addObject:@(depCount)];
    [_projectCompiledCounts addObject:@(0)];
    _currentProjectIndex = [_projectFileCounts count] - 1;

    dispatch_async(dispatch_get_main_queue(), ^{
        [self startFileCountOfTotal:[self totalEstimatedFiles]];
    });

    NSPipe *bOut = [NSPipe pipe];
    NSPipe *bErr = [NSPipe pipe];

    NSTask *buildTask2 = [[NSTask alloc] init];
    [buildTask2 setCurrentDirectoryPath:cloneDir];
    [buildTask2 setLaunchPath:gmakePath];
    [buildTask2 setArguments:@[@"-f", @"GNUmakefile", @"clean", @"all"]];
    [buildTask2 setEnvironment:buildEnv];
    [buildTask2 setStandardOutput:bOut];
    [buildTask2 setStandardError:bErr];
    @try {
        [buildTask2 launch];
        self.preparationTask = buildTask2;
        [buildTask2 waitUntilExit];
    } @catch (NSException *e) {
        onMain(^{ [_logController appendLog:[NSString stringWithFormat:NSLocalizedString(@"build failed: %@\n", @"Log: build failed"), [e reason]]]; });
        return;
    }

    NSData *outData = [[bOut fileHandleForReading] readDataToEndOfFile];
    if ([outData length] > 0) {
        NSString *outStr = [[NSString alloc] initWithData:outData encoding:NSUTF8StringEncoding];
        onMain(^{ [_logController appendLog:outStr]; });
        write(STDOUT_FILENO, [outData bytes], [outData length]);

        // Count "Compiling file" lines for progress tracking
        NSUInteger compiled = 0;
        NSUInteger pos = 0;
        while (pos < [outStr length]) {
            NSRange r = [outStr rangeOfString:@"Compiling file "
                                     options:0
                                       range:NSMakeRange(pos, [outStr length] - pos)];
            if (r.location == NSNotFound) break;
            compiled++;
            pos = r.location + r.length;
        }
        if (compiled > 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self updateProgressForCompiledFiles:compiled taskRunning:NO];
            });
        }
    }
    NSData *errData = [[bErr fileHandleForReading] readDataToEndOfFile];
    if ([errData length] > 0) {
        NSString *errStr = [[NSString alloc] initWithData:errData encoding:NSUTF8StringEncoding];
        onMain(^{ [_logController appendLog:errStr]; });
        write(STDERR_FILENO, [errData bytes], [errData length]);
    }

    if ([buildTask2 terminationStatus] != 0) {
        onMain(^{ [_logController appendLog:NSLocalizedString(@"build failed\n", @"Log: build failed")]; });
        return;
    }

    // Repositories marked "install" are only used installed: the WebKit
    // engine SDK, say, which its own gmake downloads and gmake install puts
    // in place, and WebKit.framework, built against that.  Install them
    // into the domain the application goes to, through sudo like it.
    if ([[info objectForKey:@"install"] boolValue]) {
        onMain(^{ [_logController appendLog:[NSString stringWithFormat:NSLocalizedString(@"=== Installing %@ ===\n", @"Log: installing dep"), repo]]; });
        NSPipe *iOut = [NSPipe pipe];
        NSTask *depInstallTask = [[NSTask alloc] init];
        [depInstallTask setCurrentDirectoryPath:cloneDir];
        NSString *sudoPath = (getuid() == 0) ? nil : BWToolPath(@"sudo");
        if (sudoPath) {
            [depInstallTask setLaunchPath:sudoPath];
            [depInstallTask setArguments:@[@"-E", gmakePath, @"-f", @"GNUmakefile", @"install", BUILD_INSTALL_DOMAIN_ARGUMENT]];
            [depInstallTask setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
        } else {
            [depInstallTask setLaunchPath:gmakePath];
            [depInstallTask setArguments:@[@"-f", @"GNUmakefile", @"install", BUILD_INSTALL_DOMAIN_ARGUMENT]];
        }
        [depInstallTask setEnvironment:buildEnv];
        [depInstallTask setStandardOutput:iOut];
        [depInstallTask setStandardError:iOut];
        @try {
            [depInstallTask launch];
            self.preparationTask = depInstallTask;
            NSData *iData = [[iOut fileHandleForReading] readDataToEndOfFile];
            [depInstallTask waitUntilExit];
            if ([iData length] > 0) {
                NSString *iStr = [[NSString alloc] initWithData:iData encoding:NSUTF8StringEncoding];
                onMain(^{ [_logController appendLog:iStr]; });
                write(STDOUT_FILENO, [iData bytes], [iData length]);
            }
        } @catch (NSException *e) {
            onMain(^{ [_logController appendLog:[NSString stringWithFormat:NSLocalizedString(@"install failed: %@\n", @"Log: dep install failed"), [e reason]]]; });
            return;
        }
        if ([depInstallTask terminationStatus] != 0) {
            onMain(^{ [_logController appendLog:NSLocalizedString(@"install failed\n", @"Log: dep install failed")]; });
            return;
        }
        onMain(^{ [_logController appendLog:[NSString stringWithFormat:NSLocalizedString(@"=== %@ installed ===\n", @"Log: dep installed"), repo]]; });
        return;
    }

    // Create header prefix subdirectory with symlinks so imports like
    // #import "WebServices/GWSService.h" resolve correctly
    NSArray *prefixes = [info objectForKey:@"headers"];
    for (NSString *prefix in prefixes) {
        NSString *hdrLinkDir = [cloneDir stringByAppendingPathComponent:prefix];
        [[NSFileManager defaultManager] createDirectoryAtPath:hdrLinkDir
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:NULL];
        NSArray *hFiles = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:cloneDir error:NULL];
        for (NSString *f in hFiles) {
            if ([[f pathExtension] isEqualToString:@"h"] || [[f pathExtension] isEqualToString:@"a"]) {
                NSString *linkPath = [hdrLinkDir stringByAppendingPathComponent:f];
                NSString *target = [@"../" stringByAppendingPathComponent:f];
                [[NSFileManager defaultManager] createSymbolicLinkAtPath:linkPath
                                                     withDestinationPath:target
                                                                   error:NULL];
            }
        }
    }

    onMain(^{ [_logController appendLog:[NSString stringWithFormat:NSLocalizedString(@"=== %@ built in %@ ===\n", @"Log: dep built at path"), repo, cloneDir]]; });
    _dependencyResolved = YES;
}

- (void)windowWillClose:(NSNotification *)notification
{
    NSWindow *closingWindow = [notification object];
    if (closingWindow == [_logController window]) {
        BOOL busy = [self.preparationTask isRunning] || (buildTask && [buildTask isRunning]) || (installTask && [installTask isRunning]);
        if (!busy) {
            [self quitCleanly];
        }
    }
}

@end
