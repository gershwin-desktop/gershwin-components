/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The build monitor status item (S13): its rules (a repository's state
   from GitHub's answer, the rate limit, the check interval, the bar's
   icon, the settings panel's text), then the bundle as built on a private
   Xvfb: its icons, the menu with nothing watched and with states, the
   menu in the old extra's German, no check without repositories, and
   curl's answer read back (a file URL, so nothing goes to the
   network). */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "BuildMonitorRuns.h"
#import "StatusBarHost.h"
#import "MBTestXvfb.h"
#import "MBTestLanguage.h"

@interface NSObject (BuildMonitorItem)
+ (NSData *)fetch:(NSString *)url token:(NSString *)token status:(NSInteger *)status;
- (void)show;
@end

static NSData *Runs(NSString *json)
{
    return [json dataUsingEncoding:NSUTF8StringEncoding];
}

static NSString *RunsStatus(NSString *json, NSInteger code, BOOL *limited)
{
    return BMRepositoryStatus(Runs(json), code, limited);
}

static NSArray *Titles(NSStatusItem *item)
{
    NSMenu *menu = [item menu];
    [(id)[menu delegate] menuNeedsUpdate:menu];
    /* The toolkit titles separators with dashes; they read as empty here. */
    NSMutableArray *titles = [NSMutableArray array];
    for (NSMenuItem *entry in [menu itemArray]) {
        [titles addObject:[entry isSeparatorItem] ? @"" : [entry title]];
    }
    return titles;
}

