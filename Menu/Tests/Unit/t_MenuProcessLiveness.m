/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Whether a process still runs: a running one does, an ended one that its
   parent has not reaped yet (a zombie) does not, nor one that is gone. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MenuProcessLiveness.h"

#include <sys/wait.h>
#include <unistd.h>

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("the state letter of a Linux stat line")
    PASS(MenuProcStatState(@"1234 (gs-client) S 1 2 3") == 'S', "a sleeping process");
    PASS(MenuProcStatState(@"1234 (a) (b) Z 1 2 3") == 'Z',
         "a name with parentheses and spaces is skipped");
    PASS(MenuProcStatState(@"1234 (name") == 0, "a line cut short has none");
    PASS(MenuProcStatState(@"1234 (name)") == 0, "nor one that ends after the name");
    PASS(MenuProcStatState(nil) == 0, "nor no line at all");
  END_SET("the state letter of a Linux stat line")

  START_SET("processes")
    PASS(MenuProcessIsAlive(getpid()), "this process runs");
    PASS(MenuProcessIsAlive(1), "the init process runs, though it is someone else's");
    PASS(!MenuProcessIsAlive(0), "pid 0 is no process");
    PASS(!MenuProcessIsAlive(-1), "nor a negative one");

    pid_t child = fork();
    if (child == 0)
      {
        _exit(0);
      }
    /* Give the child time to end; it stays a zombie until waitpid. */
    usleep(200000);
#if defined(__linux__) || defined(__FreeBSD__)
    PASS(!MenuProcessIsAlive(child), "an ended child not yet reaped has ended");
#endif
#if defined(__linux__)
    PASS(MenuProcessNamedByWindow(child) == 0,
         "a number without a program behind it is no window's process");
#endif
    waitpid(child, NULL, 0);
    PASS(!MenuProcessIsAlive(child), "a reaped child is gone");
    PASS(MenuProcessNamedByWindow(getpid()) == getpid(), "a program of this user is");
    PASS(MenuProcessNamedByWindow(0) == 0, "no number, no process");
  END_SET("processes")

  [pool release];
  return 0;
}
