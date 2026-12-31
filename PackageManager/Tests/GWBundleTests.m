/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Included by PackageManagerTest.m, after its assertion macros. */

#import "GWBundleResolver.h"
#import "GWBundleTree.h"
#import "GWBundleBuilder.h"
#import "GWPackageInstallSpec.h"

@interface GWBundleBuilder (Tests)
- (BOOL)run:(NSString *)tool
  arguments:(NSArray *)arguments
     output:(NSString **)output
      error:(NSError **)error;
@end

static GWBundleResolver *bundleResolver(NSArray *hostLibraries)
{
  return [[GWBundleResolver alloc]
    initWithProvided: @{ @"gtk3": @[ @"libgtk-3.so.0" ],
                         @"cairo": @[ @"libcairo.so.2", @"libcairo-gobject.so.2" ],
                         @"png": @[ @"libpng16.so.16" ],
                         @"python": @[ @"libpython.so" ] }
            required: @{ @"app": @[ @"libgtk-3.so.0", @"libc.so.7" ],
                         @"gtk3": @[ @"libcairo-gobject.so.2", @"libpng16.so.16" ] }
        dependencies: @{ @"app": @[ @"gtk3", @"data" ],
                         @"gtk3": @[ @"cairo", @"png", @"python" ],
                         @"data": @[] }
       hostLibraries: [NSSet setWithArray: hostLibraries]];
}

static BOOL testBuilderTellsCommandsAndTheirOutput(void)
{
  GWBundleBuilder *builder = [[GWBundleBuilder alloc] initWithPackages: @[]
                                                        extraLibraries: @[]
                                                               program: @"/usr/local/bin/x"
                                                            bundlePath: @"/nowhere"
                                                       resourcesFolder: @"/nowhere"];
  NSMutableArray *lines = [NSMutableArray array];

  [builder setOutputLine: ^(NSString *line) {
    @synchronized (lines)
      {
        [lines addObject: line];
      }
  }];
  NSArray *arguments = @[ @"-c", @"echo out; echo err >&2" ];

  TAssertTrue([builder run: @"/bin/sh" arguments: arguments output: NULL error: NULL],
              @"command runs");
  TAssertEqualObjects(lines[0], @"$ sh -c echo out; echo err >&2", @"command is told first");
  TAssertTrue([lines containsObject: @"out"], @"standard output is told");
  TAssertTrue([lines containsObject: @"err"], @"standard error is told");
  return YES;
}

static BOOL testResolverTakesOnlyWhatTheSystemLacks(void)
{
  NSError *error = nil;
  NSSet *taken = [bundleResolver(@[ @"libc.so.7", @"libcairo.so.2", @"libpng16.so.16" ])
                   packagesForRoots: @[ @"app" ] extra: @[] error: &error];
  NSSet *wanted = [NSSet setWithArray: @[ @"app", @"gtk3", @"data", @"cairo" ]];

  TAssertEqualObjects(taken, wanted, @"libraries the system has are not fetched");
  return YES;
}

static BOOL testResolverFetchesNamedLibraryDespiteTheSystem(void)
{
  NSSet *taken = [bundleResolver(@[ @"libc.so.7", @"libpng16.so.16" ])
                   packagesForRoots: @[ @"app" ] extra: @[ @"png" ] error: NULL];

  TAssertTrue([taken containsObject: @"png"], @"named package is taken");
  return YES;
}

static BOOL testResolverFailsWithoutProvider(void)
{
  NSError *error = nil;
  NSSet *taken = [bundleResolver(@[])
                   packagesForRoots: @[ @"app" ] extra: @[] error: &error];

  TAssertNil(taken, @"no result without a provider for libc");
  TAssertTrue([[error localizedDescription] containsString: @"libc.so.7"],
              @"error names the library");
  return YES;
}

static BOOL testTreeRelativizesLinksAndDropsHostLibraries(void)
{
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [[NSProcessInfo processInfo] globallyUniqueString]];
  NSString *lib = [root stringByAppendingPathComponent: @"usr/local/lib"];
  NSString *bin = [root stringByAppendingPathComponent: @"usr/local/bin"];

  [files createDirectoryAtPath: lib withIntermediateDirectories: YES
                    attributes: nil error: NULL];
  [files createDirectoryAtPath: bin withIntermediateDirectories: YES
                    attributes: nil error: NULL];
  [@"x" writeToFile: [lib stringByAppendingPathComponent: @"libpng16.so.16"]
         atomically: NO encoding: NSUTF8StringEncoding error: NULL];
  [@"x" writeToFile: [lib stringByAppendingPathComponent: @"libown.so.1"]
         atomically: NO encoding: NSUTF8StringEncoding error: NULL];
  [files createSymbolicLinkAtPath: [bin stringByAppendingPathComponent: @"app"]
              withDestinationPath: @"/usr/local/lib/libown.so.1" error: NULL];

  GWBundleTree *tree = [[GWBundleTree alloc] initWithRoot: root];
  TAssertTrue([tree relativizeLinksWithError: NULL], @"links rewritten");
  [@"x" writeToFile: [lib stringByAppendingPathComponent: @"libtiff.so.6.3.0"]
         atomically: NO encoding: NSUTF8StringEncoding error: NULL];
  BOOL removed = [tree removeLibrariesNamed:
      [NSSet setWithObjects: @"libpng16.so.16", @"libtiff.so.6.3.0", nil]
    keeping: [NSSet setWithObject: @"libtiff.so.6"] error: NULL];

  TAssertTrue(removed, @"libraries removed");
  TAssertTrue([files fileExistsAtPath:
    [lib stringByAppendingPathComponent: @"libtiff.so.6.3.0"]],
    @"the file behind a kept library stays");
  TAssertEqualObjects([files pathContentOfSymbolicLinkAtPath:
      [bin stringByAppendingPathComponent: @"app"]],
    @"../lib/libown.so.1", @"absolute link is relative now");
  TAssertFalse([files fileExistsAtPath:
    [lib stringByAppendingPathComponent: @"libpng16.so.16"]], @"host copy wins");
  TAssertTrue([files fileExistsAtPath:
    [lib stringByAppendingPathComponent: @"libown.so.1"]], @"own stays");
  [files removeItemAtPath: root error: NULL];
  return YES;
}

