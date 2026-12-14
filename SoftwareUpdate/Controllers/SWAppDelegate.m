/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SWAppDelegate.h"
#import "SWCheckingWindowController.h"
#import "SWMainWindowController.h"
#import "SWProgressWindowController.h"
#import "SWStashAlertController.h"
#import "SWCompletionWindowController.h"
#import "SWRepositoryList.h"
#import "SWUpdateChecker.h"
#import "SWRepositoryUpdater.h"
#import "SWSystemPackages.h"
#import "SWSelectionRules.h"
#import "SWCheckoutLayout.h"
#import <PackageManager/ODLogWindowController.h>
#import <PackageManager/GWSudoHelper.h>
#import <PackageManager/GWOSDetector.h>


@interface SWAppDelegate () <SWCheckingWindowControllerDelegate, SWMainWindowControllerDelegate,
                              SWProgressWindowControllerDelegate, SWCompletionWindowControllerDelegate>
{
  ODLogWindowController *_logController;
  NSMenuItem *_showLogMenuItem;
  SWCheckingWindowController *_checkingWindow;
  SWMainWindowController *_mainWindow;
  SWProgressWindowController *_progressWindow;
  SWCompletionWindowController *_completionWindow;
  SWUpdateChecker *_checker;
  NSArray<SWRepository *> *_allCheckedRepositories; // every repository the last check reached
  // The base system's packages, when they have upgrades; nil otherwise. Kept
  // out of _allCheckedRepositories because it is no repository: a rebuild
  // must not touch it and the up-to-date count must not count it.
  SWRepository *_systemPackagesItem;
  BOOL _useDevBranch;
  BOOL _stopRequested;

  NSTask *_updateTask;
  NSFileHandle *_updateReadHandle;
  NSString *_updateArgsPath;
  NSArray<SWRepository *> *_updateRepositories; // as confirmed, in run order (developer first if present)
  BOOL _updateIsRebuild;                         // this run is a rebuild, not an update
  NSString *_updateCurrentPhase;                // "developer" / "prereqs" / "repos"
  NSString *_updateCurrentPhaseId;              // the progress window's phase id for it
  NSUInteger _updateCurrentItemIndex;           // row the current repository occupies, NSNotFound if none
  NSUInteger _updateUnitsTotal;
  NSUInteger _updateUnitsCompleted;
  NSMutableArray<SWCompletionResultRow *> *_updateResultRows;
  NSString *_updateBootEnvironment;             // what the system packages went into, if anything
  NSMutableArray<SWStashConflict *> *_updateStashConflicts;
  BOOL _updateWasStopped;
  BOOL _updateFatalOccurred;
  BOOL _updateFatalAlertShown;
}
@end

@implementation SWAppDelegate

#pragma mark - Menu

- (void)buildMainMenu
{
  NSMenu *mainMenu = [[NSMenu alloc] initWithTitle:@""];
  NSString *appName = @"Software Update";

  NSMenuItem *appMenuItem = [[NSMenuItem alloc] initWithTitle:appName action:nil keyEquivalent:@""];
  [mainMenu addItem:appMenuItem];
  NSMenu *appMenu = [[NSMenu alloc] initWithTitle:appName];
  [appMenu addItemWithTitle:NSLocalizedString(@"About Software Update", nil) action:@selector(showAbout:) keyEquivalent:@""];
  [appMenu addItem:[NSMenuItem separatorItem]];
  [appMenu addItemWithTitle:NSLocalizedString(@"Hide Software Update", nil) action:@selector(hide:) keyEquivalent:@"h"];
  [appMenu addItemWithTitle:NSLocalizedString(@"Hide Others", nil) action:@selector(hideOtherApplications:) keyEquivalent:@""];
  [appMenu addItemWithTitle:NSLocalizedString(@"Show All", nil) action:@selector(unhideAllApplications:) keyEquivalent:@""];
  [appMenu addItem:[NSMenuItem separatorItem]];
  [appMenu addItemWithTitle:NSLocalizedString(@"Quit Software Update", nil) action:@selector(terminate:) keyEquivalent:@"q"];
  [appMenuItem setSubmenu:appMenu];

  NSMenuItem *fileMenuItem = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"File", nil) action:nil keyEquivalent:@""];
  [mainMenu addItem:fileMenuItem];
  NSMenu *fileMenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"File", nil)];
  [fileMenu addItemWithTitle:NSLocalizedString(@"Check Now", nil) action:@selector(checkNow:) keyEquivalent:@"r"];
  [fileMenuItem setSubmenu:fileMenu];

  NSMenuItem *windowMenuItem = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Window", nil) action:nil keyEquivalent:@""];
  [mainMenu addItem:windowMenuItem];
  NSMenu *windowMenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Window", nil)];
  [windowMenu addItemWithTitle:NSLocalizedString(@"Minimize", nil) action:@selector(performMiniaturize:) keyEquivalent:@"m"];
  [windowMenu addItemWithTitle:NSLocalizedString(@"Zoom", nil) action:@selector(performZoom:) keyEquivalent:@""];
  [windowMenu addItem:[NSMenuItem separatorItem]];
  _showLogMenuItem = (NSMenuItem *)[windowMenu addItemWithTitle:NSLocalizedString(@"Show Log", nil) action:@selector(toggleLog:) keyEquivalent:@"l"];
  [windowMenuItem setSubmenu:windowMenu];
  [NSApp setWindowsMenu:windowMenu];

  [NSApp setMainMenu:mainMenu];
}

- (void)showAbout:(id)sender
{
  [NSApp orderFrontStandardAboutPanel:sender];
}

