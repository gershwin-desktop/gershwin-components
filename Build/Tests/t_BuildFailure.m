/* t_BuildFailure.m - ObjectTesting coverage for the lines a failed build's
   dialog leads with: the compiler's errors, or else the line make reports
   the failure after, rather than the first lines of the output.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "GWBuildFailure.h"
#include "../GWBuildFailure.m"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSArray *lines;

  START_SET("a script that stops the build")
    lines = [GWBuildFailure reasonLinesInOutput:
      @"Preflight: scanning sources for system headers...\n"
      @"Preflight: all headers available; nothing to install.\n"
      @"This is gnustep-make 2.9.3. Type 'gmake print-gnustep-make-help' for help.\n"
      @"rm -rf WebKitBundle/stage\n"
      @"sh WebKitBundle/fetch-webkit.sh WebKitBundle/stage /System/Library/Libraries\n"
      @"fetch-webkit.sh: the WebKit release binaries run on NextBSD only\n"
      @"gmake: *** [GNUmakefile:65: WebKitBundle/stage/.done] Error 1\n"];
    PASS_EQUAL(lines, (@[@"fetch-webkit.sh: the WebKit release binaries run on NextBSD only"]),
               "the script's message is the reason, not make's own line")
  END_SET("a script that stops the build")

  START_SET("make in a subdirectory")
    lines = [GWBuildFailure reasonLinesInOutput:
      @"Making all in Tools...\n"
      @"cp: cannot stat 'Resources/Missing.tiff': No such file or directory\n"
      @"\n"
      @"gmake[2]: *** [rules.make:12: copy] Error 1\n"
      @"gmake[1]: *** [Master/rules.make:300: internal-all] Error 2\n"
      @"gmake: *** [GNUmakefile:20: all] Error 2\n"];
    PASS_EQUAL(lines, (@[@"cp: cannot stat 'Resources/Missing.tiff': No such file or directory"]),
               "empty lines and the nested make lines are skipped")
  END_SET("make in a subdirectory")

  START_SET("compiler errors")
    lines = [GWBuildFailure reasonLinesInOutput:
      @" Compiling file Source/A.m ...\n"
      @"Source/A.m:12:5: warning: unused variable 'x'\n"
      @"Source/A.m:20:3: error: use of undeclared identifier 'foo'\n"
      @"   20 |   foo();\n"
      @"Source/B.m:4:9: fatal error: 'Missing.h' file not found\n"
      @"2 errors generated.\n"
      @"gmake[3]: *** [rules.make:1: obj/A.o] Error 1\n"
      @"gmake: *** [GNUmakefile:20: all] Error 2\n"];
    PASS_EQUAL(lines, (@[@"Source/A.m:20:3: error: use of undeclared identifier 'foo'",
                         @"Source/B.m:4:9: fatal error: 'Missing.h' file not found"]),
               "the errors are the reason, warnings are not")
  END_SET("compiler errors")

  START_SET("linker errors")
    lines = [GWBuildFailure reasonLinesInOutput:
      @" Linking app Foo ...\n"
      @"ld.lld: error: undefined symbol: GSFoo\n"
      @">>> referenced by main.m\n"
      @"clang: error: linker command failed with exit code 1\n"
      @"gmake: *** [GNUmakefile:20: all] Error 2\n"];
    PASS_EQUAL(lines, (@[@"ld.lld: error: undefined symbol: GSFoo",
                         @"clang: error: linker command failed with exit code 1"]),
               "the linker's errors are the reason")
  END_SET("linker errors")

  START_SET("many compiler errors")
    {
      NSMutableString *output = [NSMutableString string];
      int i;

      for (i = 0; i < 30; i++)
        {
          [output appendFormat: @"a.m:%d:1: error: e%d\n", i + 1, i];
        }
      lines = [GWBuildFailure reasonLinesInOutput: output];
      PASS([lines count] == 10, "only the first ten errors")
      PASS_EQUAL([lines objectAtIndex: 0], @"a.m:1:1: error: e0", "starting with the first")
    }
  END_SET("many compiler errors")

  START_SET("no recognizable reason")
    PASS([[GWBuildFailure reasonLinesInOutput: @"Preflight: all headers available\n"] count] == 0,
         "no reason when neither the compiler nor make said one")
    PASS([[GWBuildFailure reasonLinesInOutput: @"gmake: *** No rule to make target 'all'.  Stop.\n"]
           isEqual: (@[@"gmake: *** No rule to make target 'all'.  Stop."])],
         "make's own line when nothing came before it")
  END_SET("no recognizable reason")

  [pool release];
  return 0;
}
