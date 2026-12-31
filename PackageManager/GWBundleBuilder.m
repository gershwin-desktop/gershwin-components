/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GWBundleBuilder.h"
#import "GWBundleResolver.h"
#import "GWBundleTree.h"
#import "GWFreeBSDBackend.h"
#import "GWOSDetector.h"
#import "GWPackageManager.h"
#import "GWSystemCommandExecutor.h"
#import "PMLocalized.h"

static NSString *const kPkg = @"/usr/sbin/pkg";
static NSString *const kOverlay = @"/System/Library/Tools/overlay-run";
static NSString *const kXServer = @"/System/Applications/XLibre.app/XLibre";
static NSString *const kSystemVersion =
  @"/System/Library/CoreServices/SystemVersion.plist";
static NSString *const kKeyName = @"pkg.freebsd.org.2013102301";

@implementation GWBundleBuilder
{
  NSArray *_packages;
  NSArray *_extraLibraries;
  NSString *_program;
  NSString *_bundlePath;
  NSString *_resourcesFolder;
  NSString *_work;
  NSArray *_environment;
}

- (instancetype)initWithPackages:(NSArray *)packages
                  extraLibraries:(NSArray *)extraLibraries
                         program:(NSString *)program
                      bundlePath:(NSString *)bundlePath
                 resourcesFolder:(NSString *)resourcesFolder
{
  self = [super init];
  if (self)
    {
      _packages = [packages copy];
      _extraLibraries = [extraLibraries copy] ?: @[];
      _program = [program copy];
      _bundlePath = [bundlePath copy];
      _resourcesFolder = [resourcesFolder copy];
    }
  return self;
}

+ (BOOL)isSupported
{
  return [[GWOSDetector currentOSIdentifier] isEqualToString:@"nextbsd"]
    && [[NSFileManager defaultManager] isExecutableFileAtPath:kOverlay];
}

static NSString *shellQuoted(NSString *text)
{
  return [NSString stringWithFormat:@"'%@'",
    [text stringByReplacingOccurrencesOfString:@"'" withString:@"'\\''"]];
}

+ (NSString *)launcherScriptForProgram:(NSString *)program
                         libraryFolder:(NSString *)folder
                           environment:(NSDictionary *)environment
{
  NSMutableString *variables = [NSMutableString string];

  for (NSString *name in [[environment allKeys] sortedArrayUsingSelector:@selector(compare:)])
    {
      [variables appendFormat:@"[ -n \"$%@\" ] || export %@=%@\n",
        name, name, shellQuoted(environment[name])];
    }
  return [NSString stringWithFormat:
    @"#!/bin/sh\n"
    @"self=$(realpath \"$0\")\n"
    @"root=$(dirname \"$self\")/Contents/Root\n"
    @"# a session of the system's own desktop has no X server of its own\n"
    @"[ -n \"$DISPLAY\" ] || exec %@ \"$self\" \"$@\"\n"
    @"export OVERLAY_MAP=\"/usr/local=$root/usr/local\"\n"
    @"export OVERLAY_PROGRAM=%@\n"
    @"export LD_LIBRARY_PATH=%@\n"
    @"%@"
    @"exec %@ \"$@\"\n",
    kXServer, shellQuoted(program),
    shellQuoted([NSString stringWithFormat:@"/usr/local/lib:%@", folder]),
    variables, kOverlay];
}

- (BOOL)fail:(NSString *)message error:(NSError **)error
{
  NSLog(@"GWBundleBuilder [FAIL] %@", message);
  if (error != NULL)
    {
      *error = [NSError errorWithDomain:GWPackageManagerErrorDomain
                                   code:1
                               userInfo:@{ NSLocalizedDescriptionKey: message }];
    }
  return NO;
}

