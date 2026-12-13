/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "Controllers/SWAppDelegate.h"
#import "Models/SWRepository.h"
#import "Models/SWCheckoutLayout.h"
#import "Models/SWGitTool.h"
#import "Models/SWRepositoryUpdater.h"
#import "Models/SWPrerequisitesInstaller.h"
#import "Models/SWRunGuard.h"
#import "Models/SWSystemPackages.h"
#include <string.h>

// There is no main nib (NSMainNibFile is empty), so NSApplicationMain would
// never wire up a delegate; set it up by hand instead, matching OnDemand.
static SWAppDelegate *gDelegate = nil;

// Core repositories: if one of these (or gershwin-developer/-system) fails,
// everything after it is built against a tree that may not even compile, so
// the whole run stops rather than limping on. Matches the spec's "For
// gershwin-developer, gershwin-system or a core library, stop the whole run".
static BOOL isCoreRepository(NSString *name)
{
  static NSSet *coreNames = nil;
  if (!coreNames) {
    coreNames = [NSSet setWithArray:@[
      @"gershwin-developer", @"gershwin-system", @"tools-make", @"libobjc2",
      @"libs-base", @"libs-gui", @"libs-back",
    ]];
  }
  return [coreNames containsObject:name];
}

static void emitLog(NSString *line)
{
  printf("LOG:%s\n", [line UTF8String]);
  fflush(stdout);
}

// Runs one repository through the updater and emits its REPO/STEP/DONE
// events. Returns the outcome so the caller can decide whether a core
// failure must stop the whole run.
static SWRepositoryUpdateOutcome runOneRepository(SWRepositoryUpdater *updater,
                                                    NSDictionary *repoDict,
                                                    NSUInteger index,
                                                    NSUInteger total)
{
  SWRepository *repo = [[SWRepository alloc] initWithPlistEntry:repoDict];
  NSString *targetBranch = [repoDict objectForKey:@"TargetBranch"];

  printf("REPO:%s:%lu:%lu\n", [[repo name] UTF8String], (unsigned long)index, (unsigned long)total);
  fflush(stdout);

  SWRepositoryUpdateOutcome outcome = [updater updateRepository:repo
                                                     targetBranch:targetBranch
                                                      stepHandler:^(NSString *verb) {
    printf("STEP:%s\n", [verb UTF8String]);
    fflush(stdout);
  }];

  NSString *conflicts = @"";
  if (outcome == SWRepositoryUpdateOutcomeStashKept) {
    conflicts = [[updater conflictedPathsForRepositoryNamed:[repo name]] componentsJoinedByString:@";"];
  }
  printf("DONE:%s:%ld:%s\n", [[repo name] UTF8String], (long)outcome, [conflicts UTF8String]);
  fflush(stdout);

  return outcome;
}

static void emitPrerequisitesFatal(NSString *reason)
{
  printf("FATAL:PREREQ:%s\n", [reason UTF8String]);
  fflush(stdout);
}

