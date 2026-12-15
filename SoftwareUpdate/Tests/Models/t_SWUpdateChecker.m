/* t_SWUpdateChecker.m - ObjectTesting coverage for SWUpdateChecker, against
 * real scratch git repositories (branched + pinned) with an injected
 * (non-networked) GitHub build-status client.
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SWRepository.h"
#import "SWRepositoryList.h"
#import "SWUpdateChecker.h"
#import "SWCheckoutLayout.h"
#include <stdlib.h>
#include <unistd.h>

static void runShell(NSString *cmd)
{
  system([cmd UTF8String]);
}

static NSString *shellOutput(NSString *cmd)
{
  FILE *f = popen([cmd UTF8String], "r");
  if (!f) return @"";
  char buf[256] = {0};
  fgets(buf, sizeof(buf), f);
  pclose(f);
  NSString *s = [NSString stringWithUTF8String:buf];
  return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *base = [NSString stringWithFormat:@"/tmp/sw-checker-test-%d", getpid()];
  NSString *originDir = [base stringByAppendingPathComponent:@"origin"];
  NSString *sourcesDir = [base stringByAppendingPathComponent:@"Sources"];
  runShell([NSString stringWithFormat:@"rm -rf %@ && mkdir -p %@ %@", base, originDir, sourcesDir]);

  /* --- libobjc2: an upstream library whose pin is about to advance --- */
  NSString *originLibobjc2 = [originDir stringByAppendingPathComponent:@"libobjc2"];
  NSString *workLibobjc2 = [sourcesDir stringByAppendingPathComponent:@"libobjc2"];
  runShell([NSString stringWithFormat:
    @"git init -q -b main %@ && cd %@ && git config user.email t@x.invalid && "
     "git config user.name T && echo a > f.txt && git add f.txt && git commit -q -m A",
    originLibobjc2, originLibobjc2]);
  runShell([NSString stringWithFormat:@"git clone -q %@ %@", originLibobjc2, workLibobjc2]);
  runShell([NSString stringWithFormat:
    @"cd %@ && echo b >> f.txt && git commit -q -am B", originLibobjc2]);
  NSString *newPinSha = shellOutput([NSString stringWithFormat:@"cd %@ && git rev-parse HEAD", originLibobjc2]);

  /* --- gershwin-workspace: an ordinary Gershwin repo, two commits behind --- */
  NSString *originWorkspace = [originDir stringByAppendingPathComponent:@"gershwin-workspace"];
  NSString *workWorkspace = [sourcesDir stringByAppendingPathComponent:@"gershwin-workspace"];
  runShell([NSString stringWithFormat:
    @"git init -q -b main %@ && cd %@ && git config user.email t@x.invalid && "
     "git config user.name T && echo a > f.txt && git add f.txt && git commit -q -m first",
    originWorkspace, originWorkspace]);
  runShell([NSString stringWithFormat:@"git clone -q %@ %@", originWorkspace, workWorkspace]);
  runShell([NSString stringWithFormat:
    @"cd %@ && echo b >> f.txt && git commit -q -am second && "
     "echo c >> f.txt && git commit -q -am third", originWorkspace]);

  /* --- gershwin-developer: declares libobjc2's incoming pin --- */
  NSString *originDeveloper = [originDir stringByAppendingPathComponent:@"gershwin-developer"];
  // Outside Sources on purpose: /Developer is the gershwin-developer checkout,
  // and a stale copy in Sources must not be where the incoming pins come from.
  NSString *workDeveloper = [base stringByAppendingPathComponent:@"Developer"];
  NSString *csv = [NSString stringWithFormat:
    @"Name,URL,Pin,RestartRequired\n"
     "gershwin-workspace,u,,\n"
     "libobjc2,u,%@,\n", newPinSha];
  runShell([NSString stringWithFormat:
    @"git init -q -b main %@ && cd %@ && git config user.email t@x.invalid && "
     "git config user.name T && mkdir -p Library && printf '%@' > Library/Repositories.csv && "
     "git add Library/Repositories.csv && git commit -q -m csv",
    originDeveloper, originDeveloper, csv]);
  runShell([NSString stringWithFormat:@"git clone -q %@ %@", originDeveloper, workDeveloper]);

  /* --- build the repository list and run the checker --- */
  NSArray *entries = @[
    [[SWRepository alloc] initWithPlistEntry:@{@"Name": @"gershwin-developer", @"URL": @"u"}],
    [[SWRepository alloc] initWithPlistEntry:@{@"Name": @"libobjc2", @"URL": @"u", @"Pin": @"stale"}],
    [[SWRepository alloc] initWithPlistEntry:@{@"Name": @"gershwin-workspace", @"URL": @"u"}],
  ];

  // Every URL the build status client is asked for, in order.
  NSMutableArray *statusURLs = [NSMutableArray array];
  SWGitHubBuildStatus *buildStatus = [[SWGitHubBuildStatus alloc] initWithFetcher:^NSData *(NSURL *url) {
    @synchronized (statusURLs) { [statusURLs addObject:[url absoluteString]]; }
    return [@"{\"total_count\":1,\"check_runs\":[{\"status\":\"completed\",\"conclusion\":\"success\"}]}"
             dataUsingEncoding:NSUTF8StringEncoding];
  }];

  SWCheckoutLayout *layout = [[SWCheckoutLayout alloc] initWithDeveloperDirectory:workDeveloper
                                                                   sourcesDirectory:sourcesDir];
  SWUpdateChecker *checker = [[SWUpdateChecker alloc] initWithCheckoutLayout:layout
                                                                useDevBranch:NO
                                                              gitToolFactory:nil
                                                           buildStatusClient:buildStatus
                                                                  logHandler:nil];

  __block NSArray *result = nil;
  __block BOOL reachableResult = NO;
  __block NSUInteger progressCalls = 0;
  [checker checkRepositories:entries
                stopRequested:nil
                     progress:^(SWRepository *r, NSUInteger i, NSUInteger t) { progressCalls++; }
                   completion:^(NSArray *repositoriesWithUpdates, BOOL anyReachable) {
    // completion's array is an ARC +1 temporary from SWUpdateChecker.m; this
    // test file is MRC (Testing.h's PASS macros retain/release manually), so
    // it must retain across the ARC/MRC boundary to keep it alive past this
    // call - a plain assignment here would leave a dangling pointer.
    result = [repositoriesWithUpdates retain];
    reachableResult = anyReachable;
  }];

  /* Fail fast: what the server says about the build of a branch is asked
   * before anything is fetched, by the name of the branch, which needs no
   * fetch to know; only after that does the check look for changes. */
  {
    BOOL byBranch = NO;
    for (NSString *u in statusURLs)
      if ([u containsString:@"/gershwin-workspace/actions?query=branch%3Amain"]) byBranch = YES;
    PASS(byBranch, "the Actions page of the branch is asked about its tip before the fetch");
  }
  PASS(progressCalls == 3, "progress is reported once per repository");
  PASS(reachableResult, "at least one repository was reachable");
  PASS([checker localFailureReason] == nil,
       "a check that reached its remotes reports no local failure");
  PASS(result != nil, "completion received a result array");
  PASS([result count] == 2, "gershwin-developer has nothing to install; the other two do");

  SWRepository *libobjc2Result = nil, *workspaceResult = nil;
  for (SWRepository *r in result) {
    if ([[r name] isEqualToString:@"libobjc2"]) libobjc2Result = r;
    if ([[r name] isEqualToString:@"gershwin-workspace"]) workspaceResult = r;
  }

  PASS(libobjc2Result != nil, "libobjc2 is included: its pin advanced");
  PASS([libobjc2Result pinAdvanced], "libobjc2's pinAdvanced flag is set");
  PASS_EQUAL([libobjc2Result pin], newPinSha, "libobjc2's pin is updated to the incoming value");
  PASS([libobjc2Result selected], "an advanced pin with no build-status concept is selected by default");

  PASS(workspaceResult != nil, "gershwin-workspace is included: it has new commits");
  PASS([workspaceResult commitCount] == 2, "gershwin-workspace shows both new commits");
  PASS([workspaceResult isReachable], "a repository whose fetch succeeded is reachable");
  PASS_EQUAL([workspaceResult targetBranch], @"main", "gershwin-workspace's target branch is main");
  PASS([workspaceResult buildStatus] == SWBuildStatusPassed,
       "gershwin-workspace's build status comes from the injected GitHub client");
  PASS([workspaceResult selected], "a passed-build repository with new commits is selected by default");

  /* --- a repository whose fetch cannot work is reported, not read as
         "no updates" --------------------------------------------------------- */
  {
    // A real repository whose origin cannot be reached, so its fetch fails for
    // a reason that has nothing to do with permissions. The point of the case
    // is what the checker does with a failed fetch: origin/<branch> never
    // moves, so every HEAD..origin/<branch> comes back empty, and a checker
    // that carried on would report the repository as having no updates - the
    // claim this case exists to rule out.
    //
    // A permission failure would be the case seen on the box, but it no longer
    // reaches this path: SWGitTool now sends a repository whose object database
    // is not writable through sudo, so its fetch succeeds instead of failing.
    // (That routing is covered where it belongs, by t_SWGitTool's elevation
    // cases.) A headless test must not ask for a password either.
    NSString *workBlocked = [sourcesDir stringByAppendingPathComponent:@"gershwin-blocked"];
    runShell([NSString stringWithFormat:@"cp -R %@ %@", workWorkspace, workBlocked]);
    runShell([NSString stringWithFormat:@"cd %@ && git remote set-url origin %@",
      workBlocked, [originDir stringByAppendingPathComponent:@"no-such-remote.git"]]);

    SWRepository *blocked = [[SWRepository alloc] initWithPlistEntry:@{@"Name": @"gershwin-blocked", @"URL": @"u"}];
    __block SWRepository *checked = [blocked retain];
    __block NSArray *blockedResult = nil;
    SWUpdateChecker *blockedChecker = [[SWUpdateChecker alloc] initWithCheckoutLayout:layout
                                                                         useDevBranch:NO
                                                                       gitToolFactory:nil
                                                                    buildStatusClient:buildStatus
                                                                           logHandler:nil];
    [blockedChecker checkRepositories:@[blocked]
                       stopRequested:nil
                            progress:nil
                          completion:^(NSArray *withUpdates, BOOL anyReachable) {
      (void)anyReachable;
      blockedResult = [[withUpdates retain] autorelease];
    }];
    PASS(![checked isReachable], "a repository whose fetch failed is not reachable");
    PASS([[checked unreachableReason] hasPrefix:@"Couldn't fetch:"],
         "the failure names the fetch rather than saying only \"couldn't check\"");
    PASS([[checked unreachableReason] rangeOfString:@"no-such-remote"].location != NSNotFound,
         "git's own complaint about the remote survives into the reason");
    PASS([checked commitCount] == 0,
         "no commit count is claimed for a repository that was never fetched");
    PASS(![checked selected], "a repository that could not be checked is not selected for update");
    PASS([blockedResult count] == 0,
         "a failed fetch does not report the repository as having an update");
    [checked release];
  }

  /* --- shallow clones, as the live images check them out ---
   * Every repository is cloned with --depth 1 (file:// so git really does
   * that), so only the branch it was cloned from is there. The pin libobjc2
   * advances to is on no branch the clone fetches, as an upstream commit
   * behind its branch tip is not; allowReachableSHA1InWant stands in for
   * GitHub, which lets a client fetch such a commit by its id. */
  {
    NSString *sBase = [base stringByAppendingPathComponent:@"shallow"];
    NSString *sOrigin = [sBase stringByAppendingPathComponent:@"origin"];
    NSString *sSources = [sBase stringByAppendingPathComponent:@"Sources"];
    runShell([NSString stringWithFormat:@"mkdir -p %@ %@", sOrigin, sSources]);

    NSString *oLib = [sOrigin stringByAppendingPathComponent:@"libobjc2"];
    runShell([NSString stringWithFormat:
      @"git init -q -b main %@ && cd %@ && git config user.email t@x.invalid && "
       "git config user.name T && git config uploadpack.allowReachableSHA1InWant true && "
       "echo a > f.txt && git add f.txt && git commit -q -m A && "
       "git clone -q --depth 1 file://%@ %@/libobjc2 && "
       "git checkout -q -b side && echo b >> f.txt && git commit -q -am B && "
       "git checkout -q main && echo c >> f.txt && git commit -q -am C",
      oLib, oLib, oLib, sSources]);
    NSString *sidePin = shellOutput([NSString stringWithFormat:@"git -C %@ rev-parse side", oLib]);

    NSString *oWs = [sOrigin stringByAppendingPathComponent:@"gershwin-workspace"];
    // The clone is told its origin is on GitHub (what the compare API is
    // asked about) while git still fetches from the local repository.
    NSString *wsRemote = @"https://github.com/gershwin-desktop/gershwin-workspace.git";
    runShell([NSString stringWithFormat:
      @"git init -q -b main %@ && cd %@ && git config user.email t@x.invalid && "
       "git config user.name T && echo a > f.txt && git add f.txt && git commit -q -m first && "
       "git branch dev && git clone -q --depth 1 -b dev file://%@ %@/gershwin-workspace && "
       "git -C %@/gershwin-workspace remote set-url origin %@ && "
       "git -C %@/gershwin-workspace config url.file://%@.insteadOf %@ && "
       "echo b >> f.txt && git commit -q -am second",
      oWs, oWs, oWs, sSources, sSources, wsRemote, sSources, oWs, wsRemote]);

    NSString *oDev = [sOrigin stringByAppendingPathComponent:@"gershwin-developer"];
    NSString *sCsv = [NSString stringWithFormat:
      @"Name,URL,Pin,RestartRequired\n"
       "gershwin-workspace,u,,\n"
       "libobjc2,u,%@,\n", sidePin];
    runShell([NSString stringWithFormat:
      @"git init -q -b main %@ && cd %@ && git config user.email t@x.invalid && "
       "git config user.name T && mkdir -p Library && printf '%@' > Library/Repositories.csv && "
       "git add Library/Repositories.csv && git commit -q -m csv && "
       "git clone -q --depth 1 file://%@ %@/Developer",
      oDev, oDev, sCsv, oDev, sBase]);

    SWRepository *sLib = [[SWRepository alloc] initWithPlistEntry:
      @{@"Name": @"libobjc2", @"URL": @"u", @"Pin": @"stale"}];
    SWRepository *sWs = [[SWRepository alloc] initWithPlistEntry:
      @{@"Name": @"gershwin-workspace", @"URL": @"u"}];
    NSArray *sEntries = @[
      [[[SWRepository alloc] initWithPlistEntry:@{@"Name": @"gershwin-developer", @"URL": @"u"}] autorelease],
      sLib, sWs];
    SWCheckoutLayout *sLayout = [[[SWCheckoutLayout alloc]
      initWithDeveloperDirectory:[sBase stringByAppendingPathComponent:@"Developer"]
                sourcesDirectory:sSources] autorelease];
    // A shallow clone is not asked to count what is new: GitHub is, and
    // answers with the real number (here 7 where git would say thousands).
    NSMutableArray *compareURLs = [NSMutableArray array];
    SWGitHubBuildStatus *sStatus = [[SWGitHubBuildStatus alloc] initWithFetcher:^NSData *(NSURL *url) {
      NSString *u = [url absoluteString];
      if ([u rangeOfString:@"/compare/"].location == NSNotFound) {
        return [@"{\"total_count\":0,\"check_runs\":[]}" dataUsingEncoding:NSUTF8StringEncoding];
      }
      @synchronized (compareURLs) { [compareURLs addObject:u]; }
      return [@"{\"ahead_by\":7,\"commits\":[{\"sha\":\"0123456789abcdef0123456789abcdef01234567\","
               "\"commit\":{\"message\":\"second\\n\\nbody\",\"author\":{\"date\":\"2026-12-15T10:00:00Z\"}}}]}"
               dataUsingEncoding:NSUTF8StringEncoding];
    }];
    SWUpdateChecker *sChecker = [[SWUpdateChecker alloc] initWithCheckoutLayout:sLayout
                                                                   useDevBranch:NO
                                                                 gitToolFactory:nil
                                                              buildStatusClient:sStatus
                                                                     logHandler:nil];
    [sChecker checkRepositories:sEntries stopRequested:nil progress:nil
                     completion:^(NSArray *withUpdates, BOOL anyReachable) { (void)withUpdates; (void)anyReachable; }];

    PASS([sLib isReachable], "a pin a shallow clone does not have is fetched rather than given up on");
    PASS([sLib pinAdvanced], "and the advanced pin is reported");
    PASS_EQUAL([sLib pin], sidePin, "as the commit the incoming Repositories.csv names");

    PASS([sWs isReachable], "a clone of dev alone is checked");
    PASS_EQUAL([sWs targetBranch], @"main",
               "against origin's default branch, which that clone never fetched");
    PASS([sWs hasUpdate], "and the default branch's tip is offered");
    PASS([sWs commitCount] == 7, "the number of new commits is the one GitHub gave");
    PASS_EQUAL([[[sWs commits] firstObject] subject], @"second", "the list comes from GitHub, subject only");
    PASS_EQUAL([[[sWs commits] firstObject] date], @"2026-12-15", "with the date of the commit");
    PASS([compareURLs count] == 1 &&
         [[compareURLs firstObject] hasPrefix:@"https://api.github.com/repos/gershwin-desktop/gershwin-workspace/compare/"],
         "the compare API is asked about the clone's own repository");
    PASS([sWs hasDevBranch], "the dev branch is still known");

    [sChecker recomputeTargetBranchForRepositories:sEntries useDevBranch:YES];
    PASS_EQUAL([sWs targetBranch], @"dev", "switching the channel to dev targets dev again");
    [sChecker release];
    [sStatus release];
    [sLib release];
    [sWs release];
  }

  [result release];
  runShell([NSString stringWithFormat:@"rm -rf %@", base]);
  [arp release];
  return 0;
}