- (void)toggleLog:(id)sender
{
  NSWindow *logWindow = [_logController window];
  if ([logWindow isVisible]) {
    [logWindow orderOut:nil];
    [_showLogMenuItem setTitle:NSLocalizedString(@"Show Log", nil)];
  } else {
    [logWindow makeKeyAndOrderFront:nil];
    [_showLogMenuItem setTitle:NSLocalizedString(@"Hide Log", nil)];
  }
}

#pragma mark - NSApplicationDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
  _logController = [[ODLogWindowController alloc] initWithTitle:@"Software Update Log"];
  [_logController setLogFont:[NSFont systemFontOfSize:11]]; // no monospaced font, per spec
  // The log window itself only opens on request (per spec), so a run that
  // fails before the user thinks to check it - or after they close the app -
  // would otherwise leave no trace of what actually happened.
  [_logController setLogFilePath:@"/tmp/SoftwareUpdate.log"];

  [self buildMainMenu];

  _useDevBranch = [[NSUserDefaults standardUserDefaults] boolForKey:@"UseDevelopmentBranch"];

  [self checkNow:nil];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app
{
  return YES;
}

// Quitting while the privileged run is going would leave a repository half
// updated and the helper process running on its own, so Quit is refused until
// the run has finished or been stopped (which also covers the time it takes
// to wind a stopped run down). A check in progress has nothing to protect:
// its fetches change no checkout.
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender
{
  if (_updateTask != nil && [_updateTask isRunning]) {
    [self explainThatUpdateIsRunning];
    return NSTerminateCancel;
  }
  _stopRequested = YES;
  return NSTerminateNow;
}

- (void)explainThatUpdateIsRunning
{
  NSAlert *alert = [[NSAlert alloc] init];
  [alert setMessageText:_updateIsRebuild ? NSLocalizedString(@"A rebuild is in progress.", nil) : NSLocalizedString(@"An update is in progress.", nil)];
  [alert setInformativeText:_updateWasStopped
    ? NSLocalizedString(@"It is being stopped and rolled back. Software Update can be closed once that is done.", nil)
    : NSLocalizedString(@"Quitting now could leave your system half updated. Click Stop to cancel it cleanly first.", nil)];
  [alert addButtonWithTitle:@"OK"];
  [alert runModal];
}

#pragma mark - Checking

- (void)checkNow:(id)sender
{
  NSString *csvPath = [[SWCheckoutLayout systemLayout] repositoriesCSVPath];
  NSError *error = nil;
  NSArray<SWRepository *> *repositories = [SWRepositoryList repositoriesFromCSVAtPath:csvPath error:&error];
  if (!repositories) {
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:NSLocalizedString(@"Software Update can't read the repository list.", nil)];
    [alert setInformativeText:[error localizedDescription] ?: @""];
    [alert runModal];
    [NSApp terminate:nil];
    return;
  }

  if (!_checkingWindow) {
    _checkingWindow = [[SWCheckingWindowController alloc] init];
    [_checkingWindow setDelegate:self];
  }
  [[_mainWindow window] orderOut:nil];
  [[_checkingWindow window] makeKeyAndOrderFront:nil];

  _stopRequested = NO;
  _systemPackagesItem = nil;
  __weak SWAppDelegate *weakSelf = self;
  SWGitLogLine logHandler = ^(NSString *line) {
    dispatch_async(dispatch_get_main_queue(), ^{
      SWAppDelegate *strongSelf = weakSelf;
      [strongSelf->_logController appendLog:[line stringByAppendingString:@"\n"]];
    });
  };

  _checker = [[SWUpdateChecker alloc] initWithCheckoutLayout:[SWCheckoutLayout systemLayout]
                                                useDevBranch:_useDevBranch
                                              gitToolFactory:nil
                                           buildStatusClient:nil
                                                  logHandler:logHandler];

  dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
    SWAppDelegate *strongSelf = weakSelf;
    if (!strongSelf) return;
    SWRepository *systemPackagesItem = [SWAppDelegate systemPackagesItemWithLogHandler:logHandler];
    [strongSelf->_checker checkRepositories:repositories
                               stopRequested:^BOOL { return strongSelf->_stopRequested; }
                                    progress:^(SWRepository *repo, NSUInteger index, NSUInteger total) {
      dispatch_async(dispatch_get_main_queue(), ^{
        SWAppDelegate *innerSelf = weakSelf;
        [innerSelf->_checkingWindow setStatusRepositoryName:[repo name] index:index total:total];
      });
    }
                                  completion:^(NSArray<SWRepository *> *withUpdates, BOOL anyReachable) {
      dispatch_async(dispatch_get_main_queue(), ^{
        SWAppDelegate *innerSelf = weakSelf;
        if (!innerSelf) return;
        innerSelf->_systemPackagesItem = systemPackagesItem;
        [innerSelf finishCheckWithAllRepositories:repositories
                                  repositoriesWithUpdates:withUpdates
                                             anyReachable:anyReachable];
      });
    }];
  });
}

// Only NextBSD ships its base system as pkg packages; everywhere else there
// is no such item. Runs on the check's background queue, as the user, and
// returns nil (having logged why) whenever it cannot tell, so a missing
// network or a pkg hiccup never stands between the user and the git updates.
+ (SWRepository *)systemPackagesItemWithLogHandler:(SWGitLogLine)logHandler
{
  if (![[GWOSDetector currentOSIdentifier] isEqualToString:@"nextbsd"]) return nil;
  SWSystemPackageChecker *checker =
    [[SWSystemPackageChecker alloc] initWithRepositoryName:SWNextBSDRepositoryName
                                             commandRunner:nil
                                                logHandler:logHandler];
  NSArray<SWSystemPackageUpgrade *> *upgrades = [checker pendingUpgrades];
  if ([upgrades count] == 0) return nil;
  return [SWRepository systemPackagesItemNamed:SWNextBSDRepositoryName
                                      upgrades:upgrades
                           intoBootEnvironment:[checker upgradesGoIntoNewBootEnvironment]];
}