// Phase 2 of the update run, and phase 1 of a rebuild: install the OS
// packages the checked-out code needs, once per run, from the list in
// gershwin-developer's Library/OSSupport. incomingRef, when given, names a
// fetched gershwin-developer version this run does not apply; what its list
// adds is installed too (see SWPrerequisitesInstaller -incomingPackageList).
// Emits the same events either way. Returns NO (after emitting FATAL:) if
// the install failed, which stops the run before anything else is touched.
static BOOL runPrerequisitesPhase(SWCheckoutLayout *layout, NSString *incomingRef)
{
  printf("PHASE:prereqs\n"); fflush(stdout);
  SWPrerequisitesInstaller *installer =
    [[SWPrerequisitesInstaller alloc] initWithOSSupportDirectory:[layout osSupportDirectory]
                                                    packageManager:nil
                                                     osIdentifier:nil];
  [installer setLogHandler:^(NSString *line) {
    emitLog(line);
  }];

  if (incomingRef && [installer osIdentifier]) {
    NSString *listPath = [SWCheckoutLayout packageListPathForOSIdentifier:[installer osIdentifier]];
    SWGitTool *developerGit = [[SWGitTool alloc] initWithRepositoryPath:[layout developerDirectory]];
    [developerGit setLogHandler:^(NSString *line) { emitLog(line); }];
    NSString *incomingList = [developerGit textOfFileAtRef:incomingRef path:listPath];
    if (!incomingList) {
      // Without it a repository updated now may need a package nobody
      // installs, and the build fails much later with a missing header.
      emitPrerequisitesFatal([NSString stringWithFormat:
        @"Couldn't read %@ from gershwin-developer's %@.", listPath, incomingRef]);
      return NO;
    }
    emitLog([NSString stringWithFormat:
      @"Also installing what %@ in gershwin-developer's %@ lists, which this run does not apply.",
      listPath, incomingRef]);
    [installer setIncomingPackageList:incomingList];
  }
  NSArray *missing = [installer missingPackages];
  printf("PREREQ_MISSING:%s\n", [[missing componentsJoinedByString:@";"] UTF8String]);
  fflush(stdout);

  NSError *prereqError = nil;
  BOOL prereqsOK = [installer installMissingPackagesWithProgress:
    ^(NSString *packageName, NSUInteger index, NSUInteger total) {
      printf("PREREQ_PROGRESS:%s:%lu:%lu\n", [packageName UTF8String],
             (unsigned long)index, (unsigned long)total);
      fflush(stdout);
    } error:&prereqError];
  if (!prereqsOK) {
    emitPrerequisitesFatal([prereqError localizedDescription] ?: @"prerequisite install failed");
    return NO;
  }
  printf("PHASE_DONE:prereqs\n"); fflush(stdout);
  return YES;
}

// Phase 0 of the update run, when the system packages item was selected:
// "pkg update" and "pkg upgrade -y" on the NextBSD repository. It goes
// before any git work so the repositories are then built on the upgraded
// system, and a failure stops
// the whole run: building against a half-upgraded base system would leave
// both broken. Emits the item's REPO/DONE pair like a repository, so the
// progress and completion windows need no special row for it.
static BOOL runSystemPackagesPhase(SWRepositoryUpdater *updater)
{
  const char *name = [SWNextBSDRepositoryName UTF8String];
  printf("PHASE:%s\n", [SWSystemPackagesPhaseIdentifier UTF8String]);
  printf("REPO:%s:1:1\n", name);
  fflush(stdout);

  SWSystemPackageUpgrader *upgrader = [[SWSystemPackageUpgrader alloc]
    initWithCommandRunner:^int(NSString *launchPath, NSArray<NSString *> *arguments,
                               NSDictionary<NSString *, NSString *> *environment,
                               void (^lineHandler)(NSString *line)) {
      return [updater runCommand:launchPath arguments:arguments
                     environment:environment lineHandler:lineHandler];
    }
               logHandler:^(NSString *line) { emitLog(line); }];
  NSString *error = nil;
  BOOL upgraded = [upgrader upgradeWithStepHandler:^(NSString *verb) {
    printf("STEP:%s\n", [verb UTF8String]);
    fflush(stdout);
  } error:&error];

  if (upgraded && [upgrader installedBootEnvironment]) {
    printf("BOOTENV:%s\n", [[upgrader installedBootEnvironment] UTF8String]);
  }
  printf("DONE:%s:%ld:\n", name,
         (long)(upgraded ? SWRepositoryUpdateOutcomeUpdated : SWRepositoryUpdateOutcomeInstallFailed));
  if (!upgraded) {
    printf("FATAL:SYSPKG:%s\n", [error UTF8String]);
    fflush(stdout);
    return NO;
  }
  printf("PHASE_DONE:%s\n", [SWSystemPackagesPhaseIdentifier UTF8String]);
  fflush(stdout);
  return YES;
}