static void TestRules(void)
{
    START_SET("the rules")
        BOOL limited = YES;
        PASS_EQUAL(RunsStatus(@"{\"workflow_runs\": []}", 200, &limited), @"unknown", "no runs: unknown");
        PASS(!limited, "and no rate limit");
        PASS_EQUAL(RunsStatus(@"{\"workflow_runs\": [{\"workflow_id\": 1, \"status\": \"completed\", \"conclusion\": \"success\"}]}",
                          200, &limited), @"success", "a passed run");
        PASS_EQUAL(RunsStatus(@"{\"workflow_runs\": [{\"workflow_id\": 1, \"status\": \"queued\"},"
                          @"{\"workflow_id\": 2, \"status\": \"completed\", \"conclusion\": \"success\"}]}", 200, &limited),
                   @"running", "a waiting run counts as running");
        PASS_EQUAL(RunsStatus(@"{\"workflow_runs\": [{\"workflow_id\": 1, \"status\": \"in_progress\"},"
                          @"{\"workflow_id\": 2, \"status\": \"completed\", \"conclusion\": \"failure\"}]}", 200, &limited),
                   @"failure", "a failure wins over a running build");
        PASS_EQUAL(RunsStatus(@"{\"workflow_runs\": [{\"workflow_id\": 1, \"status\": \"completed\", \"conclusion\": \"success\"},"
                          @"{\"workflow_id\": 1, \"status\": \"completed\", \"conclusion\": \"failure\"}]}", 200, &limited),
                   @"success", "only the newest run of a workflow counts (a fixed build)");
        PASS_EQUAL(RunsStatus(@"{\"workflow_runs\": [{\"status\": \"completed\", \"conclusion\": \"cancelled\"}, 7]}",
                          200, &limited), @"unknown", "a cancelled run and odd entries: unknown");
        PASS_EQUAL(RunsStatus(@"{\"message\": \"API rate limit exceeded for 1.2.3.4.\"}", 403, &limited), @"error",
                   "a refusal is an error");
        PASS(limited, "and says the rate limit");
        RunsStatus(@"{\"message\": \"Not Found\"}", 404, &limited);
        PASS(!limited, "a missing repository is no rate limit");
        PASS_EQUAL(BMRepositoryStatus(nil, 0, &limited), @"error", "no answer is an error");
        PASS_EQUAL(RunsStatus(@"[1, 2]", 200, &limited), @"error", "nor is an answer that is no object");

        PASS(BMPollInterval(10, NO) == 600.0, "ten repositories without a token: every ten minutes");
        PASS(BMPollInterval(1, NO) == 60.0 && BMPollInterval(100, YES) == 72.0,
             "never more often than once a minute; a token allows more");

        NSArray *both = @[ @"a/one", @"b/two" ];
        PASS_EQUAL(BMIconName(@[], @{}), @"build-unknown", "nothing watched: unknown");
        PASS_EQUAL(BMIconName(both, @{}), @"build-passed", "not checked yet: passed, as the old extra");
        PASS_EQUAL(BMIconName(both, @{ @"a/one": @"running", @"b/two": @"failure" }), @"build-failed", "a failure");
        PASS_EQUAL(BMIconName(both, @{ @"a/one": @"running", @"b/two": @"success" }), @"build-running", "running");
        PASS_EQUAL(BMIconName(both, @{ @"a/one": @"error", @"b/two": @"failure" }), @"build-unknown",
                   "a failed check: unknown");
        PASS_EQUAL(BMIconName(@[ @"a/one" ], @{ @"gone/repo": @"failure" }), @"build-passed",
                   "states of repositories no longer watched do not count");

        PASS_EQUAL(BMRepositoriesFromText(@"  a/one \n\n\tb/two\n \n"), (@[ @"a/one", @"b/two" ]),
                   "the panel's lines, trimmed, empty ones left out");
    END_SET("the rules")
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    TestRules();
    pid_t xvfb = MBTestXvfbStart();
    if (xvfb == 0) {
        printf("SKIP: no Xvfb for the bundle\n");
        [pool release];
        return 0;
    }
    [NSApplication sharedApplication];
    /* Nothing watched for this run: the item then never asks GitHub. */
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *arguments = [[[defaults volatileDomainForName:NSArgumentDomain] mutableCopy] autorelease];
    arguments[@"BuildMonitor.repos"] = @[];
    [defaults removeVolatileDomainForName:NSArgumentDomain];
    [defaults setVolatileDomain:arguments forName:NSArgumentDomain];

    START_SET("the bundle")
        NSBundle *bundle = [NSBundle bundleWithPath:[[[NSFileManager defaultManager] currentDirectoryPath] stringByAppendingPathComponent:@"../../StatusItems/BuildMonitor/BuildMonitor.bundle"]];
        PASS([bundle load] && [bundle principalClass] != Nil, "BuildMonitor.bundle loads");
        PASS([bundle pathForImageResource:@"build-failed"] != nil
             && [bundle pathForImageResource:@"build-passed"] != nil, "with its icons");
        id monitor = [[[bundle principalClass] alloc] init];
        NSStatusItem *item = [SBStatusBarItems([NSStatusBar systemStatusBar]) lastObject];
        PASS(item != nil && [[item button] image] != nil, "its item shows an icon");
        PASS(([Titles(item) isEqual:@[ @"No Repositories Watched", @"", @"Choose Repositories..." ]]),
             "the menu offers to choose repositories");

        NSImage *unknown = [[item button] image];
        [monitor setValue:@[ @"a/one", @"b/two", @"c/three" ] forKey:@"repositories"];
        [monitor setValue:@{ @"a/one": @"failure", @"b/two": @"error" } forKey:@"states"];
        NSArray *titles = Titles(item);
        PASS([titles containsObject:@"Some Repositories Could Not Be Checked"], "a failed check is said");
        PASS([titles containsObject:@"! a/one"] && [titles containsObject:@"? b/two"]
             && [titles containsObject:@"- c/three"], "each repository with its mark");
        PASS([titles containsObject:@"Refresh Now"] && [[titles lastObject] isEqual:@"Choose Repositories..."],
             "Refresh Now and the settings");
        [monitor setValue:@{ @"a/one": @"failure", @"b/two": @"running", @"c/three": @"success" } forKey:@"states"];
        [monitor show];
        PASS([[item button] image] != unknown && [[item button] image] != nil, "the icon follows");
        titles = Titles(item);
        PASS([titles containsObject:@"○ b/two"] && [titles containsObject:@"✓ c/three"]
             && ![titles containsObject:@"Some Repositories Could Not Be Checked"], "running and passed marks");
        MBTestUseLanguage(@"German", bundle);
        [monitor setValue:@{ @"b/two": @"error" } forKey:@"states"];
        titles = Titles(item);
        PASS([titles[0] isEqual:@"Einige Repositorys konnten nicht geprüft werden"]
             && [titles containsObject:@"Jetzt aktualisieren"]
             && [[titles lastObject] isEqual:@"Repositorys auswählen..."],
             "in German as the old extra says it (%s)", [[titles description] UTF8String]);
        [monitor setValue:@[] forKey:@"repositories"];
        PASS([Titles(item)[0] isEqual:@"Keine Repositorys beobachtet"], "nothing watched, in German");
        MBTestUseLanguage(@"English", bundle);

        NSString *file = [NSTemporaryDirectory() stringByAppendingPathComponent:
                             [NSString stringWithFormat:@"t_BuildMonitor-%d.json", (int)getpid()]];
        [@"{\"workflow_runs\": []}" writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        NSInteger code = -1;
        NSData *body = [[bundle principalClass] fetch:[@"file://" stringByAppendingString:file]
                                                token:@"secret" status:&code];
        PASS(body != nil && [[[[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding] autorelease]
                               isEqual:@"{\"workflow_runs\": []}"] && code == 0,
             "curl's answer is read back without its status line");
        [[NSFileManager defaultManager] removeItemAtPath:file error:NULL];
        [monitor release];
    END_SET("the bundle")

    MBTestXvfbStop(xvfb);
    [pool release];
    return 0;
}