static BOOL testSpecReadsBundle(void)
{
  NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [[NSProcessInfo processInfo] globallyUniqueString]];
  NSDictionary *bundle = @{ @"program": @"/usr/local/bin/app",
                            @"libraries": @[ @"png" ] };

  [@{ @"packages": @[ @"app" ], @"bundle": bundle }
    writeToFile: path atomically: NO];
  GWPackageInstallSpec *spec = [[GWPackageInstallSpec alloc]
    initWithPlistAtPath: path specType: GWPackageInstallSpecTypeInstall
                  error: NULL];
  TAssertEqualObjects(spec.bundle, bundle, @"bundle description is read");
  [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];
  return YES;
}

static BOOL testLauncherRunsProgramThroughOverlay(void)
{
  NSString *script = [GWBundleBuilder
    launcherScriptForProgram: @"/usr/local/lib/a b/app"
               libraryFolder: @"/usr/local/lib/a b"
                 environment: @{ @"PREFS": @"pref(\"a.b\", true);" }];

  TAssertTrue([script containsString:
    @"OVERLAY_PROGRAM='/usr/local/lib/a b/app'"], @"program is quoted");
  TAssertTrue([script containsString:
    @"LD_LIBRARY_PATH='/usr/local/lib:/usr/local/lib/a b'"], @"libraries");
  TAssertTrue([script containsString:
    @"exec /System/Library/Tools/overlay-run \"$@\""], @"runs through overlay");
  TAssertTrue([script containsString:
    @"[ -n \"$PREFS\" ] || export PREFS='pref(\"a.b\", true);'"],
    @"the program's variables are set unless the session has them");
  return YES;
}

static BOOL testExecutorTakesLargeOutput(void)
{
  NSString *output = nil;
  NSString *problem = nil;
  int status = [[GWSystemCommandExecutor sharedExecutor]
    execute: @"/bin/sh"
    arguments: @[ @"-c", @"head -c 300000 /dev/zero | tr '\\0' a; head -c 200000 /dev/zero | tr '\\0' b >&2" ]
    output: &output errorOutput: &problem];

  TAssertTrue(status == 0, @"command ends");
  TAssertTrue([output length] == 300000, @"all of the output");
  TAssertTrue([problem length] == 200000, @"all of the errors");
  return YES;
}

static BOOL testCatalogLines(void)
{
  NSDictionary *read = [GWBundleResolver listsFromQueryOutput:
    @"gtk3 cairo\ngtk3 png\ndata \n\n"];

  TAssertEqualObjects(read, (@{ @"gtk3": @[ @"cairo", @"png" ] }),
                      @"a package with nothing to list has no entry");
  return YES;
}

static BOOL testResolverFollowsDependencies(void)
{
  GWBundleResolver *resolver = [[GWBundleResolver alloc]
    initWithProvided: @{ @"aa-compat": @[ @"libcairo.so.2" ],
                         @"cairo": @[ @"libcairo.so.2" ] }
            required: @{ @"app": @[ @"libcairo.so.2" ] }
        dependencies: @{ @"app": @[ @"cairo" ] }
       hostLibraries: [NSSet set]];

  TAssertEqualObjects([resolver packagesForRoots: @[ @"app" ] extra: @[] error: NULL],
                      ([NSSet setWithObjects: @"app", @"cairo", nil]),
                      @"the declared dependency provides the library");
  return YES;
}

static void GWRegisterBundleTests(void)
{
  runTest(@"bundle builder tells its commands and output",
          ^{ return testBuilderTellsCommandsAndTheirOutput(); });
  runTest(@"Bundle resolver takes only what the system lacks",
          ^{ return testResolverTakesOnlyWhatTheSystemLacks(); });
  runTest(@"Bundle resolver fetches a named library anyway",
          ^{ return testResolverFetchesNamedLibraryDespiteTheSystem(); });
  runTest(@"Bundle resolver fails without a provider",
          ^{ return testResolverFailsWithoutProvider(); });
  runTest(@"Install spec reads the bundle description",
          ^{ return testSpecReadsBundle(); });
  runTest(@"Bundle starter runs the program through the overlay",
          ^{ return testLauncherRunsProgramThroughOverlay(); });
  runTest(@"Executor takes output larger than a pipe",
          ^{ return testExecutorTakesLargeOutput(); });
  runTest(@"Bundle resolver takes the declared dependency",
          ^{ return testResolverFollowsDependencies(); });
  runTest(@"Bundle catalog lines", ^{ return testCatalogLines(); });
  runTest(@"Bundle tree links and libraries",
          ^{ return testTreeRelativizesLinksAndDropsHostLibraries(); });
}
