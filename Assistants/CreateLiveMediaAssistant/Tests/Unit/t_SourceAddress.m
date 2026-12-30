/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Which pasted text is taken as the address of an image source. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "CLMSourceAddress.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  PASS_EQUAL(CLMSourceAddress(@"https://example.org/os.iso"),
             @"https://example.org/os.iso", "an https address is taken");
  PASS_EQUAL(CLMSourceAddress(@"  http://example.org/releases\n"),
             @"http://example.org/releases", "surrounding blanks go");
  PASS_EQUAL(CLMSourceAddress(@"HTTPS://example.org/os.iso"),
             @"HTTPS://example.org/os.iso", "the scheme may be capitals");
  PASS(CLMSourceAddress(@"some words") == nil, "other text is not an address");
  PASS(CLMSourceAddress(@"https://") == nil, "a host is needed");
  PASS(CLMSourceAddress(@"ftp://example.org/os.iso") == nil,
       "only web addresses");
  PASS(CLMSourceAddress(@"https://a.org/1.iso\nhttps://a.org/2.iso") == nil,
       "two addresses are not one");
  PASS(CLMSourceAddress(nil) == nil, "an empty pasteboard gives nothing");

  [arp release];
  return 0;
}