- (BOOL)run:(NSString *)tool
  arguments:(NSArray *)arguments
     output:(NSString **)output
      error:(NSError **)error
{
  NSString *out = nil;
  NSString *problem = nil;
  void (^told)(NSString *) = _outputLine;
  int status;

  if (told != nil)
    {
      told([NSString stringWithFormat:@"$ %@ %@", [tool lastPathComponent],
             [arguments componentsJoinedByString:@" "]]);
    }
  /* what a caller reads itself, such as the whole catalog, is not for the log */
  if (told != nil && output == NULL)
    {
      status = [[GWSystemCommandExecutor sharedExecutor]
        execute:tool arguments:arguments stdoutCallback:told stderrCallback:told
        capturedErrorOutput:&problem];
    }
  else
    {
      status = [[GWSystemCommandExecutor sharedExecutor]
        execute:tool arguments:arguments output:&out errorOutput:&problem];
    }

  if (status != 0)
    {
      return [self fail:[NSString stringWithFormat:@"%@ %@: %@", [tool lastPathComponent],
                          [arguments componentsJoinedByString:@" "], problem]
                  error:error];
    }
  if (output != NULL)
    {
      *output = out;
    }
  return YES;
}

- (BOOL)pkg:(NSArray *)arguments output:(NSString **)output error:(NSError **)error
{
  NSMutableArray *all = [NSMutableArray arrayWithArray:_environment];

  [all addObject:kPkg];
  [all addObjectsFromArray:GWPkgArguments(arguments)];
  return [self run:@"/usr/bin/env" arguments:all output:output error:error];
}

/* A repository of our own, so that the system's package setup stays as it is. */
- (BOOL)prepareRepository:(NSError **)error
{
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *release = [[NSDictionary dictionaryWithContentsOfFile:kSystemVersion]
                        objectForKey:@"FreeBSDRelease"];
  NSArray *version = [[[release componentsSeparatedByString:@"-"] firstObject]
                       componentsSeparatedByString:@"."];
  NSString *abi, *keys, *repos, *key, *configuration;

  if ([version count] != 2)
    {
      return [self fail:[NSString stringWithFormat:@"%@ names no FreeBSDRelease",
                          kSystemVersion]
                  error:error];
    }
  abi = [NSString stringWithFormat:@"FreeBSD:%d:%@", [version[0] intValue],
          [GWOSDetector currentArchitecture]];
  abi = [abi stringByReplacingOccurrencesOfString:@"x86_64" withString:@"amd64"];
  _work = [[NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES)
             firstObject] stringByAppendingPathComponent:
             [@"OnDemand" stringByAppendingPathComponent:abi]];
  keys = [_work stringByAppendingPathComponent:@"keys"];
  repos = [_work stringByAppendingPathComponent:@"repos"];
  for (NSString *folder in @[ [keys stringByAppendingPathComponent:@"trusted"],
                              [keys stringByAppendingPathComponent:@"revoked"],
                              repos,
                              [_work stringByAppendingPathComponent:@"db"],
                              [_work stringByAppendingPathComponent:@"cache"] ])
    {
      if (![files createDirectoryAtPath:folder withIntermediateDirectories:YES
                             attributes:nil error:error])
        {
          return NO;
        }
    }
  key = [[NSBundle bundleForClass:[self class]] pathForResource:kKeyName ofType:nil];
  if (key == nil)
    {
      return [self fail:@"the FreeBSD signature key is missing" error:error];
    }
  if (![[NSData dataWithContentsOfFile:key] writeToFile:
         [[keys stringByAppendingPathComponent:@"trusted"]
           stringByAppendingPathComponent:kKeyName] atomically:YES])
    {
      return [self fail:@"cannot keep the signature key" error:error];
    }
  configuration = [NSString stringWithFormat:
    @"FreeBSD: { url: \"pkg+https://pkg.freebsd.org/${ABI}/quarterly\", "
    @"mirror_type: \"srv\", signature_type: \"fingerprints\", "
    @"fingerprints: \"%@\", enabled: yes }\n", keys];
  if (![configuration writeToFile:[repos stringByAppendingPathComponent:@"FreeBSD.conf"]
                       atomically:YES encoding:NSUTF8StringEncoding error:error])
    {
      return NO;
    }
  _environment = @[
    [@"ABI=" stringByAppendingString:abi],
    [NSString stringWithFormat:@"OSVERSION=%d",
      [version[0] intValue] * 100000 + [version[1] intValue] * 1000],
    @"IGNORE_OSVERSION=yes",
    // the repository is the user's own, which pkg would otherwise refuse
    @"INSTALL_AS_USER=yes",
    [@"PKG_DBDIR=" stringByAppendingString:[_work stringByAppendingPathComponent:@"db"]],
    [@"PKG_CACHEDIR=" stringByAppendingString:[_work stringByAppendingPathComponent:@"cache"]],
    [@"REPOS_DIR=" stringByAppendingString:repos],
  ];
  return YES;
}

