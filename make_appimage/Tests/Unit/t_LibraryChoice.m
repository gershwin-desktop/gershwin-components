/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Which libraries make_appimage leaves to the host system, where it looks
   for the others (ld.so.conf and its includes) and which files of an AppDir
   it treats as programs and libraries to resolve. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "LibraryResolver.h"
#import "LibraryDeployer.h"

@interface LibraryResolver (Tested)
- (BOOL)isExcludedLibrary:(NSString *)name;
- (void)parseLdSoConfAtPath:(NSString *)path;
- (BOOL)fnmatch:(NSString *)pattern string:(NSString *)str;
@end

static void Write(NSString *path, NSData *data)
{
  [[NSFileManager defaultManager] createDirectoryAtPath: [path stringByDeletingLastPathComponent]
                            withIntermediateDirectories: YES attributes: nil error: NULL];
  [data writeToFile: path atomically: YES];
}

static NSData *ELF(void)
{
  static const unsigned char bytes[] = { 0x7f, 'E', 'L', 'F', 2, 1, 1, 0 };
  return [NSData dataWithBytes: bytes length: sizeof(bytes)];
}

static NSData *Text(NSString *s)
{
  return [s dataUsingEncoding: NSUTF8StringEncoding];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_LibraryChoice.%d", getpid()]];
  NSString *appDir = [root stringByAppendingPathComponent: @"AppDir"];
  LibraryDeployer *deployer = [[[LibraryDeployer alloc] initWithAppDir: appDir] autorelease];
  LibraryResolver *resolver = [[[LibraryResolver alloc] initWithAppDir: appDir] autorelease];

  START_SET("libraries left to the host")
  PASS([deployer isExcluded: @"/lib/x86_64-linux-gnu/libc.so.6"], "the C library stays out");
  PASS([deployer isExcluded: @"libc-2.31.so"], "a versioned C library file stays out by its prefix");
  PASS([deployer isExcluded: @"ld-linux-x86-64.so.2"], "the dynamic loader stays out");
  PASS([deployer isExcluded: @"libGL.so.1"], "the graphics driver's library stays out");
  PASS([deployer isExcluded: @"libpthread-2.31.so"], "a versioned thread library stays out");
  PASS(![deployer isExcluded: @"libgnustep-base.so.1.31"], "GNUstep's libraries go in");
  PASS(![deployer isExcluded: @"libcairo.so.2"], "a library merely starting with libc goes in");
  PASS(![deployer isExcluded: @"libmagic.so.1"], "a library merely starting with libm goes in");
  PASS(![deployer isExcluded: @"libdl_helper.so"], "a library merely starting with libdl goes in");
  [deployer setStandalone: YES];
  PASS(![deployer isExcluded: @"libc.so.6"], "a standalone bundle takes even the C library");

  PASS([resolver isExcludedLibrary: @"/usr/lib/libX11.so.6"], "the resolver skips the X library too");
  PASS(![resolver isExcludedLibrary: @"libc-2.31.so"], "the resolver matches only whole names");
  [resolver setStandalone: YES];
  PASS(![resolver isExcludedLibrary: @"libX11.so.6"], "a standalone resolver skips nothing");
  END_SET("libraries left to the host")

  START_SET("library directories")
  NSArray *locations = [resolver libraryLocations];
  PASS_EQUAL([locations objectAtIndex: 0],
             [appDir stringByAppendingPathComponent: @"Resources/GNUstep/Library/Libraries"],
             "the AppDir's own libraries are searched first");
  PASS([locations containsObject: @"/usr/lib"], "the system directories are searched");

  NSString *conf = [root stringByAppendingPathComponent: @"etc/ld.so.conf"];
  Write(conf, Text(@"# libraries\n/opt/first/lib\n\n  /opt/spaced/lib  \nhwcap 0 nosegneg\n"
                   @"include ld.so.conf.d/*.conf\ninclude /nonexistent/*.conf\n/opt/first/lib\n"));
  Write([root stringByAppendingPathComponent: @"etc/ld.so.conf.d/a.conf"], Text(@"/opt/a/lib\n"));
  Write([root stringByAppendingPathComponent: @"etc/ld.so.conf.d/b.conf"], Text(@"/opt/b/lib\n"));
  Write([root stringByAppendingPathComponent: @"etc/ld.so.conf.d/c.disabled"], Text(@"/opt/c/lib\n"));
  NSUInteger before = [locations count];
  [resolver parseLdSoConfAtPath: conf];
  locations = [resolver libraryLocations];
  PASS([locations containsObject: @"/opt/first/lib"], "a directory line is added");
  PASS([locations containsObject: @"/opt/spaced/lib"], "spaces around a directory are trimmed");
  PASS([locations containsObject: @"/opt/a/lib"] && [locations containsObject: @"/opt/b/lib"],
       "an include is read relative to the file, every match of its pattern");
  PASS(![locations containsObject: @"/opt/c/lib"], "a file the pattern does not match is not read");
  PASS([locations count] == before + 4, "comments, hwcap lines and repeated directories add nothing");
  END_SET("library directories")

  START_SET("include patterns")
  PASS([resolver fnmatch: @"*.conf" string: @"x86_64-linux-gnu.conf"], "a leading star matches a suffix");
  PASS([resolver fnmatch: @"libc*" string: @"libc.conf"], "a trailing star matches a prefix");
  PASS([resolver fnmatch: @"*" string: @"anything"], "a lone star matches everything");
  PASS([resolver fnmatch: @"exact.conf" string: @"exact.conf"], "a plain name matches itself");
  PASS(![resolver fnmatch: @"*.conf" string: @"notes.txt"], "another suffix does not match");
  END_SET("include patterns")

  START_SET("programs in the AppDir")
  Write([appDir stringByAppendingPathComponent: @"Calculator"], ELF());
  Write([appDir stringByAppendingPathComponent: @"usr/lib/libfoo.so.1"], ELF());
  Write([appDir stringByAppendingPathComponent: @"usr/lib64/libfoo.so.1"], ELF());
  Write([appDir stringByAppendingPathComponent: @"usr/bin/helper"], ELF());
  Write([appDir stringByAppendingPathComponent: @"usr/share/readme.txt"], Text(@"plain text, not a program"));
  Write([appDir stringByAppendingPathComponent: @"usr/share/tiny"], Text(@"EL"));
  NSArray *elfs = [resolver findAllELFsInAppDir];
  NSMutableArray *names = [NSMutableArray array];
  for (NSString *path in elfs)
    {
      [names addObject: [path lastPathComponent]];
    }
  [names sortUsingSelector: @selector(compare:)];
  PASS_EQUAL(names, (@[@"Calculator", @"helper", @"libfoo.so.1"]),
             "only ELF files count, and a library found twice in lib directories once");
  PASS([[elfs objectAtIndex: 0] hasPrefix: appDir], "the files are given with their full paths");
  END_SET("programs in the AppDir")

  [fm removeItemAtPath: root error: NULL];
  [pool release];
  return 0;
}