- (void)finishCheckWithAllRepositories:(NSArray<SWRepository *> *)all
                repositoriesWithUpdates:(NSArray<SWRepository *> *)withUpdates
                           anyReachable:(BOOL)anyReachable
{
  [[_checkingWindow window] orderOut:nil];
  _allCheckedRepositories = all;
  [[NSUserDefaults standardUserDefaults] setObject:[NSDate date] forKey:@"LastCheckDate"];

  // "Use Development branch" defaults to whatever gershwin-developer's own
  // checkout already is, not a remembered preference - if someone puts
  // gershwin-developer on dev by hand, this app should keep tracking dev
  // without them also having to flip this checkbox. The initial check pass
  // above already ran with the previous value; only redo it (same call the
  // checkbox's own toggle handler uses) when that guess turns out wrong, so
  // the common case where nothing changed costs nothing extra.
  SWRepository *developer = nil;
  for (SWRepository *repo in all) {
    if ([[repo name] isEqualToString:@"gershwin-developer"]) { developer = repo; break; }
  }
  BOOL developerOnDev = [[developer currentBranch] isEqualToString:@"dev"];
  if (developer && developerOnDev != _useDevBranch) {
    _useDevBranch = developerOnDev;
    [[NSUserDefaults standardUserDefaults] setBool:_useDevBranch forKey:@"UseDevelopmentBranch"];
    [_checker recomputeTargetBranchForRepositories:all useDevBranch:_useDevBranch];
    NSMutableArray *recomputed = [NSMutableArray array];
    for (SWRepository *repo in all) {
      if ([repo hasUpdate]) [recomputed addObject:repo];
    }
    withUpdates = [recomputed copy];
  }

  if (!anyReachable) {
    // A check that never got to talk to a remote because git was not allowed
    // to work in /Developer at all has nothing to do with GitHub - blaming
    // the network would send the user off to debug the wrong thing.
    NSString *localFailure = [_checker localFailureReason];
    NSAlert *alert = [[NSAlert alloc] init];
    if (localFailure) {
      [alert setMessageText:NSLocalizedString(@"Software Update needs administrator permission.", nil)];
      [alert setInformativeText:localFailure];
    } else {
      [alert setMessageText:NSLocalizedString(@"Software Update can't reach GitHub.", nil)];
      [alert setInformativeText:NSLocalizedString(@"Check your network connection and try again.", nil)];
    }
    [alert runModal];
    [NSApp terminate:nil];
    return;
  }

  // A repository that could not be checked is not evidence of anything: its
  // origin/<branch> never moved, so "no new commits" is what a failed fetch
  // looks like from here. Collect them before saying anything about being up
  // to date, because "Your software is up to date." is the one sentence in
  // this app that must never be a guess.
  NSMutableArray<SWRepository *> *unchecked = [NSMutableArray array];
  for (SWRepository *repo in all) {
    if (![repo isReachable]) [unchecked addObject:repo];
  }

  // Upgradable system packages are an update like any other, and the only one
  // there is still has to be offered rather than reported as up to date.
  BOOL systemPackagesPending = _systemPackagesItem != nil;

  if ([withUpdates count] == 0 && !systemPackagesPending && [unchecked count] > 0) {
    NSMutableString *detail = [NSMutableString string];
    for (SWRepository *repo in unchecked) {
      [detail appendFormat:@"%@: %@\n", [repo name],
        [repo unreachableReason] ?: NSLocalizedString(@"couldn't be checked", nil)];
    }
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:[NSString stringWithFormat:
      NSLocalizedString(@"%lu %@ could not be checked.", nil),
      (unsigned long)[unchecked count], [unchecked count] == 1 ? NSLocalizedString(@"repository", nil) : NSLocalizedString(@"repositories", nil)]];
    [alert setInformativeText:[NSString stringWithFormat:
      NSLocalizedString(@"Software Update does not know whether these have updates, so it cannot tell you that "
       @"your software is up to date:\n%@", nil), detail]];
    [alert addButtonWithTitle:@"OK"];
    [alert runModal];
    [NSApp terminate:nil];
    return;
  }

  if ([withUpdates count] == 0 && !systemPackagesPending) {
    // Being up to date is not a problem, so it should not wear the same
    // caution icon as a real error - NSAlert defaults to that icon unless
    // given one explicitly.
    //
    // "Rebuild" is offered here and nowhere else, because this is the only
    // moment the user is told there is nothing to fetch: it is the only point
    // from which "the code is current, but is what is installed from it?"
    // becomes worth asking. That happens after a hand edit, after an install
    // that failed part-way, or after a library was rebuilt by hand.
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setIcon:[NSImage imageNamed:@"SoftwareUpdate"]];
    [alert setMessageText:NSLocalizedString(@"Your software is up to date.", nil)];
    [alert setInformativeText:
      NSLocalizedString(@"You can still rebuild the installed software from its sources and install it again.", nil)];
    // OK first, so it is the default button and the one Return activates.
    // Rebuild recompiles and reinstalls every repository, which is a long job
    // to start by accident: someone who taps Return on a dialog that says
    // everything is fine means "fine, close it", not "rebuild the desktop".
    [alert addButtonWithTitle:@"OK"];
    [alert addButtonWithTitle:NSLocalizedString(@"Rebuild", nil)];
    if ([alert runModal] == NSAlertSecondButtonReturn) {
      [self startRebuildForRepositories:all];
      return;
    }
    [NSApp terminate:nil];
    return;
  }

  [self showMainWindowWithUpdates:withUpdates all:all];
}