- (NSDictionary *)catalogQuery:(NSString *)format error:(NSError **)error
{
  NSString *output = nil;

  if (![self pkg:@[ @"rquery", @"-r", @"FreeBSD", @"-a", format ]
          output:&output error:error])
    {
      return nil;
    }
  return [GWBundleResolver listsFromQueryOutput:output];
}

- (NSSet *)hostLibraries
{
  NSMutableSet *names = [NSMutableSet set];

  for (NSString *folder in @[ @"/lib", @"/usr/lib", @"/usr/X11/lib",
                              @"/System/Library/Libraries" ])
    {
      for (NSString *name in [[NSFileManager defaultManager]
             contentsOfDirectoryAtPath:folder error:NULL])
        {
          if ([name rangeOfString:@".so."].location != NSNotFound)
            {
              [names addObject:name];
            }
        }
    }
  return names;
}

- (BOOL)fetchInto:(NSString *)root
         progress:(void (^)(NSString *))progress
            error:(NSError **)error
{
  NSSet *host = [self hostLibraries];
  NSDictionary *provided, *required, *dependencies, *versions;
  NSSet *taken;
  NSMutableSet *kept;
  GWBundleTree *tree;

  progress(PMLocalized(@"Reading the package list..."));
  if (![self pkg:@[ @"update", @"-r", @"FreeBSD" ] output:NULL error:error]
      || (provided = [self catalogQuery:@"%n %b" error:error]) == nil
      || (required = [self catalogQuery:@"%n %B" error:error]) == nil
      || (dependencies = [self catalogQuery:@"%n %dn" error:error]) == nil
      || (versions = [self catalogQuery:@"%n %v" error:error]) == nil)
    {
      return NO;
    }
  taken = [[[GWBundleResolver alloc] initWithProvided:provided
                                             required:required
                                         dependencies:dependencies
                                        hostLibraries:host]
            packagesForRoots:_packages extra:_extraLibraries error:error];
  if (taken == nil)
    {
      return NO;
    }
  for (NSString *name in taken)
    {
      if (versions[name] == nil)
        {
          return [self fail:[NSString stringWithFormat:@"the FreeBSD packages have no %@", name]
                      error:error];
        }
    }

  progress([NSString stringWithFormat:PMLocalized(@"Downloading %d packages..."),
             (int)[taken count]]);
  if (![self pkg:[@[ @"fetch", @"-y", @"-r", @"FreeBSD" ]
                   arrayByAddingObjectsFromArray:[taken allObjects]]
          output:NULL error:error])
    {
      return NO;
    }

  progress(PMLocalized(@"Unpacking..."));
  for (NSString *name in taken)
    {
      NSString *file = [NSString stringWithFormat:@"%@/cache/%@-%@.pkg",
                         _work, name, [versions[name] firstObject]];

      if (![self run:@"/usr/bin/tar"
           arguments:@[ @"-xf", file, @"-C", root, @"--exclude", @"+*" ]
              output:NULL error:error])
        {
          return NO;
        }
    }

  kept = [NSMutableSet set];
  for (NSString *name in _extraLibraries)
    {
      [kept addObjectsFromArray:provided[name] ?: @[]];
    }
  tree = [[GWBundleTree alloc] initWithRoot:root];
  return [tree relativizeLinksWithError:error]
    && [tree removeLibrariesNamed:host keeping:kept error:error];
}

