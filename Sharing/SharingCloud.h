/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Cloud Storage: rclone's remote control daemon ("rclone rcd"), through
 * which Workspace's Cloud context menu reaches cloud services.
 *
 * The daemon holds the passwords of every storage the user set up, so it
 * listens on localhost only and answers only to a user and password made
 * up when Cloud Storage is turned on.  They are kept in the settings file,
 * readable by its owner only, which also tells Workspace that Cloud
 * Storage is on: Workspace reads it, and starts the daemon again after the
 * next login.  Turning Cloud Storage off stops the daemon and removes the
 * file.  The settings file is a property list:
 *
 *   URL       http://localhost:5572/ (the address of the daemon)
 *   User      the user the daemon answers to
 *   Password  its password
 *
 * The password reaches the daemon through its environment, which only the
 * same user can read, never as an argument in the process list. */
@interface SharingCloud : NSObject
{
  NSString *_settingsPath;
  NSString *_rclone;
  NSString *_address;
}

/* ~/.config/rclone/gershwin-rc.plist, beside rclone's own configuration. */
+ (NSString *)defaultSettingsPath;

/* The daemon listens on localhost:5572, rclone's usual port. */
- (instancetype)initWithSettingsPath:(NSString *)settingsPath rclone:(NSString *)rclone;

/* The same on another port of localhost. */
- (instancetype)initWithSettingsPath:(NSString *)settingsPath
                              rclone:(NSString *)rclone
                                port:(int)port;

/* Turned on: the settings file exists. */
- (BOOL)isOn;

/* The daemon answers to the stored user and password. */
- (BOOL)isRunning;

/* Turns Cloud Storage on: keeps the settings (or makes new ones) and
 * starts the daemon unless it is running.  NO and the reason when it could
 * not be started. */
- (BOOL)turnOn:(NSString **)problem;

/* Stops the daemon and removes the settings. */
- (void)turnOff;

@end