- (void)showMainWindowWithUpdates:(NSArray<SWRepository *> *)withUpdates all:(NSArray<SWRepository *> *)all
{
  if (!_mainWindow) {
    _mainWindow = [[SWMainWindowController alloc] init];
    [_mainWindow setDelegate:self];
  }
  // Counted explicitly rather than as "all minus the ones with updates": the
  // difference counts a repository that could not be checked as up to date,
  // which is the claim this whole path exists to stop making.
  NSUInteger upToDateCount = 0;
  for (SWRepository *repo in all) {
    if ([repo isReachable] && ![repo hasUpdate]) upToDateCount++;
  }
  // First in the list, because it is also what the run does first.
  if (_systemPackagesItem) {
    withUpdates = [@[_systemPackagesItem] arrayByAddingObjectsFromArray:withUpdates];
  }
  [_mainWindow setRepositories:withUpdates upToDateCount:upToDateCount useDevelopmentBranch:_useDevBranch];
  [[_mainWindow window] makeKeyAndOrderFront:nil];
}

#pragma mark - SWCheckingWindowControllerDelegate

- (void)checkingWindowControllerDidClickStop:(SWCheckingWindowController *)controller
{
  _stopRequested = YES;
}

#pragma mark - SWMainWindowControllerDelegate

- (void)mainWindowController:(SWMainWindowController *)controller
       useDevelopmentBranchDidChange:(BOOL)useDevBranch
{
  _useDevBranch = useDevBranch;
  [[NSUserDefaults standardUserDefaults] setBool:useDevBranch forKey:@"UseDevelopmentBranch"];

  __weak SWAppDelegate *weakSelf = self;
  NSArray *all = _allCheckedRepositories;
  dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
    SWAppDelegate *strongSelf = weakSelf;
    if (!strongSelf) return;
    [strongSelf->_checker recomputeTargetBranchForRepositories:all useDevBranch:useDevBranch];
    dispatch_async(dispatch_get_main_queue(), ^{
      NSMutableArray *withUpdates = [NSMutableArray array];
      for (SWRepository *repo in all) {
        if ([repo hasUpdate]) [withUpdates addObject:repo];
      }
      [weakSelf showMainWindowWithUpdates:[withUpdates copy] all:all];
    });
  });
}

- (void)mainWindowController:(SWMainWindowController *)controller
      didConfirmUpdateForRepositories:(NSArray<SWRepository *> *)repositories
{
  [self startPrivilegedRunWithRepositories:repositories rebuild:NO];
}

// The "Rebuild" button on the "Your software is up to date." alert: compile
// and install what is already checked out, over every repository the check
// looked at (not just the ones with updates - by definition there are none,
// which is why the button is only offered when the list is empty).
- (void)startRebuildForRepositories:(NSArray<SWRepository *> *)repositories
{
  [self startPrivilegedRunWithRepositories:repositories rebuild:YES];
}

