/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_SharingCloud.m - turning Cloud Storage on stores a user and password
 * for the daemon where only the user can read them, and starts rclone with
 * them in its environment rather than its arguments; turning it off
 * removes them.  rclone is a script that writes down how it was started. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include <sys/stat.h>
#include "../SharingCloud.m"

static NSString *WaitForFile(NSString *path)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 5.0];

  while (![[NSFileManager defaultManager] fileExistsAtPath: path] && [limit timeIntervalSinceNow] > 0) {
    [NSThread sleepForTimeInterval: 0.02];
  }
  [NSThread sleepForTimeInterval: 0.1];
  return [NSString stringWithContentsOfFile: path encoding: NSUTF8StringEncoding error: NULL];
}

static int Mode(NSString *path)
{
  struct stat st;

  return stat([path fileSystemRepresentation], &st) == 0 ? (int)(st.st_mode & 0777) : -1;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
    stringByAppendingPathComponent: [NSString stringWithFormat: @"t_SharingCloud-%d", getpid()]];
  NSString *settingsPath = [dir stringByAppendingPathComponent: @"config/rclone/gershwin-rc.plist"];
  NSString *rclone = [dir stringByAppendingPathComponent: @"rclone"];
  NSString *record = [dir stringByAppendingPathComponent: @"started"];
  /* A port nothing listens on, whatever runs on this computer. */
  int port = 40000 + getpid() % 20000;
  SharingCloud *cloud = [[SharingCloud alloc] initWithSettingsPath: settingsPath rclone: rclone
                                                              port: port];
  NSString *problem = nil;
  NSDictionary *settings;
  NSString *password;
  NSString *started;

  [fm createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];
  [[NSString stringWithFormat: @"#!/bin/sh\n"
                               @"echo \"args: $*\" > %@.tmp\n"
                               @"echo \"user: $RCLONE_RC_USER\" >> %@.tmp\n"
                               @"echo \"pass: $RCLONE_RC_PASS\" >> %@.tmp\n"
                               @"mv %@.tmp %@\n",
                               record, record, record, record, record]
    writeToFile: rclone atomically: NO encoding: NSUTF8StringEncoding error: NULL];
  chmod([rclone fileSystemRepresentation], 0755);

  PASS(![cloud isOn], "Cloud Storage starts out off");

  PASS([cloud turnOn: &problem], "it can be turned on");
  settings = [NSDictionary dictionaryWithContentsOfFile: settingsPath];
  password = [settings objectForKey: @"Password"];
  PASS(([cloud isOn]
          && [[settings objectForKey: @"URL"]
               isEqual: [NSString stringWithFormat: @"http://localhost:%d/", port]]
          && [[settings objectForKey: @"User"] isEqual: @"gershwin"] && [password length] == 32),
       "which stores where the daemon is and a user with a new password");
  PASS(Mode(settingsPath) == 0600 && Mode([settingsPath stringByDeletingLastPathComponent]) == 0700,
       "readable by the user only");

  started = WaitForFile(record);
  PASS((started != nil
          && [started rangeOfString: [NSString stringWithFormat: @"args: rcd --rc-addr localhost:%d "
                                                                 @"--log-file ",
                                                                 port]]
                   .location
               != NSNotFound),
       "rclone is started as the remote control daemon on localhost");
  PASS((started != nil && [started rangeOfString: @"user: gershwin\n"].location != NSNotFound
          && [started rangeOfString: [NSString stringWithFormat: @"pass: %@\n", password]].location
               != NSNotFound),
       "with the user and password in its environment");
  PASS(started != nil && password != nil
         && [[[started componentsSeparatedByString: @"\n"] objectAtIndex: 0] rangeOfString: password]
                .location
              == NSNotFound,
       "and the password not among its arguments, where any user could read it");
  PASS(![cloud isRunning], "a daemon that does not answer is not running");

  [fm removeItemAtPath: record error: NULL];
  PASS([cloud turnOn: &problem]
         && [[[NSDictionary dictionaryWithContentsOfFile: settingsPath] objectForKey: @"Password"]
              isEqual: password],
       "turned on again, it keeps the password a running daemon may have been started with");
  WaitForFile(record);

  [cloud turnOff];
  PASS(![cloud isOn] && ![fm fileExistsAtPath: settingsPath],
       "turned off, the settings are gone, and with them the Cloud menu of Workspace");

  {
    SharingCloud *without = [[[SharingCloud alloc] initWithSettingsPath: settingsPath rclone: nil]
                              autorelease];

    PASS(![without turnOn: &problem] && [problem rangeOfString: @"rclone"].location != NSNotFound
           && ![without isOn],
         "without rclone it cannot be turned on, and says why");
  }

  [cloud release];
  [fm removeItemAtPath: dir error: NULL];
  [arp release];
  return 0;
}