// Refuses to start when another run is already going. Two runs building
// /Developer at once configure the same tree simultaneously and corrupt each
// other, which is not a theoretical hazard: it produced a "C compiler cannot
// create executables" failure on the test box that took a while to read as
// concurrency rather than as a broken compiler.
static BOOL claimTheRun(void)
{
  NSString *busyReason = nil;
  if ([SWRunGuard acquireRunLockWithReason:&busyReason]) return YES;

  printf("FATAL:RUNBUSY:%s\n", [busyReason UTF8String]);
  fflush(stdout);
  return NO;
}

// Runs as root (started by the GUI via SUDO_ASKPASS + sudo -A): reads the
// list of selected repositories and OS-support locations from a plist and
// performs the whole update run - gershwin-developer first, then
// prerequisites, then every other selected repository in order - printing
// one line per event to stdout for the GUI to read back over the pipe it
// launched this process with. Never talks to the display.
static int runPrivilegedUpdate(NSString *argsPath)
{
  NSDictionary *args = [NSDictionary dictionaryWithContentsOfFile:argsPath];
  NSMutableArray *repoDicts = [[args objectForKey:@"Repositories"] mutableCopy];
  NSString *developerDirectory = [args objectForKey:@"DeveloperDirectory"];
  NSString *sourcesDirectory = [args objectForKey:@"SourcesDirectory"];
  NSString *incomingDeveloperRef = [args objectForKey:@"IncomingDeveloperRef"];
  BOOL systemPackages = [[args objectForKey:@"SystemPackages"] boolValue];

  if ((![repoDicts count] && !systemPackages) || !developerDirectory || !sourcesDirectory) {
    printf("FATAL:Malformed update arguments\n");
    fflush(stdout);
    return 1;
  }
  if (!claimTheRun()) return 1;

  SWCheckoutLayout *layout = [[SWCheckoutLayout alloc] initWithDeveloperDirectory:developerDirectory
                                                                 sourcesDirectory:sourcesDirectory];
  SWRepositoryUpdater *updater = [[SWRepositoryUpdater alloc] initWithCheckoutLayout:layout
                                                                          logHandler:^(NSString *line) {
    emitLog(line);
  }];

  if (systemPackages && !runSystemPackagesPhase(updater)) return 1;
  // Only the system packages were selected: there is no checked-out code
  // whose prerequisites would need installing.
  if (![repoDicts count]) return 0;

  // Phase 1: gershwin-developer, if it was selected (always first in list
  // order, per Repositories.csv - never re-sorted).
  if ([[[repoDicts firstObject] objectForKey:@"Name"] isEqualToString:SWDeveloperRepositoryName]) {
    printf("PHASE:developer\n"); fflush(stdout);
    NSDictionary *developerDict = repoDicts[0];
    [repoDicts removeObjectAtIndex:0];

    SWRepositoryUpdateOutcome outcome = runOneRepository(updater, developerDict, 1, 1);
    if (outcome != SWRepositoryUpdateOutcomeUpdated && outcome != SWRepositoryUpdateOutcomeStashKept) {
      printf("FATAL:REPO:gershwin-developer failed to update\n"); fflush(stdout);
      return 1;
    }
    printf("PHASE_DONE:developer\n"); fflush(stdout);
    // Its checkout now has the incoming package list itself.
    incomingDeveloperRef = nil;
  }

  // Phase 2: prerequisites.
  if (!runPrerequisitesPhase(layout, incomingDeveloperRef)) return 1;

  // Phase 3: every other selected repository (pinned upstream libraries,
  // then Gershwin repositories), in the order Repositories.csv lists them.
  printf("PHASE:repos\n"); fflush(stdout);
  NSUInteger total = [repoDicts count];
  NSUInteger index = 0;
  for (NSDictionary *repoDict in repoDicts) {
    index++;
    SWRepositoryUpdateOutcome outcome = runOneRepository(updater, repoDict, index, total);

    NSString *name = [repoDict objectForKey:@"Name"];
    BOOL fatalFailure = isCoreRepository(name) &&
      outcome != SWRepositoryUpdateOutcomeUpdated && outcome != SWRepositoryUpdateOutcomeStashKept;
    if (fatalFailure) {
      printf("FATAL:REPO:%s failed to update\n", [name UTF8String]); fflush(stdout);
      return 1;
    }
  }
  printf("PHASE_DONE:repos\n"); fflush(stdout);

  return 0;
}