// Everything the two actions have in common: write the helper's arguments,
// build the phase list, and launch the privileged helper. The helper streams
// the same event vocabulary either way, so the progress window, the Stop
// button, the completion table and the alerts are all shared as they are.
- (void)startPrivilegedRunWithRepositories:(NSArray<SWRepository *> *)repositories
                                   rebuild:(BOOL)rebuild
{
  SWCheckoutLayout *layout = [SWCheckoutLayout systemLayout];

  _updateRepositories = repositories;
  _updateIsRebuild = rebuild;

  // The system packages item travels as a flag, not as a repository: the
  // helper upgrades it with pkg before any git work. A rebuild only ever
  // compiles what is checked out, so it never upgrades packages.
  BOOL systemPackages = NO;
  NSMutableArray<SWRepository *> *gitRepositories = [NSMutableArray array];
  for (SWRepository *repo in repositories) {
    if ([repo isSystemPackages]) {
      systemPackages = !rebuild;
    } else {
      [gitRepositories addObject:repo];
    }
  }

  NSMutableArray *repoDicts = [NSMutableArray array];
  for (SWRepository *repo in gitRepositories) {
    NSMutableDictionary *dict = [NSMutableDictionary dictionary];
    [dict setObject:[repo name] forKey:@"Name"];
    if ([repo pin]) [dict setObject:[repo pin] forKey:@"Pin"];
    if ([repo restartRequired]) [dict setObject:@YES forKey:@"RestartRequired"];
    if ([repo targetBranch]) [dict setObject:[repo targetBranch] forKey:@"TargetBranch"];
    [repoDicts addObject:dict];
  }
  NSMutableDictionary *args = [NSMutableDictionary dictionaryWithDictionary:@{
    @"Repositories": repoDicts,
    @"DeveloperDirectory": [layout developerDirectory],
    @"SourcesDirectory": [layout sourcesDirectory],
    @"SystemPackages": @(systemPackages),
  }];
  NSString *incomingDeveloperRef = rebuild ? nil
    : [SWSelectionRules incomingDeveloperRefForRepositories:_allCheckedRepositories
                                                   selected:gitRepositories];
  if (incomingDeveloperRef) [args setObject:incomingDeveloperRef forKey:@"IncomingDeveloperRef"];
  NSString *argsPath = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat:@"SoftwareUpdate-run-%d.plist", getpid()]];
  [args writeToFile:argsPath atomically:YES];

  // The repository names are already known, so the "repos" phase's sub-rows
  // do not have to wait for the helper process to report them. A rebuild has
  // no developer phase: nothing is being fetched, so gershwin-developer is
  // just one more repository to compile, and it reports no build step anyway.
  BOOL hasDeveloperPhase = !rebuild &&
    [[[gitRepositories firstObject] name] isEqualToString:@"gershwin-developer"];
  NSArray<SWRepository *> *phase3Repos = hasDeveloperPhase
    ? [gitRepositories subarrayWithRange:NSMakeRange(1, [gitRepositories count] - 1)]
    : gitRepositories;
  // With only the system packages selected the helper stops after them, so
  // listing prerequisites and repositories would leave rows that never run.
  BOOL hasGitPhases = [gitRepositories count] > 0;

  NSMutableArray<SWProgressPhase *> *phases = [NSMutableArray array];
  if (systemPackages) {
    SWProgressPhase *systemPhase = [[SWProgressPhase alloc] init];
    [systemPhase setIdentifier:SWSystemPackagesPhaseIdentifier];
    [systemPhase setTitle:[NSString stringWithFormat:NSLocalizedString(@"Update %@", nil), SWNextBSDRepositoryName]];
    SWProgressItem *item = [[SWProgressItem alloc] init];
    [item setTitle:SWNextBSDRepositoryName];
    [[systemPhase items] addObject:item];
    [phases addObject:systemPhase];
  }
  if (hasDeveloperPhase) {
    SWProgressPhase *developerPhase = [[SWProgressPhase alloc] init];
    [developerPhase setIdentifier:@"developer"];
    [developerPhase setTitle:NSLocalizedString(@"Update gershwin-developer", nil)];
    [phases addObject:developerPhase];
  }
  if (hasGitPhases) {
    SWProgressPhase *prereqsPhase = [[SWProgressPhase alloc] init];
    [prereqsPhase setIdentifier:@"prereqs"];
    [prereqsPhase setTitle:NSLocalizedString(@"Install prerequisites", nil)];
    [phases addObject:prereqsPhase];

    SWProgressPhase *reposPhase = [[SWProgressPhase alloc] init];
    [reposPhase setIdentifier:@"repos"];
    [reposPhase setTitle:rebuild ? NSLocalizedString(@"Rebuild repositories", nil) : NSLocalizedString(@"Update repositories", nil)];
    for (SWRepository *repo in phase3Repos) {
      SWProgressItem *item = [[SWProgressItem alloc] init];
      [item setTitle:[repo name]];
      [[reposPhase items] addObject:item];
    }
    [phases addObject:reposPhase];
  }

  _updateUnitsTotal = (systemPackages ? 1 : 0) + (hasDeveloperPhase ? 1 : 0) +
    (hasGitPhases ? 1 /* prereqs counts as one unit */ : 0) + [phase3Repos count];
  _updateUnitsCompleted = 0;
  _updateResultRows = [NSMutableArray array];
  _updateBootEnvironment = nil;
  _updateStashConflicts = [NSMutableArray array];
  _updateCurrentPhase = nil;
  _updateCurrentPhaseId = nil;
  _updateCurrentItemIndex = NSNotFound;
  _updateWasStopped = NO;
  _updateFatalOccurred = NO;
  _updateFatalAlertShown = NO;

  if (!_progressWindow) {
    _progressWindow = [[SWProgressWindowController alloc] init];
    [_progressWindow setDelegate:self];
  }
  [_progressWindow setPhases:phases];
  [_progressWindow setOverallProgress:0.0];
  [_progressWindow setStatusText:NSLocalizedString(@"Starting…", nil)];
  [[_mainWindow window] orderOut:nil];
  [[_progressWindow window] makeKeyAndOrderFront:nil];

  NSString *executablePath = [[NSBundle mainBundle] executablePath];
  NSMutableArray *sudoArgs = [NSMutableArray arrayWithArray:GWSudoArgPrefix()];
  [sudoArgs addObjectsFromArray:@[executablePath,
                                 rebuild ? @"--rebuild" : @"--run-update",
                                 argsPath]];

  NSTask *task = [[NSTask alloc] init];
  [task setLaunchPath:GWSudoPath()];
  [task setArguments:sudoArgs];

  NSMutableDictionary *env = [[[NSProcessInfo processInfo] environment] mutableCopy];
  [env setObject:@"/System/Library/Tools/SudoAskPass" forKey:@"SUDO_ASKPASS"];
  [env setObject:@"Software Update" forKey:@"ASKPASS_REQUESTER"];
  // apt-get install runs with no tty attached; without these, Debian's
  // debconf/needrestart can try to show an interactive prompt, which never
  // arrives and reads back here as a plain hang (readDataToEndOfFile just
  // waits on stdout that never closes). "-A -E" (see GWSudoArgPrefix)
  // preserves the environment through sudo, so this reaches apt-get even
  // though it is invoked several processes down (sudo -> re-exec'd helper
  // -> GWDebBackend's NSTask), none of which override it.
  [env setObject:@"noninteractive" forKey:@"DEBIAN_FRONTEND"];
  [env setObject:@"a" forKey:@"NEEDRESTART_MODE"];
  [task setEnvironment:env];

  NSPipe *pipe = [NSPipe pipe];
  [task setStandardOutput:pipe];
  _updateTask = task;
  _updateArgsPath = argsPath;
  _updateReadHandle = [pipe fileHandleForReading];

  [[NSNotificationCenter defaultCenter] addObserver:self
                                            selector:@selector(updateOutputAvailable:)
                                                name:NSFileHandleReadCompletionNotification
                                              object:_updateReadHandle];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                            selector:@selector(updateTaskDidTerminate:)
                                                name:NSTaskDidTerminateNotification
                                              object:task];
  [_updateReadHandle readInBackgroundAndNotify];

  @try {
    [task launch];
  } @catch (NSException *exception) {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [[_progressWindow window] orderOut:nil];
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:_updateIsRebuild
      ? NSLocalizedString(@"Software Update could not start the rebuild.", nil)
      : NSLocalizedString(@"Software Update could not start the privileged update.", nil)];
    [alert setInformativeText:[exception reason] ?: @""];
    [alert runModal];
    [self leavePrivilegedRun];
  }
}