/* What the packages' install scripts would have made. */
- (BOOL)makeCachesIn:(NSString *)root error:(NSError **)error
{
  NSArray *steps = @[
    @[ @"/usr/local/bin/glib-compile-schemas", @"/usr/local/share/glib-2.0/schemas" ],
    @[ @"/usr/local/bin/update-mime-database", @"/usr/local/share/mime" ],
    @[ @"/usr/local/bin/gdk-pixbuf-query-loaders", @"--update-cache" ],
  ];

  for (NSArray *step in steps)
    {
      if (![[NSFileManager defaultManager] fileExistsAtPath:
             [root stringByAppendingPathComponent:step[0]]])
        {
          continue;
        }
      if (![self run:@"/usr/bin/env"
           arguments:@[ [NSString stringWithFormat:@"OVERLAY_MAP=/usr/local=%@/usr/local", root],
                        [@"OVERLAY_PROGRAM=" stringByAppendingString:step[0]],
                        @"LD_LIBRARY_PATH=/usr/local/lib",
                        kOverlay, step[1] ]
              output:NULL error:error])
        {
          return NO;
        }
    }
  return YES;
}

- (BOOL)writeStarterIn:(NSString *)bundle error:(NSError **)error
{
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *root = [bundle stringByAppendingPathComponent:@"Contents/Root"];
  NSString *inside = [root stringByAppendingPathComponent:_program];
  NSString *target = [files pathContentOfSymbolicLinkAtPath:inside];
  NSString *starter = [bundle stringByAppendingPathComponent:
                        [[_bundlePath lastPathComponent] stringByDeletingPathExtension]];
  NSString *folder;

  if (![files fileExistsAtPath:inside])
    {
      return [self fail:[NSString stringWithFormat:@"the packages have no %@", _program]
                  error:error];
    }
  /* libraries beside the program are found under its own folder */
  folder = [_program stringByDeletingLastPathComponent];
  if (target != nil)
    {
      folder = [[[folder stringByAppendingPathComponent:target]
                  stringByStandardizingPath] stringByDeletingLastPathComponent];
    }
  if (![files copyItemAtPath:_resourcesFolder
                      toPath:[bundle stringByAppendingPathComponent:@"Resources"]
                       error:error]
      || ![[[self class] launcherScriptForProgram:_program libraryFolder:folder
                                      environment:_programEnvironment]
            writeToFile:starter atomically:YES encoding:NSUTF8StringEncoding error:error]
      || ![files setAttributes:@{ NSFilePosixPermissions: @0755 }
                  ofItemAtPath:starter error:error])
    {
      return NO;
    }
  return YES;
}

- (BOOL)buildWithProgress:(void (^)(NSString *))progress error:(NSError **)error
{
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *folder = [_bundlePath stringByDeletingLastPathComponent];
  NSString *partial = [_bundlePath stringByAppendingString:@".partial"];
  NSString *root = [partial stringByAppendingPathComponent:@"Contents/Root"];
  BOOL done;

  if (![[self class] isSupported])
    {
      return [self fail:[NSString stringWithFormat:@"%@ is needed to run the program", kOverlay]
                  error:error];
    }
  if ([files fileExistsAtPath:_bundlePath])
    {
      return [self fail:[NSString stringWithFormat:@"%@ exists already", _bundlePath]
                  error:error];
    }
  /* what an interrupted build left */
  [files removeItemAtPath:partial error:NULL];
  if (![self prepareRepository:error]
      || ![files createDirectoryAtPath:folder withIntermediateDirectories:YES
                            attributes:nil error:error]
      || ![files createDirectoryAtPath:root withIntermediateDirectories:YES
                            attributes:nil error:error])
    {
      return NO;
    }
  done = [self fetchInto:root progress:progress error:error]
    && [self makeCachesIn:root error:error]
    && [self writeStarterIn:partial error:error]
    && [files moveItemAtPath:partial toPath:_bundlePath error:error];
  if (!done)
    {
      [files removeItemAtPath:partial error:NULL];
    }
  return done;
}

@end