// The "Rebuild" action: the same privileged shape as the update run, but no
// git at all. Every listed repository is built from the working copy as it
// stands and installed, in Repositories.csv order, so the result matches what
// is on disk rather than what is on a remote. Emits exactly the same event
// vocabulary, which is why the GUI needs no separate window or parser for it.
static int runPrivilegedRebuild(NSString *argsPath)
{
  NSDictionary *args = [NSDictionary dictionaryWithContentsOfFile:argsPath];
  NSArray *repoDicts = [args objectForKey:@"Repositories"];
  NSString *developerDirectory = [args objectForKey:@"DeveloperDirectory"];
  NSString *sourcesDirectory = [args objectForKey:@"SourcesDirectory"];

  if (![repoDicts count] || !developerDirectory || !sourcesDirectory) {
    printf("FATAL:Malformed rebuild arguments\n");
    fflush(stdout);
    return 1;
  }
  if (!claimTheRun()) return 1;

  SWCheckoutLayout *layout = [[SWCheckoutLayout alloc] initWithDeveloperDirectory:developerDirectory
                                                                 sourcesDirectory:sourcesDirectory];
  SWRepositoryUpdater *updater = [[SWRepositoryUpdater alloc] initWithCheckoutLayout:layout
                                                                          logHandler:^(NSString *line) {
    emitLog(line);
  }];

  // A rebuild compiles what is checked out, so only that list applies.
  if (!runPrerequisitesPhase(layout, nil)) return 1;

  printf("PHASE:repos\n"); fflush(stdout);
  NSUInteger total = [repoDicts count];
  NSUInteger index = 0;
  for (NSDictionary *repoDict in repoDicts) {
    index++;
    SWRepository *repo = [[SWRepository alloc] initWithPlistEntry:repoDict];
    NSString *name = [repo name];

    printf("REPO:%s:%lu:%lu\n", [name UTF8String],
           (unsigned long)index, (unsigned long)total);
    fflush(stdout);

    SWRepositoryUpdateOutcome outcome = [updater rebuildRepository:repo
                                                        stepHandler:^(NSString *verb) {
      printf("STEP:%s\n", [verb UTF8String]);
      fflush(stdout);
    }];

    // No stash and no checkout, so there is no "kept in stash" outcome here.
    printf("DONE:%s:%ld:\n", [name UTF8String], (long)outcome);
    fflush(stdout);

    // A core repository that will not build leaves the ones after it being
    // compiled against headers that no longer match, so stop the whole run -
    // the same rule the update path uses.
    if (isCoreRepository(name) && outcome != SWRepositoryUpdateOutcomeUpdated) {
      printf("FATAL:REPO:%s failed to rebuild\n", [name UTF8String]);
      fflush(stdout);
      return 1;
    }
  }
  printf("PHASE_DONE:repos\n"); fflush(stdout);

  return 0;
}

int main(int argc, const char *argv[])
{
  if (argc >= 3 && strcmp(argv[1], "--run-update") == 0) {
    NSString *argsPath = [NSString stringWithUTF8String:argv[2]];
    int status = runPrivilegedUpdate(argsPath);
    return status;
  }

  if (argc >= 3 && strcmp(argv[1], "--rebuild") == 0) {
    NSString *argsPath = [NSString stringWithUTF8String:argv[2]];
    int status = runPrivilegedRebuild(argsPath);
    return status;
  }

  [NSApplication sharedApplication];
  gDelegate = [[SWAppDelegate alloc] init];
  [[NSApplication sharedApplication] setDelegate:gDelegate];
  [[NSApplication sharedApplication] run];
  return 0;
}