// Where to go once a run ends without reaching the completion window. An
// update returns to the main window it came from; a rebuild was started from
// the "up to date" alert, so there is no such window to go back to and the
// app simply quits.
- (void)leavePrivilegedRun
{
  if (_updateIsRebuild) {
    [NSApp terminate:nil];
    return;
  }
  [self returnToMainWindow];
}

- (void)returnToMainWindow
{
  NSMutableArray *withUpdates = [NSMutableArray array];
  for (SWRepository *repo in _allCheckedRepositories) {
    if ([repo hasUpdate]) [withUpdates addObject:repo];
  }
  [self showMainWindowWithUpdates:[withUpdates copy] all:_allCheckedRepositories];
}

#pragma mark - Privileged update run: event stream

- (void)updateOutputAvailable:(NSNotification *)notification
{
  NSData *data = [[notification userInfo] objectForKey:NSFileHandleNotificationDataItem];
  if ([data length] > 0) {
    NSString *chunk = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    for (NSString *line in [chunk componentsSeparatedByString:@"\n"]) {
      if ([line length] > 0) [self handleUpdateEventLine:line];
    }
    [_updateReadHandle readInBackgroundAndNotify];
  }
}

- (void)refreshOverallProgress
{
  float fraction = (float)_updateUnitsCompleted / (float)MAX(_updateUnitsTotal, (NSUInteger)1);
  [_progressWindow setOverallProgress:fraction];
}

// The progress window's phase that REPO:/STEP:/DONE: events of the
// helper's current phase belong to.
- (NSString *)progressPhaseIdentifierForCurrentPhase
{
  for (NSString *identifier in @[@"developer", @"prereqs", SWSystemPackagesPhaseIdentifier]) {
    if ([_updateCurrentPhase isEqualToString:identifier]) return identifier;
  }
  return @"repos";
}

- (void)handleUpdateEventLine:(NSString *)line
{
  if ([line hasPrefix:@"LOG:"]) {
    [_logController appendLog:[[line substringFromIndex:4] stringByAppendingString:@"\n"]];

  } else if ([line hasPrefix:@"PHASE_DONE:"]) {
    NSString *identifier = [line substringFromIndex:11];
    [_progressWindow finishPhaseWithIdentifier:identifier];
    if (![identifier isEqualToString:@"repos"]) {
      _updateUnitsCompleted++;
      [self refreshOverallProgress];
    }

  } else if ([line hasPrefix:@"PHASE:"]) {
    _updateCurrentPhase = [line substringFromIndex:6];
    NSString *headline =
      [_updateCurrentPhase isEqualToString:SWSystemPackagesPhaseIdentifier]
        ? [NSString stringWithFormat:NSLocalizedString(@"Updating %@…", nil), SWNextBSDRepositoryName] :
      [_updateCurrentPhase isEqualToString:@"developer"] ? NSLocalizedString(@"Updating gershwin-developer…", nil) :
      [_updateCurrentPhase isEqualToString:@"prereqs"] ? NSLocalizedString(@"Installing prerequisites…", nil) :
      (_updateIsRebuild ? NSLocalizedString(@"Rebuilding repositories…", nil) : NSLocalizedString(@"Applying updates…", nil));
    [_progressWindow beginPhaseWithIdentifier:_updateCurrentPhase headline:headline];

  } else if ([line hasPrefix:@"PREREQ_MISSING:"]) {
    NSString *joined = [line substringFromIndex:15];
    NSArray *names = [joined length] > 0 ? [joined componentsSeparatedByString:@";"] : @[];
    SWProgressPhase *prereqsPhase = [_progressWindow phaseWithIdentifier:@"prereqs"];
    [[prereqsPhase items] removeAllObjects];
    for (NSString *name in names) {
      SWProgressItem *item = [[SWProgressItem alloc] init];
      [item setTitle:name];
      [[prereqsPhase items] addObject:item];
    }
    [_progressWindow setStatusText:[names count] > 0
      ? [NSString stringWithFormat:NSLocalizedString(@"%lu package%@ to install", nil), (unsigned long)[names count],
          [names count] == 1 ? @"" : @"s"]
      : NSLocalizedString(@"No missing packages", nil)];

  } else if ([line hasPrefix:@"PREREQ_PROGRESS:"]) {
    NSArray *parts = [[line substringFromIndex:17] componentsSeparatedByString:@":"];
    if ([parts count] >= 3) {
      NSUInteger idx = (NSUInteger)[parts[1] integerValue];
      _updateCurrentItemIndex = idx - 1;
      [_progressWindow beginItemAtIndex:idx - 1 inPhaseWithIdentifier:@"prereqs" trailingText:@""];
      [_progressWindow setStatusText:[NSString stringWithFormat:NSLocalizedString(@"Installing %@ (package %@ of %@)", nil),
        parts[0], parts[1], parts[2]]];
    }

  } else if ([line hasPrefix:@"REPO:"]) {
    NSArray *parts = [[line substringFromIndex:5] componentsSeparatedByString:@":"];
    if ([parts count] >= 3) {
      NSUInteger idx = (NSUInteger)[parts[1] integerValue];
      NSString *phaseId = [self progressPhaseIdentifierForCurrentPhase];
      // Remembered so the DONE: event, which carries the repository name but
      // no position, can mark this same row as finished. Without it the row
      // kept the tick the next REPO: gave it, and a repository that had failed
      // was shown as successfully completed.
      _updateCurrentItemIndex = idx - 1;
      _updateCurrentPhaseId = phaseId;
      [_progressWindow beginItemAtIndex:idx - 1 inPhaseWithIdentifier:phaseId trailingText:@""];
      [_progressWindow setStatusText:[phaseId isEqualToString:SWSystemPackagesPhaseIdentifier]
        ? [NSString stringWithFormat:NSLocalizedString(@"Upgrading %@ packages", nil), parts[0]]
        : [NSString stringWithFormat:NSLocalizedString(@"Checking out %@ (repository %@ of %@)", nil),
            parts[0], parts[1], parts[2]]];
    }

  } else if ([line hasPrefix:@"STEP:"]) {
    NSString *verb = [line substringFromIndex:5];
    [_progressWindow setStatusText:verb];
    NSString *phaseId = [self progressPhaseIdentifierForCurrentPhase];
    SWProgressPhase *phase = [_progressWindow phaseWithIdentifier:phaseId];
    NSUInteger runningIndex = NSNotFound;
    for (NSUInteger i = 0; i < [[phase items] count]; i++) {
      if ([[phase items][i] status] == SWProgressItemStatusRunning) runningIndex = i;
    }
    if (runningIndex != NSNotFound) {
      [_progressWindow beginItemAtIndex:runningIndex inPhaseWithIdentifier:phaseId trailingText:verb];
    }

  } else if ([line hasPrefix:@"BOOTENV:"]) {
    _updateBootEnvironment = [line substringFromIndex:8];

  } else if ([line hasPrefix:@"DONE:"]) {
    NSArray *parts = [[line substringFromIndex:5] componentsSeparatedByString:@":"];
    if ([parts count] >= 2) {
      NSString *name = parts[0];
      SWRepositoryUpdateOutcome outcome = (SWRepositoryUpdateOutcome)[parts[1] integerValue];
      NSString *conflictsJoined = ([parts count] >= 3) ? parts[2] : @"";

      SWCompletionResultRow *row = [[SWCompletionResultRow alloc] init];
      [row setRepositoryName:name];
      [row setOutcome:outcome];
      for (SWRepository *repo in _updateRepositories) {
        if ([[repo name] isEqualToString:name]) [row setRestartRequired:[repo restartRequired]];
      }
      // Only the system packages report one, just before their DONE.
      if ([_updateBootEnvironment length] > 0) {
        [row setBootEnvironmentName:_updateBootEnvironment];
        [row setRestartRequired:YES];
        _updateBootEnvironment = nil;
      }
      [_updateResultRows addObject:row];

      // Mark the row in the progress list now, while we still know which row
      // this repository was, instead of leaving it to be swept Done with the
      // rest of the phase at the end - which reported a failed build as a
      // green tick for the remainder of the run.
      [_progressWindow finishItemAtIndex:_updateCurrentItemIndex
                     inPhaseWithIdentifier:_updateCurrentPhaseId
                                outcome:outcome];

      if (outcome == SWRepositoryUpdateOutcomeStashKept) {
        SWStashConflict *conflict = [[SWStashConflict alloc] init];
        [conflict setRepositoryName:name];
        [conflict setRepositoryPath:[[SWCheckoutLayout systemLayout] pathForRepositoryNamed:name]];
        [conflict setConflictedFiles:[conflictsJoined length] > 0
          ? [conflictsJoined componentsSeparatedByString:@";"] : @[]];
        [_updateStashConflicts addObject:conflict];
      }

      if ([_updateCurrentPhase isEqualToString:@"repos"]) {
        _updateUnitsCompleted++;
        [self refreshOverallProgress];
      }
    }

  } else if ([line hasPrefix:@"FATAL:"]) {
    [self handleUpdateFatal:[line substringFromIndex:6]];
  }
}

