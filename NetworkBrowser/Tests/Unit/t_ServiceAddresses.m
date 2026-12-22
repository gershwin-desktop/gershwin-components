/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import <sys/socket.h>
#import <netinet/in.h>
#import <arpa/inet.h>

#include "../../ServiceAddresses.m"

static NSData *V4(const char *text)
{
  struct sockaddr_in sin;

  memset(&sin, 0, sizeof(sin));
  sin.sin_family = AF_INET;
  inet_pton(AF_INET, text, &sin.sin_addr);
  return [NSData dataWithBytes: &sin length: sizeof(sin)];
}

static NSData *V6(const char *text)
{
  struct sockaddr_in6 sin6;

  memset(&sin6, 0, sizeof(sin6));
  sin6.sin6_family = AF_INET6;
  inet_pton(AF_INET6, text, &sin6.sin6_addr);
  return [NSData dataWithBytes: &sin6 length: sizeof(sin6)];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  PASS_EQUAL([ServiceAddresses textForAddressData: V4("192.168.0.180")],
    @"192.168.0.180", "ipv4 text");
  PASS_EQUAL([ServiceAddresses textForAddressData: V6("2a02:908::1")],
    @"2a02:908::1", "ipv6 text");
  PASS([ServiceAddresses textForAddressData: [NSData dataWithBytes: "x" length: 1]]
    == nil, "short data is no address");

  PASS([ServiceAddresses isLinkLocalAddressData: V4("169.254.3.4")], "v4 link-local");
  PASS(![ServiceAddresses isLinkLocalAddressData: V4("192.168.0.1")], "v4 private");
  PASS([ServiceAddresses isLinkLocalAddressData: V6("fe80::1")], "v6 link-local");
  PASS(![ServiceAddresses isLinkLocalAddressData: V6("2a02::1")], "v6 global");

  PASS_EQUAL([ServiceAddresses blockForAddressDatas: [NSArray array]], @"",
    "no addresses, no block");
  NSArray *both = [NSArray arrayWithObjects: V6("fe80::1"), V4("10.0.0.2"), nil];

  PASS_EQUAL([ServiceAddresses blockForAddressDatas: both],
    @"Addresses:\n  IPv4:\n    10.0.0.2\n  IPv6:\n    fe80::1 (link-local)\n",
    "versions apart, v4 first, link-local marked");

  [pool release];
  return 0;
}
