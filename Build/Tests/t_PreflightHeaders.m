/* t_PreflightHeaders.m - ObjectTesting coverage for the preflight's handling
   of headers that ship with gnustep-make itself (its TestFramework, e.g.
   Testing.h).  Projects whose test tools use ObjectTesting must still build
   even though no distro package provides those headers.
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "GWBuildPreflight.h"
#import <PackageManager/GWHeaderDatabase.h>
#include "../GWBuildPreflight.m"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* Headers from gnustep-make's TestFramework are available on every
     machine with gnustep-make and must be treated as installed. */
  PASS([GWBuildPreflight headerIsShippedWithGnustepMake: @"Testing.h"],
       "Testing.h ships with gnustep-make");
  PASS([GWBuildPreflight headerIsShippedWithGnustepMake: @"ObjectTesting.h"],
       "ObjectTesting.h ships with gnustep-make");

  /* Anything outside the TestFramework stays unresolved so the package
     manager still gets a chance to install it. */
  PASS(![GWBuildPreflight headerIsShippedWithGnustepMake: @"curl/curl.h"],
       "curl/curl.h does not ship with gnustep-make");
  PASS(![GWBuildPreflight headerIsShippedWithGnustepMake: @"TestingX.h"],
        "unknown headers are not claimed as gnustep-make headers");

  /* Headers the stack itself ships live in /System/Library/Headers and are in
     no distro package database, so the database must find them there.  Without
     this, a project including <dispatch/dispatch.h> is told to install a
     package that does not exist.  The header is only asserted when this
     machine really has it, so the test stays honest elsewhere. */
  {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dispatch = @"/System/Library/Headers/dispatch/dispatch.h";
    if (![fm fileExistsAtPath: dispatch]) {
      PASS(YES, "no /System/Library/Headers; skipped dispatch/dispatch.h case");
    } else {
      GWHeaderDatabase *db = [GWHeaderDatabase sharedDatabase];
      if (![db isOpen]) {
        PASS(YES, "headers.db not readable; skipped dispatch/dispatch.h case");
      } else {
        NSString *distro = [db databaseDistroForCurrentOS];
        BOOL found = [db isHeaderInstalled: @"dispatch/dispatch.h" distro: distro];
        BOOL absent = ![db isHeaderInstalled: @"NoSuchHeaderXYZ.h" distro: distro];
        PASS(found, "dispatch/dispatch.h resolves from /System/Library/Headers");
        PASS(absent, "a genuinely absent header is still reported as missing");
      }
    }
  }

  /* A header guarded by a foreign-OS macro that is never defined on this host
     (e.g. windows.h under #ifdef __MINGW32__) is dead code and must be
     skipped, not reported as a missing dependency. */
  {
    GWBuildPreflight *pf = [GWBuildPreflight new];
    NSString *src = @"#ifdef __MINGW32__\n#include <windows.h>\n#endif\n";
    NSMutableDictionary *macros = [pf _macroEnvironment];
    NSMutableArray *actives = [NSMutableArray array];
    NSMutableArray *inBlocks = [NSMutableArray array];
    NSMutableArray *ranges = [NSMutableArray array];
    [pf _scanContent:src macros:macros lineActives:actives
        inBlockStarts:inBlocks ranges:ranges];
    NSArray *matches = [GWHeaderRegex() matchesInString:src
                                                options:0
                                                  range:NSMakeRange(0, [src length])];
    PASS([matches count] == 1, "windows.h is matched");
    PASS([pf _shouldSkipHeaderAtMatch:matches[0] inContent:src
                             actives:actives inBlocks:inBlocks ranges:ranges],
         "windows.h under __MINGW32__ is skipped");
    [pf release];
  }

  /* A commented-out import is dead code and must be skipped. */
  {
    GWBuildPreflight *pf = [GWBuildPreflight new];
    NSString *src = @"//#import <Renaissance/Renaissance.h>\n";
    NSMutableDictionary *macros = [pf _macroEnvironment];
    NSMutableArray *actives = [NSMutableArray array];
    NSMutableArray *inBlocks = [NSMutableArray array];
    NSMutableArray *ranges = [NSMutableArray array];
    [pf _scanContent:src macros:macros lineActives:actives
        inBlockStarts:inBlocks ranges:ranges];
    NSArray *matches = [GWHeaderRegex() matchesInString:src
                                                options:0
                                                  range:NSMakeRange(0, [src length])];
    PASS([matches count] == 1, "commented Renaissance import is matched");
    PASS([pf _shouldSkipHeaderAtMatch:matches[0] inContent:src
                             actives:actives inBlocks:inBlocks ranges:ranges],
         "commented-out import is skipped");
    [pf release];
  }

  /* A header that is actually compiled must NOT be skipped. */
  {
    GWBuildPreflight *pf = [GWBuildPreflight new];
    NSString *src = @"#import <stdio.h>\n";
    NSMutableDictionary *macros = [pf _macroEnvironment];
    NSMutableArray *actives = [NSMutableArray array];
    NSMutableArray *inBlocks = [NSMutableArray array];
    NSMutableArray *ranges = [NSMutableArray array];
    [pf _scanContent:src macros:macros lineActives:actives
        inBlockStarts:inBlocks ranges:ranges];
    NSArray *matches = [GWHeaderRegex() matchesInString:src
                                                options:0
                                                  range:NSMakeRange(0, [src length])];
    PASS([matches count] == 1, "stdio.h is matched");
    PASS(![pf _shouldSkipHeaderAtMatch:matches[0] inContent:src
                              actives:actives inBlocks:inBlocks ranges:ranges],
         "compiled import is not skipped");
    [pf release];
  }

  /* The regex exposes the include delimiter so quoted (project-local) and
     angle (external) includes can be told apart; only the latter can be
     installable system packages.  ProjectCenter's failing headers were all
     quoted includes of project-private (or orphaned) files. */
  {
    NSString *src = @"#import \"Local.h\"\n#import <System.h>\n";
    NSArray *matches = [GWHeaderRegex() matchesInString:src
                                                options:0
                                                  range:NSMakeRange(0, [src length])];
    PASS([matches count] == 2, "quoted and angle includes both matched");
    NSString *d0 = [src substringWithRange:[matches[0] rangeAtIndex:1]];
    NSString *d1 = [src substringWithRange:[matches[1] rangeAtIndex:1]];
    PASS([d0 isEqualToString:@"\""], "first include is quoted (project-local)");
    PASS([d1 isEqualToString:@"<"], "second include is angle (external)");
  }

  /* A repository often carries sources for other platforms next to the ones
     the makefiles build; only the listed ones may be scanned, or the build is
     refused over headers it never needs. */
  {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"t_Preflight-%d", (int)getpid()]];
    NSString *sub = [root stringByAppendingPathComponent: @"Lib"];
    [fm createDirectoryAtPath: sub withIntermediateDirectories: YES
                   attributes: nil error: NULL];

    [@"#import <AppKit/AppKit.h>\n" writeToFile:
      [root stringByAppendingPathComponent: @"Built.m"]
      atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    [@"#import <UIKit/UIKit.h>\n" writeToFile:
      [root stringByAppendingPathComponent: @"ForAnotherPlatform.m"]
      atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    [@"#import <Foundation/Foundation.h>\n" writeToFile:
      [sub stringByAppendingPathComponent: @"Sub.m"]
      atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    [@"Lib_OBJC_FILES = Sub.m\n" writeToFile:
      [sub stringByAppendingPathComponent: @"GNUmakefile"]
      atomically: YES encoding: NSUTF8StringEncoding error: NULL];

    NSString *makefile = [root stringByAppendingPathComponent: @"GNUmakefile"];
    [@"App_SUBPROJECTS = Lib\nApp_OBJC_FILES = \\\n\tBuilt.m\n" writeToFile: makefile
      atomically: YES encoding: NSUTF8StringEncoding error: NULL];

    GWBuildPreflight *pf = [[GWBuildPreflight alloc] initWithSourceRoot: root
                                                          makefilePath: makefile];
    NSArray *files = [pf collectSourceFiles];
    NSMutableSet *names = [NSMutableSet set];
    for (NSString *f in files) [names addObject: [f lastPathComponent]];

    PASS([names containsObject: @"Built.m"], "a source the makefile lists is scanned");
    PASS([names containsObject: @"Sub.m"], "a source of a subproject is scanned");
    PASS(![names containsObject: @"ForAnotherPlatform.m"],
         "a source no makefile builds is not scanned");
    [pf release];
    [fm removeItemAtPath: root error: NULL];
  }

  /* An import compiled only because an unknown macro counts as defined
     (#ifdef USE_ALLOC_H, #if defined(HAVE_ACPI)) is marked uncertain, so a
     missing header there warns instead of refusing the build; an import
     that is compiled for sure is not. */
  {
    GWBuildPreflight *pf = [GWBuildPreflight new];
    NSString *src = @"#ifdef USE_ALLOC_H\n#include <alloc.h>\n#endif\n"
                     "#if defined(HAVE_ACPI)\n#include <dev/acpica/acpiio.h>\n"
                     "#else\n#include <other.h>\n#endif\n"
                     "#include <stdio.h>\n";
    NSMutableDictionary *macros = [pf _macroEnvironment];
    NSMutableArray *actives = [NSMutableArray array];
    NSMutableArray *inBlocks = [NSMutableArray array];
    NSMutableArray *ranges = [NSMutableArray array];
    NSMutableArray *uncertains = [NSMutableArray array];
    [pf _scanContent:src macros:macros lineActives:actives
        inBlockStarts:inBlocks ranges:ranges uncertains:uncertains];
    NSArray *matches = [GWHeaderRegex() matchesInString:src
                                                options:0
                                                  range:NSMakeRange(0, [src length])];
    PASS([matches count] == 4, "four imports are matched");
    PASS([pf _isUncertainMatch:matches[0] ranges:ranges uncertains:uncertains],
         "an import under #ifdef USE_ALLOC_H is uncertain");
    PASS([pf _isUncertainMatch:matches[1] ranges:ranges uncertains:uncertains],
         "an import under #if defined(HAVE_ACPI) is uncertain");
    PASS([pf _shouldSkipHeaderAtMatch:matches[2] inContent:src
                              actives:actives inBlocks:inBlocks ranges:ranges],
         "the #else of a test on an unknown macro is skipped as before");
    PASS(![pf _isUncertainMatch:matches[3] ranges:ranges uncertains:uncertains],
         "an unconditional import is not uncertain");
    [pf release];
  }

  /* A header's include guard does not hide its imports: the guard macro is
     not defined the first time the header is read.  A plain #ifndef of an
     unknown macro without the matching #define is still skipped. */
  {
    GWBuildPreflight *pf = [GWBuildPreflight new];
    NSString *src = @"/* License, see #960789 */\n"
                     "#ifndef _PROJ_CONTROLLER_H_\n#define _PROJ_CONTROLLER_H_\n"
                     "#include <mpd/client.h>\n"
                     "#ifndef HAVE_FOO\n#include <foo.h>\n#endif\n"
                     "#endif\n";
    NSMutableDictionary *macros = [pf _macroEnvironment];
    NSMutableArray *actives = [NSMutableArray array];
    NSMutableArray *inBlocks = [NSMutableArray array];
    NSMutableArray *ranges = [NSMutableArray array];
    NSMutableArray *uncertains = [NSMutableArray array];
    [pf _scanContent:src macros:macros lineActives:actives
        inBlockStarts:inBlocks ranges:ranges uncertains:uncertains];
    NSArray *matches = [GWHeaderRegex() matchesInString:src
                                                options:0
                                                  range:NSMakeRange(0, [src length])];
    PASS([matches count] == 2, "both imports are matched");
    PASS(![pf _shouldSkipHeaderAtMatch:matches[0] inContent:src
                               actives:actives inBlocks:inBlocks ranges:ranges],
         "an import inside an include guard is compiled");
    PASS(![pf _isUncertainMatch:matches[0] ranges:ranges uncertains:uncertains],
         "an import inside an include guard is certain");
    PASS([pf _shouldSkipHeaderAtMatch:matches[1] inContent:src
                              actives:actives inBlocks:inBlocks ranges:ranges],
         "an #ifndef of an unknown macro that is no guard is still skipped");

    NSString *src2 = @"#if !defined(GUARD_H)\n#define GUARD_H 1\n#include <bar.h>\n#endif\n";
    NSMutableArray *a2 = [NSMutableArray array];
    NSMutableArray *b2 = [NSMutableArray array];
    NSMutableArray *r2 = [NSMutableArray array];
    [pf _scanContent:src2 macros:[pf _macroEnvironment] lineActives:a2
        inBlockStarts:b2 ranges:r2];
    NSArray *m2 = [GWHeaderRegex() matchesInString:src2 options:0
                                             range:NSMakeRange(0, [src2 length])];
    PASS([m2 count] == 1 && ![pf _shouldSkipHeaderAtMatch:m2[0] inContent:src2
                                                 actives:a2 inBlocks:b2 ranges:r2],
         "an #if !defined() include guard is recognized too");
    [pf release];
  }

  /* The compiler's own macros say which system this is: code for another
     system is dead, code for this one is compiled. */
  {
    GWBuildPreflight *pf = [GWBuildPreflight new];
    NSString *src = @"#ifdef __NetBSD__\n#include <pcap.h>\n#endif\n"
                     "#if defined(__linux__) || defined(__FreeBSD__) || defined(__OpenBSD__)\n"
                     "#include <unistd.h>\n#endif\n";
    NSMutableDictionary *macros = [pf _macroEnvironment];
    NSMutableArray *actives = [NSMutableArray array];
    NSMutableArray *inBlocks = [NSMutableArray array];
    NSMutableArray *ranges = [NSMutableArray array];
    [pf _scanContent:src macros:macros lineActives:actives
        inBlockStarts:inBlocks ranges:ranges];
    NSArray *matches = [GWHeaderRegex() matchesInString:src
                                                options:0
                                                  range:NSMakeRange(0, [src length])];
    PASS([matches count] == 2, "both system imports are matched");
#if defined(__NetBSD__)
    PASS(YES, "running on NetBSD; skipped the foreign-system case");
#else
    PASS([pf _shouldSkipHeaderAtMatch:matches[0] inContent:src
                              actives:actives inBlocks:inBlocks ranges:ranges],
         "an import for another system (__NetBSD__) is skipped");
#endif
    PASS(![pf _shouldSkipHeaderAtMatch:matches[1] inContent:src
                               actives:actives inBlocks:inBlocks ranges:ranges],
         "an import for this system is compiled");
    [pf release];
  }

  /* Sources and -D flags a makefile sets only under a make conditional may
     not be part of this build: the sources are optional and the flags are
     left unknown. */
  {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"t_PreflightCond-%d", (int)getpid()]];
    [fm createDirectoryAtPath: root withIntermediateDirectories: YES
                   attributes: nil error: NULL];
    for (NSString *name in @[@"Always.m", @"Goom.m"])
      {
        [@"#import <Foundation/Foundation.h>\n" writeToFile:
          [root stringByAppendingPathComponent: name]
          atomically: YES encoding: NSUTF8StringEncoding error: NULL];
      }
    NSString *makefile = [root stringByAppendingPathComponent: @"GNUmakefile"];
    [@"App_OBJC_FILES = Always.m\n"
      "ADDITIONAL_CPPFLAGS += -DALWAYS=1\n"
      "ifeq (yes,$(enable-goom))\n"
      "App_OBJC_FILES += Goom.m\n"
      "ADDITIONAL_CPPFLAGS += -DGOOM=1\n"
      "endif\n" writeToFile: makefile
      atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    GWBuildPreflight *pf = [[GWBuildPreflight alloc] initWithSourceRoot: root
                                                          makefilePath: makefile];
    NSArray *files = [pf collectSourceFiles];
    NSSet *optional = [pf valueForKey: @"_optionalSources"];
    NSString *always = [[root stringByAppendingPathComponent: @"Always.m"]
      stringByStandardizingPath];
    NSString *goom = [[root stringByAppendingPathComponent: @"Goom.m"]
      stringByStandardizingPath];
    PASS([files count] == 2, "both listed sources are scanned");
    PASS([optional containsObject: goom], "a source listed under ifeq is optional");
    PASS(![optional containsObject: always], "an unconditional source is not optional");
    NSDictionary *flags = [pf macrosFromMakefile: makefile seen: [NSMutableSet set]];
    PASS([flags[@"ALWAYS"] isEqual: @"1"], "an unconditional -D flag is taken");
    PASS(flags[@"GOOM"] == nil, "a -D flag under ifeq is left unknown");
    [pf release];
    [fm removeItemAtPath: root error: NULL];
  }

  /* A UIKit or Mach header behind a target conditional of another Apple
     platform is dead code here and must not be demanded. */
  {
    GWBuildPreflight *pf = [GWBuildPreflight new];
    NSString *src = @"#if defined(TARGET_OS_IPHONE) && TARGET_OS_IPHONE\n"
                     "#import <CFNetwork/CFNetwork.h>\n#endif\n"
                     "#ifdef __MACH__\n#include <mach-o/arch.h>\n#endif\n";
    NSMutableDictionary *macros = [pf _macroEnvironment];
    NSMutableArray *actives = [NSMutableArray array];
    NSMutableArray *inBlocks = [NSMutableArray array];
    NSMutableArray *ranges = [NSMutableArray array];
    [pf _scanContent:src macros:macros lineActives:actives
        inBlockStarts:inBlocks ranges:ranges];
    NSArray *matches = [GWHeaderRegex() matchesInString:src
                                                options:0
                                                  range:NSMakeRange(0, [src length])];
    PASS([matches count] == 2, "both Apple-only imports are matched");
    PASS([pf _shouldSkipHeaderAtMatch:matches[0] inContent:src
                              actives:actives inBlocks:inBlocks ranges:ranges],
         "an import under TARGET_OS_IPHONE is skipped");
    PASS([pf _shouldSkipHeaderAtMatch:matches[1] inContent:src
                              actives:actives inBlocks:inBlocks ranges:ranges],
         "an import under __MACH__ is skipped");
    [pf release];
  }

  /* A project switches features off with -D flags in its makefile, and the
     sources guard the feature's imports with the same macro.  Without reading
     those flags the preflight demands the libraries of every feature the
     build does not compile. */
  {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"t_PreflightD-%d", (int)getpid()]];
    [fm createDirectoryAtPath: root withIntermediateDirectories: YES
                   attributes: nil error: NULL];
    NSString *makefile = [root stringByAppendingPathComponent: @"GNUmakefile"];
    [@"PORTS = -DENABLE_IRC=1 -DENABLE_SILC=0 -UHAVE_WIDGET\n"
      "ADDITIONAL_CPPFLAGS += $(PORTS)\nApp_OBJC_FILES = Built.m\n"
      writeToFile: makefile atomically: YES encoding: NSUTF8StringEncoding error: NULL];

    GWBuildPreflight *pf = [[GWBuildPreflight alloc] initWithSourceRoot: root
                                                          makefilePath: makefile];
    NSString *src = @"#if ENABLE(SILC)\n#include <libsilc/silcincludes.h>\n#endif\n"
                     "#if ENABLE(IRC)\n#include <irc/irc.h>\n#endif\n"
                     "#ifdef HAVE_WIDGET\n#include <widget/widget.h>\n#endif\n"
                     "#undef ENABLE_IRC\n#if ENABLE(IRC)\n#include <irc/late.h>\n#endif\n";
    NSMutableDictionary *macros = [pf _macroEnvironment];
    NSMutableArray *actives = [NSMutableArray array];
    NSMutableArray *inBlocks = [NSMutableArray array];
    NSMutableArray *ranges = [NSMutableArray array];
    [pf _scanContent:src macros:macros lineActives:actives
        inBlockStarts:inBlocks ranges:ranges];
    NSArray *matches = [GWHeaderRegex() matchesInString:src
                                                options:0
                                                  range:NSMakeRange(0, [src length])];
    PASS([matches count] == 4, "all four guarded imports are matched");
    PASS([pf _shouldSkipHeaderAtMatch:matches[0] inContent:src
                              actives:actives inBlocks:inBlocks ranges:ranges],
         "an import of a feature switched off with -D is skipped");
    PASS(![pf _shouldSkipHeaderAtMatch:matches[1] inContent:src
                               actives:actives inBlocks:inBlocks ranges:ranges],
         "an import of a feature switched on with -D is required");
    PASS([pf _shouldSkipHeaderAtMatch:matches[2] inContent:src
                              actives:actives inBlocks:inBlocks ranges:ranges],
         "an import under a macro the makefile undefines is skipped");
    PASS([pf _shouldSkipHeaderAtMatch:matches[3] inContent:src
                              actives:actives inBlocks:inBlocks ranges:ranges],
         "an import after the file undefines the switch is skipped");
    [pf release];
    [fm removeItemAtPath: root error: NULL];
  }

  /* A repository carries headers for code it does not build; one is only part
     of the build when something compiled imports it, directly or through
     another header. */
  {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"t_PreflightR-%d", (int)getpid()]];
    [fm createDirectoryAtPath: root withIntermediateDirectories: YES
                   attributes: nil error: NULL];
    [@"#import \"Reached.h\"\n" writeToFile:
      [root stringByAppendingPathComponent: @"Built.m"]
      atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    [@"#include <reached/reached.h>\n" writeToFile:
      [root stringByAppendingPathComponent: @"Reached.h"]
      atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    [@"#include <orphan/orphan.h>\n" writeToFile:
      [root stringByAppendingPathComponent: @"Orphan.h"]
      atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    NSString *makefile = [root stringByAppendingPathComponent: @"GNUmakefile"];
    [@"App_OBJC_FILES = Built.m\n" writeToFile: makefile
      atomically: YES encoding: NSUTF8StringEncoding error: NULL];

    GWBuildPreflight *pf = [[GWBuildPreflight alloc] initWithSourceRoot: root
                                                          makefilePath: makefile];
    GWHeaderDatabase *db = [GWHeaderDatabase sharedDatabase];
    if (![db isOpen]) {
      PASS(YES, "headers.db not readable; skipped reachability case");
    } else {
      [pf resolveMissingPackagesInFiles: [pf collectSourceFiles]
                              database: db
                                distro: [db databaseDistroForCurrentOS]];
      NSString *unresolved = [[pf unresolvedHeaders] componentsJoinedByString: @" "];
      PASS([unresolved rangeOfString: @"reached/reached.h"].location != NSNotFound,
           "a header an imported header needs is required");
      PASS([unresolved rangeOfString: @"orphan/orphan.h"].location == NSNotFound,
           "a header nothing compiled imports is not required");
    }
    [pf release];
    [fm removeItemAtPath: root error: NULL];
  }

  /* Code that may not be built here gets no package guessed from a file
     name: <sys/in.h> in the #else of #ifndef WINS must not offer whatever
     package ships some in.h. */
  {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"t_PreflightG-%d", (int)getpid()]];
    [fm createDirectoryAtPath: root withIntermediateDirectories: YES
                   attributes: nil error: NULL];
    [@"#ifndef WINS\n#include <netinet/in.h>\n#else\n#include <sys/in.h>\n#endif\n"
      writeToFile: [root stringByAppendingPathComponent: @"Socket.m"]
      atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    NSString *makefile = [root stringByAppendingPathComponent: @"GNUmakefile"];
    [@"App_OBJC_FILES = Socket.m\n" writeToFile: makefile
      atomically: YES encoding: NSUTF8StringEncoding error: NULL];

    GWBuildPreflight *pf = [[GWBuildPreflight alloc] initWithSourceRoot: root
                                                          makefilePath: makefile];
    GWHeaderDatabase *db = [GWHeaderDatabase sharedDatabase];
    if (![db isOpen]) {
      PASS(YES, "headers.db not readable; skipped the guessing case");
    } else {
      NSArray *packages = [pf resolveMissingPackagesInFiles: [pf collectSourceFiles]
                                                   database: db
                                                     distro: [db databaseDistroForCurrentOS]];
      PASS([packages count] == 0,
           "no package is guessed for an uncertain import (got %s)",
           [[packages description] UTF8String]);
      PASS([[pf optionalUnresolvedHeaders] containsObject: @"sys/in.h"],
           "the uncertain import is reported as optional");
      PASS(![[pf unresolvedHeaders] containsObject: @"sys/in.h"],
           "the uncertain import does not stop the build");
    }
    [pf release];
    [fm removeItemAtPath: root error: NULL];
  }

  [arp release];
  return 0;
}