- (void)handleUpdateFatal:(NSString *)reason
{
  _updateFatalOccurred = YES;
  if ([reason hasPrefix:@"PREREQ:"]) {
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:NSLocalizedString(@"A required package could not be installed.", nil)];
    [alert setInformativeText:[reason substringFromIndex:7]];
    [alert addButtonWithTitle:@"OK"];
    _updateFatalAlertShown = YES;
    [alert runModal];
  } else if ([reason hasPrefix:@"SYSPKG:"]) {
    // Said here rather than only in the completion row, because what did
    // not happen matters as much: no repository was touched.
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:[NSString stringWithFormat:NSLocalizedString(@"%@ could not be updated.", nil), SWNextBSDRepositoryName]];
    [alert setInformativeText:[NSString stringWithFormat:
      NSLocalizedString(@"%@ No repositories were updated, so that nothing is built on a partly upgraded system. "
       @"The log shows what pkg reported.", nil), [reason substringFromIndex:7]]];
    [alert addButtonWithTitle:@"OK"];
    _updateFatalAlertShown = YES;
    [alert runModal];
  } else if ([reason hasPrefix:@"RUNBUSY:"]) {
    // Refused before touching anything, so the whole "could not complete"
    // alert that would normally follow is not wanted - this one says what
    // actually happened and what to do about it.
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:NSLocalizedString(@"Software Update is already running.", nil)];
    [alert setInformativeText:[reason substringFromIndex:8]];
    [alert addButtonWithTitle:@"OK"];
    _updateFatalAlertShown = YES;
    [alert runModal];
  }
  // A REPO: fatal failure already produced its own DONE row with a note
  // (build/install failed); the completion window explains it there.
}

