/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "SharingCloud.h"

#include <sys/stat.h>

static const int SharingCloudPort = 5572;
static NSString *const SharingCloudUser = @"gershwin";

@implementation SharingCloud

+ (NSString *)defaultSettingsPath
{
  return [NSHomeDirectory() stringByAppendingPathComponent: @".config/rclone/gershwin-rc.plist"];
}

- (instancetype)initWithSettingsPath:(NSString *)settingsPath rclone:(NSString *)rclone
{
  return [self initWithSettingsPath: settingsPath rclone: rclone port: SharingCloudPort];
}

- (instancetype)initWithSettingsPath:(NSString *)settingsPath
                              rclone:(NSString *)rclone
                                port:(int)port
{
  self = [super init];
  if (self != nil) {
    _settingsPath = [settingsPath copy];
    _rclone = [rclone copy];
    _address = [[NSString alloc] initWithFormat: @"localhost:%d", port];
  }
  return self;
}

- (void)dealloc
{
  [_settingsPath release];
  [_rclone release];
  [_address release];
  [super dealloc];
}

- (NSDictionary *)settings
{
  NSDictionary *settings = [NSDictionary dictionaryWithContentsOfFile: _settingsPath];

  if (![[settings objectForKey: @"URL"] isKindOfClass: [NSString class]]
      || ![[settings objectForKey: @"User"] isKindOfClass: [NSString class]]
      || ![[settings objectForKey: @"Password"] isKindOfClass: [NSString class]]) {
    return nil;
  }
  return settings;
}

- (BOOL)isOn
{
  return [self settings] != nil;
}

/* One call to the daemon with the stored user and password; the answer's
 * HTTP status, or 0 when nothing answered. */
- (NSInteger)call:(NSString *)method
{
  NSDictionary *settings = [self settings];
  NSString *pair;
  NSMutableURLRequest *request;
  NSHTTPURLResponse *response = nil;

  if (settings == nil) {
    return 0;
  }
  pair = [NSString stringWithFormat: @"%@:%@", [settings objectForKey: @"User"],
                                     [settings objectForKey: @"Password"]];
  request = [NSMutableURLRequest
    requestWithURL: [NSURL URLWithString: method
                            relativeToURL: [NSURL URLWithString: [settings objectForKey: @"URL"]]]];
  [request setHTTPMethod: @"POST"];
  [request setHTTPBody: [@"{}" dataUsingEncoding: NSASCIIStringEncoding]];
  [request setValue: @"application/json" forHTTPHeaderField: @"Content-Type"];
  [request setValue: [@"Basic " stringByAppendingString:
                                  [[pair dataUsingEncoding: NSUTF8StringEncoding]
                                    base64EncodedStringWithOptions: 0]]
    forHTTPHeaderField: @"Authorization"];
  [request setTimeoutInterval: 1.0];
  if ([NSURLConnection sendSynchronousRequest: request
                            returningResponse: (NSURLResponse **)&response
                                        error: NULL]
        == nil
      || response == nil) {
    return 0;
  }
  return [response statusCode];
}

- (BOOL)isRunning
{
  return [self call: @"rc/noop"] == 200;
}

/* 24 random bytes from the system, as text. */
static NSString *SharingCloudNewPassword(void)
{
  NSFileHandle *random = [NSFileHandle fileHandleForReadingAtPath: @"/dev/urandom"];
  NSData *bytes = [random readDataOfLength: 24];

  [random closeFile];
  if ([bytes length] != 24) {
    return nil;
  }
  return [bytes base64EncodedStringWithOptions: 0];
}

/* Written to a file that is the owner's only from its creation on, so the
 * password is never readable by others, not even for a moment. */
- (BOOL)writeSettings:(NSDictionary *)settings
{
  NSString *folder = [_settingsPath stringByDeletingLastPathComponent];
  NSString *temporary = [_settingsPath stringByAppendingString: @".new"];
  NSData *data = [NSPropertyListSerialization dataWithPropertyList: settings
                                                            format: NSPropertyListXMLFormat_v1_0
                                                           options: 0
                                                             error: NULL];
  NSDictionary *ownerOnly = [NSDictionary dictionaryWithObject: [NSNumber numberWithShort: 0600]
                                                        forKey: NSFilePosixPermissions];
  NSFileManager *fm = [NSFileManager defaultManager];

  [fm createDirectoryAtPath: folder
    withIntermediateDirectories: YES
                     attributes: [NSDictionary dictionaryWithObject: [NSNumber numberWithShort: 0700]
                                                             forKey: NSFilePosixPermissions]
                          error: NULL];
  [fm removeItemAtPath: temporary error: NULL];
  if (data == nil || ![fm createFileAtPath: temporary contents: data attributes: ownerOnly]) {
    return NO;
  }
  return rename([temporary fileSystemRepresentation], [_settingsPath fileSystemRepresentation]) == 0;
}

- (BOOL)turnOn:(NSString **)problem
{
  NSDictionary *settings = [self settings];
  NSMutableDictionary *environment;
  NSString *logFolder;
  NSTask *task;

  if (_rclone == nil) {
    *problem = @"rclone is not installed.";
    return NO;
  }
  /* Kept settings keep a daemon that Workspace started with them usable. */
  if (settings == nil) {
    NSString *password = SharingCloudNewPassword();

    if (password == nil) {
      *problem = @"No password could be made for Cloud Storage.";
      return NO;
    }
    settings = [NSDictionary
      dictionaryWithObjectsAndKeys: [NSString stringWithFormat: @"http://%@/", _address], @"URL",
                                    SharingCloudUser, @"User", password, @"Password", nil];
    if (![self writeSettings: settings]) {
      *problem = [NSString stringWithFormat: @"%@ could not be written.", _settingsPath];
      return NO;
    }
  }
  if ([self isRunning]) {
    return YES;
  }

  logFolder = [NSHomeDirectory() stringByAppendingPathComponent: @".cache/rclone"];
  [[NSFileManager defaultManager] createDirectoryAtPath: logFolder
                            withIntermediateDirectories: YES
                                             attributes: nil
                                                  error: NULL];
  environment = [[[[NSProcessInfo processInfo] environment] mutableCopy] autorelease];
  [environment setObject: [settings objectForKey: @"User"] forKey: @"RCLONE_RC_USER"];
  [environment setObject: [settings objectForKey: @"Password"] forKey: @"RCLONE_RC_PASS"];

  task = [[NSTask new] autorelease];
  [task setLaunchPath: _rclone];
  [task setArguments: [NSArray arrayWithObjects: @"rcd", @"--rc-addr", _address,
                                                 @"--log-file",
                                                 [logFolder stringByAppendingPathComponent:
                                                              @"gershwin-rcd.log"],
                                                 nil]];
  [task setEnvironment: environment];
  [task setStandardInput: [NSFileHandle fileHandleWithNullDevice]];
  [task setStandardOutput: [NSFileHandle fileHandleWithNullDevice]];
  [task setStandardError: [NSFileHandle fileHandleWithNullDevice]];
  NS_DURING
  {
    [task launch];
  }
  NS_HANDLER
  {
    *problem = [localException reason];
    NS_VALUERETURN(NO, BOOL);
  }
  NS_ENDHANDLER
  return YES;
}

- (void)turnOff
{
  /* rclone unmounts what it mounted when it quits. */
  [self call: @"core/quit"];
  [[NSFileManager defaultManager] removeItemAtPath: _settingsPath error: NULL];
}

@end
