/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ServiceAddresses.h"
#import <sys/socket.h>
#import <netinet/in.h>
#import <arpa/inet.h>
#import <net/if.h>

@implementation ServiceAddresses

+ (NSString *)textForAddressData:(NSData *)data
{
  const struct sockaddr *sa = [data bytes];
  char text[INET6_ADDRSTRLEN];

  if ([data length] >= sizeof(struct sockaddr_in) && sa->sa_family == AF_INET)
    {
      const struct sockaddr_in *sin = (const struct sockaddr_in *)sa;

      inet_ntop(AF_INET, &sin->sin_addr, text, sizeof(text));
      return [NSString stringWithUTF8String: text];
    }
  if ([data length] >= sizeof(struct sockaddr_in6) && sa->sa_family == AF_INET6)
    {
      const struct sockaddr_in6 *sin6 = (const struct sockaddr_in6 *)sa;
      NSString *result;
      char ifname[IF_NAMESIZE];

      inet_ntop(AF_INET6, &sin6->sin6_addr, text, sizeof(text));
      result = [NSString stringWithUTF8String: text];
      /* A link-local address means nothing without the link it belongs to */
      if (sin6->sin6_scope_id != 0
          && if_indextoname(sin6->sin6_scope_id, ifname) != NULL)
        {
          result = [result stringByAppendingFormat: @"%%%s", ifname];
        }
      return result;
    }
  return nil;
}

+ (BOOL)isLinkLocalAddressData:(NSData *)data
{
  const struct sockaddr *sa = [data bytes];

  if ([data length] >= sizeof(struct sockaddr_in) && sa->sa_family == AF_INET)
    {
      const struct sockaddr_in *sin = (const struct sockaddr_in *)sa;
      uint32_t address = ntohl(sin->sin_addr.s_addr);

      return (address & 0xFFFF0000) == 0xA9FE0000;
    }
  if ([data length] >= sizeof(struct sockaddr_in6) && sa->sa_family == AF_INET6)
    {
      const struct sockaddr_in6 *sin6 = (const struct sockaddr_in6 *)sa;

      return IN6_IS_ADDR_LINKLOCAL(&sin6->sin6_addr);
    }
  return NO;
}

+ (NSString *)blockForAddressDatas:(NSArray *)datas
{
  NSMutableString *v4 = [NSMutableString string];
  NSMutableString *v6 = [NSMutableString string];
  NSMutableString *block = [NSMutableString string];

  for (NSData *data in datas)
    {
      NSString *text = [self textForAddressData: data];
      NSMutableString *target;

      if (text == nil)
        {
          continue;
        }
      target = ((const struct sockaddr *)[data bytes])->sa_family == AF_INET
        ? v4 : v6;
      [target appendFormat: @"    %@%@\n", text,
        [self isLinkLocalAddressData: data]
          ? NSLocalizedString(@" (link-local)", nil) : @""];
    }
  if ([v4 length] == 0 && [v6 length] == 0)
    {
      return @"";
    }
  [block appendString: NSLocalizedString(@"Addresses:\n", nil)];
  if ([v4 length] > 0)
    {
      [block appendFormat: @"  IPv4:\n%@", v4];
    }
  if ([v6 length] > 0)
    {
      [block appendFormat: @"  IPv6:\n%@", v6];
    }
  return block;
}

@end