- (void)updateTaskDidTerminate:(NSNotification *)notification
{
  [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:NSFileHandleReadCompletionNotification
                                                  object:_updateReadHandle];
  [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:NSTaskDidTerminateNotification
                                                  object:_updateTask];
  [[NSFileManager defaultManager] removeItemAtPath:_updateArgsPath error:NULL];
  [[_progressWindow window] orderOut:nil];

  [SWStashAlertController presentIfNeededForConflicts:_updateStashConflicts];

  // "Installation complete." implies the run finished; a cancelled run, or
  // one that failed before anything was actually done (no repository even
  // got a DONE row), did not - showing it there would misreport the outcome.
  // A fatal failure that happened after some repositories were already
  // processed still gets the completion window, since it accurately lists
  // what did and did not happen.
  BOOL completelyErroredOut = _updateFatalOccurred && [_updateResultRows count] == 0;
  if (_updateWasStopped || completelyErroredOut) {
    if (_updateWasStopped) {
      NSAlert *alert = [[NSAlert alloc] init];
      [alert setMessageText:_updateIsRebuild ? NSLocalizedString(@"Rebuild stopped.", nil) : NSLocalizedString(@"Update stopped.", nil)];
      [alert setInformativeText:[_updateResultRows count] > 0
        ? (_updateIsRebuild
            ? NSLocalizedString(@"Repositories already rebuilt stay installed.", nil)
            : NSLocalizedString(@"Repositories already finished stay updated.", nil))
        : NSLocalizedString(@"No repositories were changed.", nil)];
      [alert runModal];
    } else if (!_updateFatalAlertShown) {
      NSAlert *alert = [[NSAlert alloc] init];
      [alert setMessageText:_updateIsRebuild
        ? NSLocalizedString(@"Software Update could not complete the rebuild.", nil)
        : NSLocalizedString(@"Software Update could not complete the update.", nil)];
      [alert addButtonWithTitle:@"OK"];
      [alert runModal];
    }
    [self leavePrivilegedRun];
    return;
  }

  if (!_completionWindow) {
    _completionWindow = [[SWCompletionWindowController alloc] init];
    [_completionWindow setDelegate:self];
  }
  [_completionWindow setRebuild:_updateIsRebuild];
  [_completionWindow setResults:_updateResultRows];
  [[_completionWindow window] makeKeyAndOrderFront:nil];
}

#pragma mark - SWProgressWindowControllerDelegate

- (void)progressWindowControllerDidAttemptClose:(SWProgressWindowController *)controller
{
  [self explainThatUpdateIsRunning];
}

- (void)progressWindowControllerDidClickStop:(SWProgressWindowController *)controller
{
  NSAlert *alert = [[NSAlert alloc] init];
  if (_updateIsRebuild) {
    // Nothing is being checked out or stashed, so there is no rollback to
    // promise - only the repository mid-build is left half-written.
    [alert setMessageText:NSLocalizedString(@"Stop rebuilding?", nil)];
    [alert setInformativeText:
      NSLocalizedString(@"The repository currently being built will be left as it is. Repositories already rebuilt stay installed.", nil)];
  } else {
    [alert setMessageText:NSLocalizedString(@"Stop updating?", nil)];
    [alert setInformativeText:
      NSLocalizedString(@"The repository currently being updated will be rolled back. Repositories already finished stay updated.", nil)];
  }
  [alert addButtonWithTitle:NSLocalizedString(@"Stop", nil)];
  [alert addButtonWithTitle:NSLocalizedString(@"Continue", nil)];
  if ([alert runModal] == NSAlertFirstButtonReturn) {
    _updateWasStopped = YES;
    [_updateTask terminate];
  }
}

#pragma mark - SWCompletionWindowControllerDelegate

- (void)completionWindowControllerDidClickRestart:(SWCompletionWindowController *)controller
{
  [[NSUserDefaults standardUserDefaults] setObject:[NSDate date] forKey:@"LastUpdateDate"];
  [self restartSession];
}

- (void)completionWindowControllerDidClickLaterOrQuit:(SWCompletionWindowController *)controller
{
  [[NSUserDefaults standardUserDefaults] setObject:[NSDate date] forKey:@"LastUpdateDate"];
  [NSApp terminate:nil];
}


// A full OS reboot, the same commands Menu.app's SystemActions tries (in
// order): systemd's systemctl, then the BSD/Linux reboot binary, then
// shutdown -r as a last resort. Deliberately independent of SystemActions
// itself, which lives inside Menu.app rather than a shared framework and
// also orchestrates asking every other app to quit first - more than this
// one-shot action after an update needs, and not worth the risk of
// refactoring a live desktop component's power-action code for it.
- (void)restartSession
{
  NSArray<NSArray<NSString *> *> *candidates = @[
    @[@"systemctl", @"reboot"],
    @[@"/sbin/reboot"],
    @[@"/usr/sbin/reboot"],
    @[@"/sbin/shutdown", @"-r", @"now"],
  ];
  for (NSArray<NSString *> *candidate in candidates) {
    NSString *launchPath = [candidate count] > 1 ? @"/usr/bin/env" : candidate[0];
    NSArray *arguments = [candidate count] > 1 ? candidate : @[];
    if ([candidate count] > 1) {
      // "systemctl reboot" via env so $PATH resolves it regardless of distro layout.
      launchPath = @"/usr/bin/env";
      arguments = candidate;
    }
    if (![[NSFileManager defaultManager] fileExistsAtPath:candidate[0]] && [candidate count] == 1) {
      continue; // a bare absolute path that does not exist on this system
    }
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:launchPath];
    [task setArguments:arguments];
    @try {
      [task launch];
      [NSApp terminate:nil];
      return;
    } @catch (NSException *exception) {
      continue; // try the next candidate
    }
  }

  NSAlert *alert = [[NSAlert alloc] init];
  [alert setMessageText:NSLocalizedString(@"Software Update could not restart your computer.", nil)];
  [alert setInformativeText:NSLocalizedString(@"Restart it yourself to finish updating.", nil)];
  [alert runModal];
  [NSApp terminate:nil];
}

- (void)mainWindowControllerDidClickQuit:(SWMainWindowController *)controller
{
  [NSApp terminate:nil];
}

@end
