/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
/* t_SessionWelcome.m - when the session starts Setup Assistant at the first
 * login of an account, and that it is started detached with the argument
 * that tells it so.  Headless. */
#import <Foundation/Foundation.h>
#import "Testing.h"
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>
#include "SessionWelcome.h"

static NSString *makeDirectory(NSString *path)
{
  [[NSFileManager defaultManager] createDirectoryAtPath:path
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  return path;
}

static void writeFile(NSString *path, NSString *text, int mode)
{
  [text writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  chmod([path fileSystemRepresentation], mode);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *root = makeDirectory([NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat:@"t_SessionWelcome.%d", (int)getpid()]]);
  NSString *home = makeDirectory([root stringByAppendingPathComponent:@"home"]);
  NSString *program = [root stringByAppendingPathComponent:@"SetupAssistant"];
  NSString *report = [root stringByAppendingPathComponent:@"arguments"];
  char marker[4096];
  char small[8];

  START_SET("the marker in the home folder")
    PASS(GSSessionWelcomeMarker("/home/x", marker, sizeof(marker)) == 0
      && strcmp(marker, "/home/x/Library/Preferences/.SetupAssistantDone") == 0,
      "the marker is Library/Preferences/.SetupAssistantDone");
    PASS(GSSessionWelcomeMarker("/home/x", small, sizeof(small)) == -1,
      "a path that does not fit is refused");
    PASS(GSSessionWelcomeMarker(NULL, marker, sizeof(marker)) == -1,
      "no home folder, no marker");
    PASS(GSSessionWelcomeMarker("", marker, sizeof(marker)) == -1,
      "an empty home folder is no home folder");
  END_SET("the marker in the home folder")

  START_SET("when the session starts it")
    PASS(!GSSessionWelcomeWanted([home fileSystemRepresentation], [program fileSystemRepresentation]),
      "not when Setup Assistant is not installed");
    PASS(GSSessionWelcomeCheck([home fileSystemRepresentation], [program fileSystemRepresentation])
      == GSSessionWelcomeMissing, "which the session logs, at the first login only");
    writeFile(program, @"#!/bin/sh\necho \"$@\" > \"$(dirname \"$0\")/arguments\"\n", 0644);
    PASS(!GSSessionWelcomeWanted([home fileSystemRepresentation], [program fileSystemRepresentation]),
      "not when the program cannot be run");
    chmod([program fileSystemRepresentation], 0755);
    PASS(GSSessionWelcomeWanted([home fileSystemRepresentation], [program fileSystemRepresentation]),
      "at the first login of an account");
    PASS(!GSSessionWelcomeWanted(NULL, [program fileSystemRepresentation]),
      "not without a home folder to remember it in");
    makeDirectory([home stringByAppendingPathComponent:@"Library/Preferences"]);
    writeFile([home stringByAppendingPathComponent:@"Library/Preferences/.SetupAssistantDone"], @"", 0644);
    PASS(!GSSessionWelcomeWanted([home fileSystemRepresentation], [program fileSystemRepresentation]),
      "not once the account has seen it");
    PASS(GSSessionWelcomeCheck([home fileSystemRepresentation], "/nonexistent/SetupAssistant")
      == GSSessionWelcomeNotWanted, "nor logged then, when it is gone");
  END_SET("when the session starts it")

  START_SET("it is started detached")
    pid_t pid = GSSessionStartWelcome([program fileSystemRepresentation]);
    int waited = 0;
    PASS(pid > 0, "the started program's pid is returned");
    /* The program is a grandchild, reparented to init: nothing is left for
     * the session to wait for. */
    errno = 0;
    PASS(waitpid(-1, NULL, WNOHANG) == -1 && errno == ECHILD,
      "the session has no child left to reap");
    while (![[NSFileManager defaultManager] fileExistsAtPath:report] && waited < 200)
      {
        usleep(10000);
        waited++;
      }
    NSString *arguments = [NSString stringWithContentsOfFile:report
                                                    encoding:NSUTF8StringEncoding
                                                       error:NULL];
    PASS_EQUAL(arguments, @"-SAStartedAtLogin YES\n",
      "it is told that the session started it");
    PASS(GSSessionStartWelcome([[root stringByAppendingPathComponent:@"missing"] fileSystemRepresentation]) > 0,
      "a program that cannot be run still leaves no child behind");
    errno = 0;
    PASS(waitpid(-1, NULL, WNOHANG) == -1 && errno == ECHILD,
      "nor after a failed start");
  END_SET("it is started detached")

  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  [arp release];
  return 0;
}
