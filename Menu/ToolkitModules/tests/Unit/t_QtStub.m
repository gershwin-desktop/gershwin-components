/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The Qt plugin stub finds the core next to itself, also in a program that
 * has already loaded another library exporting qt_plugin_instance, as
 * qterminal does with libqtermwidget6.  The stub, a stand-in for that library
 * and a stand-in core are compiled into a folder of the test's own. */

#define _GNU_SOURCE
#import <Foundation/Foundation.h>
#import "Testing.h"
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>

static NSString *Folder;

static BOOL Compile(NSString *source, NSString *output, NSString *flags)
{
  NSString *cc = [[[NSProcessInfo processInfo] environment] objectForKey:@"CC"];
  if ([cc length] == 0)
    {
      cc = @"cc";
    }
  NSString *src = [Folder stringByAppendingPathComponent:@"src.c"];
  [source writeToFile:src atomically:YES encoding:NSUTF8StringEncoding error:NULL];
  NSString *command = [NSString stringWithFormat:@"%@ -std=gnu11 -fPIC -shared %@ -o '%@' '%@' 2>&1",
                                cc, flags, output, src];
  return system([command UTF8String]) == 0;
}

int main(void)
{
  @autoreleasepool
    {
      Folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
                  [NSString stringWithFormat:@"t_QtStub-%d", (int)getpid()]];
      NSFileManager *fm = [NSFileManager defaultManager];
      NSArray *dirs = [NSArray arrayWithObjects:@"plugins/platformthemes", @"plugins/lib",
                                @"program/lib", nil];
      for (NSString *dir in dirs)
        {
          [fm createDirectoryAtPath:[Folder stringByAppendingPathComponent:dir]
        withIntermediateDirectories:YES attributes:nil error:NULL];
        }
      NSString *marker = [Folder stringByAppendingPathComponent:@"core-started"];
      NSString *other = [Folder stringByAppendingPathComponent:@"program/lib/libother.so"];
      NSString *core = [Folder stringByAppendingPathComponent:@"plugins/lib/libgad-qt-core.so"];
      NSString *stub = [Folder stringByAppendingPathComponent:@"plugins/platformthemes/libgad-qt6-8.so"];
      NSString *qtDir = [[[fm currentDirectoryPath] stringByAppendingPathComponent:@"../../qt"]
                          stringByStandardizingPath];

      BOOL built = Compile(@"void *qt_plugin_instance(void) { return 0; }\n", other, @"")
        && Compile([NSString stringWithFormat:
                     @"#include <stdio.h>\nvoid gad_qt_start(void) { FILE *f = fopen(\"%@\", \"w\"); if (f) fclose(f); }\n",
                     marker], core, @"")
        && Compile([NSString stringWithContentsOfFile:[qtDir stringByAppendingPathComponent:@"qtplugin.c"]
                                             encoding:NSUTF8StringEncoding error:NULL],
                   stub, [NSString stringWithFormat:@"-DGAD_QT6_MINOR=8 -I'%@'", qtDir]);
      if (!built)
        {
          printf("SKIP: no C compiler to build the stand-in libraries\n");
          [fm removeItemAtPath:Folder error:NULL];
          return 0;
        }

      START_SET("Qt plugin stub")
        /* Loaded into the global scope first, as a library the program
           links is. */
        void *otherHandle = dlopen([other fileSystemRepresentation], RTLD_NOW | RTLD_GLOBAL);
        PASS(otherHandle != NULL, "the program's library exporting qt_plugin_instance is loaded");
        void *stubHandle = dlopen([stub fileSystemRepresentation], RTLD_NOW | RTLD_LOCAL);
        PASS(stubHandle != NULL, "the stub loads");
        void *(*instance)(void) = NULL;
        if (stubHandle != NULL)
          {
            *(void **)&instance = dlsym(stubHandle, "qt_plugin_instance");
          }
        PASS(instance != NULL, "the stub has qt_plugin_instance");
        if (instance != NULL)
          {
            instance();
          }
        PASS([fm fileExistsAtPath:marker],
             "the stub starts the core next to itself, not next to the program's library");
      END_SET("Qt plugin stub")

      [fm removeItemAtPath:Folder error:NULL];
    }
  return 0;
}
