/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ServiceTypeName.h"

@implementation ServiceTypeName

+ (NSString *)protocolForLabel:(NSString *)label
{
  /* The label may be followed by the domain, depending on the backend */
  NSString *first = [[label componentsSeparatedByString: @"."] objectAtIndex: 0];

  if ([first isEqualToString: @"_tcp"])
    {
      return @"tcp";
    }
  if ([first isEqualToString: @"_udp"])
    {
      return @"udp";
    }
  return nil;
}

+ (NSString *)fullTypeForName:(NSString *)name protocolLabel:(NSString *)label
{
  NSString *protocol = [self protocolForLabel: label];

  if ([name length] == 0 || protocol == nil)
    {
      return nil;
    }
  return [NSString stringWithFormat: @"%@._%@", name, protocol];
}

+ (NSString *)titleForName:(NSString *)name protocolLabel:(NSString *)label
{
  NSString *protocol = [self protocolForLabel: label];

  if ([name length] == 0 || protocol == nil)
    {
      return nil;
    }
  return [NSString stringWithFormat: @"%@ (%@)", name,
                   [protocol uppercaseString]];
}

+ (BOOL)typeCanOpenInBrowser:(NSString *)fullType
{
  /* Matches "_x._tcp" with or without the trailing dot / domain */
  return fullType != nil
    && ![self isDeviceInfoType: fullType]
    && [fullType rangeOfString: @"._tcp"].location != NSNotFound;
}

/* The record with a host's model has no port, so there is nothing to open */
+ (BOOL)isDeviceInfoType:(NSString *)fullType
{
  NSArray *labels = [fullType componentsSeparatedByString: @"."];

  return [labels count] >= 2
    && [[labels objectAtIndex: 0] isEqualToString: @"_device-info"]
    && [[labels objectAtIndex: 1] isEqualToString: @"_tcp"];
}

+ (NSString *)deviceInfoRecordNameForInstance:(NSString *)instance
{
  NSString *escaped;

  if ([instance length] == 0)
    {
      return nil;
    }
  escaped = [instance stringByReplacingOccurrencesOfString: @"\\" withString: @"\\\\"];
  escaped = [escaped stringByReplacingOccurrencesOfString: @"." withString: @"\\."];
  return [escaped stringByAppendingString: @"._device-info._tcp.local."];
}

/* Plain names of the types people meet most. The strings are listed in
 * Localizable.strings by hand, since the lookup key is a variable. */
static NSDictionary *FriendlyNames(void)
{
  static NSDictionary *table = nil;

  if (table == nil)
    {
      table = [[NSDictionary alloc] initWithObjectsAndKeys:
        @"Remote Login", @"_ssh._tcp",
        @"SFTP File Transfer", @"_sftp-ssh._tcp",
        @"Apple File Sharing", @"_afpovertcp._tcp",
        @"Windows File Sharing", @"_smb._tcp",
        @"Screen Sharing (VNC)", @"_rfb._tcp",
        @"Web Server", @"_http._tcp",
        @"Secure Web Server", @"_https._tcp",
        @"Printer (IPP)", @"_ipp._tcp",
        @"Printer (LPD)", @"_printer._tcp",
        @"AirPlay", @"_airplay._tcp",
        @"AirPlay Audio", @"_raop._tcp",
        @"Computer Model", @"_device-info._tcp",
        @"Workstation", @"_workstation._tcp",
        @"Android Debug Bridge", @"_adb._tcp",
        @"FTP File Transfer", @"_ftp._tcp",
        @"Network File System", @"_nfs._tcp",
        @"Scanner (SANE)", @"_sane-port._tcp",
        @"Network MIDI", @"_apple-midi._udp",
        @"KDE Connect", @"_kdeconnect._udp", nil];
    }
  return table;
}

+ (NSString *)friendlyNameForFullType:(NSString *)fullType
{
  NSArray *labels = [fullType componentsSeparatedByString: @"."];
  NSString *plain;

  if ([labels count] < 2)
    {
      return nil;
    }
  plain = [FriendlyNames() objectForKey: [NSString stringWithFormat: @"%@.%@",
    [labels objectAtIndex: 0], [labels objectAtIndex: 1]]];
  return plain == nil ? nil : NSLocalizedString(plain, nil);
}

+ (NSString *)displayTitleForName:(NSString *)name protocolLabel:(NSString *)label
{
  NSString *plain = [self friendlyNameForFullType:
    [self fullTypeForName: name protocolLabel: label]];
  NSString *title = [self titleForName: name protocolLabel: label];
  NSString *protocol = [[self protocolForLabel: label] uppercaseString];

  if (title == nil || plain == nil)
    {
      return title;
    }
  return [NSString stringWithFormat: @"%@ (%@, %@)", plain, name, protocol];
}

static NSString *Normalized(NSString *text)
{
  NSString *lower = [(text ?: @"") lowercaseString];

  while ([lower hasSuffix: @"."])
    {
      lower = [lower substringToIndex: [lower length] - 1];
    }
  return lower;
}

+ (NSString *)keyForName:(NSString *)name type:(NSString *)type domain:(NSString *)domain
{
  return [NSString stringWithFormat: @"%@|%@|%@", Normalized(name),
    Normalized(type), Normalized(domain)];
}

+ (BOOL)text:(NSString *)text matchesFilter:(NSString *)filter
{
  for (NSString *word in [filter componentsSeparatedByCharactersInSet:
    [NSCharacterSet whitespaceAndNewlineCharacterSet]])
    {
      if ([word length] > 0
          && [text rangeOfString: word options: NSCaseInsensitiveSearch].location
             == NSNotFound)
        {
          return NO;
        }
    }
  return YES;
}

@end
