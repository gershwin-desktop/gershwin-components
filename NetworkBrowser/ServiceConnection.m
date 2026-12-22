/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ServiceConnection.h"
#import "ServiceTypeName.h"

/* The first label of a type decides the scheme; TCP types that are not
 * listed keep opening as web pages. */
static NSDictionary *SchemeByName(void)
{
  static NSDictionary *table = nil;

  if (table == nil)
    {
      table = [[NSDictionary alloc] initWithObjectsAndKeys:
        @"https", @"_https", @"ssh", @"_ssh", @"sftp", @"_sftp-ssh",
        @"smb", @"_smb", @"afp", @"_afpovertcp", @"vnc", @"_rfb",
        @"ftp", @"_ftp", @"nfs", @"_nfs", nil];
    }
  return table;
}

static int DefaultPortForScheme(NSString *scheme)
{
  NSDictionary *ports = [NSDictionary dictionaryWithObjectsAndKeys:
    [NSNumber numberWithInt: 80], @"http", [NSNumber numberWithInt: 443], @"https",
    [NSNumber numberWithInt: 22], @"ssh", [NSNumber numberWithInt: 22], @"sftp",
    [NSNumber numberWithInt: 445], @"smb", [NSNumber numberWithInt: 548], @"afp",
    [NSNumber numberWithInt: 5900], @"vnc", [NSNumber numberWithInt: 21], @"ftp",
    [NSNumber numberWithInt: 2049], @"nfs", nil];

  return [[ports objectForKey: scheme] intValue];
}

@implementation ServiceConnection

+ (NSString *)schemeForFullType:(NSString *)fullType
{
  NSString *name;

  if (![ServiceTypeName typeCanOpenInBrowser: fullType])
    {
      return nil;
    }
  name = [[fullType componentsSeparatedByString: @"."] objectAtIndex: 0];
  return [SchemeByName() objectForKey: name] ?: @"http";
}

+ (NSString *)cleanHost:(NSString *)host
{
  while ([host hasSuffix: @"."])
    {
      host = [host substringToIndex: [host length] - 1];
    }
  return [host length] > 0 ? host : nil;
}

+ (NSURL *)URLForFullType:(NSString *)fullType
                     host:(NSString *)host
                     port:(int)port
                     path:(NSString *)path
{
  NSString *scheme = [self schemeForFullType: fullType];
  NSString *clean = [self cleanHost: host];
  NSMutableString *text;

  if (scheme == nil || clean == nil || port <= 0)
    {
      return nil;
    }
  text = [NSMutableString stringWithFormat: @"%@://%@", scheme, clean];
  if (port != DefaultPortForScheme(scheme))
    {
      [text appendFormat: @":%d", port];
    }
  if ([path length] > 0)
    {
      [text appendString: [path hasPrefix: @"/"] ? path
        : [@"/" stringByAppendingString: path]];
    }
  return [NSURL URLWithString: text];
}

+ (NSString *)hostPortForHost:(NSString *)host port:(int)port
{
  NSString *clean = [self cleanHost: host];

  if (clean == nil || port <= 0)
    {
      return nil;
    }
  return [NSString stringWithFormat: @"%@:%d", clean, port];
}

+ (NSString *)connectionTextForFullType:(NSString *)fullType
                                   host:(NSString *)host
                                   port:(int)port
                                   path:(NSString *)path
{
  NSString *scheme = [self schemeForFullType: fullType];
  NSString *clean = [self cleanHost: host];

  if ([self URLForFullType: fullType host: host port: port path: path] == nil)
    {
      return nil;
    }
  if ([scheme isEqualToString: @"ssh"] || [scheme isEqualToString: @"sftp"])
    {
      NSString *command = [scheme isEqualToString: @"ssh"] ? @"ssh" : @"sftp";
      NSString *flag = [scheme isEqualToString: @"ssh"] ? @"-p" : @"-P";

      if (port == 22)
        {
          return [NSString stringWithFormat: @"%@ %@", command, clean];
        }
      return [NSString stringWithFormat: @"%@ %@ %d %@", command, flag, port, clean];
    }
  return [[self URLForFullType: fullType host: host port: port path: path]
    absoluteString];
}

@end
