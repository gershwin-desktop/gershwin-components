/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What Phone hands to baresip: the account line with its credentials and
   local address, the URI of a call, the local address picked for a server,
   and the server address read from avahi-browse. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PhoneSettings.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("the account line")
  PASS_EQUAL(PhoneAccountString(@"alice", @"secret", @"192.168.1.10", nil),
             @"\"alice\" <sip:alice@192.168.1.10>;auth_user=alice;auth_pass=secret;transport=udp",
             "with a password the credentials go in the parameters baresip reads");
  PASS_EQUAL(PhoneAccountString(@"alice", @"", @"pbx.example.org", nil),
             @"<sip:alice@pbx.example.org>;transport=udp", "without a password none is given");
  PASS_EQUAL(PhoneAccountString(@"alice", nil, @"192.168.1.10", @"192.168.1.20"),
             @"<sip:alice@192.168.1.10>;transport=udp;laddr=192.168.1.20",
             "the local address comes last");
  PASS([PhoneAccountString(@"jürgen", @"päss", @"pbx", nil) rangeOfString: @"auth_pass=päss"].location
       != NSNotFound, "letters beyond ASCII are kept");
  END_SET("the account line")

  START_SET("the URI of a call")
  PASS_EQUAL(PhoneCallURI(@"201", @"192.168.1.10"), @"sip:201@192.168.1.10", "a number is called on the server");
  PASS_EQUAL(PhoneCallURI(@"sip:bob@example.org", @"192.168.1.10"), @"sip:bob@example.org",
             "a sip: URI is called as it is");
  PASS_EQUAL(PhoneCallURI(@"sips:bob@example.org", @"192.168.1.10"), @"sips:bob@example.org",
             "a sips: URI is called as it is");
  PASS_EQUAL(PhoneCallURI(@"bob@example.org", @"192.168.1.10"), @"sip:bob@example.org",
             "an address names its own domain");
  END_SET("the URI of a call")

  START_SET("the local address for a server")
  NSArray *locals = @[@"127.0.0.1", @"10.0.0.5", @"192.168.1.20", @"192.168.1.30"];
  PASS_EQUAL(PhoneLocalAddressForServer(@"192.168.1.10", locals), @"192.168.1.20",
             "the first address in the server's network");
  PASS_EQUAL(PhoneLocalAddressForServer(@"10.0.0.254", locals), @"10.0.0.5", "another network, another address");
  PASS(PhoneLocalAddressForServer(@"172.16.0.1", locals) == nil, "a server in no local network gives none");
  PASS(PhoneLocalAddressForServer(@"pbx.example.org", locals) == nil, "a server given by name gives none");
  PASS(PhoneLocalAddressForServer(@"192.168.1.10", @[@"fe80::1", @"garbage"]) == nil,
       "what is no IPv4 address is skipped");
  PASS(PhoneLocalAddressForServer(nil, locals) == nil, "no server gives none");
  END_SET("the local address for a server")

  START_SET("servers found on the network")
  NSString *browse =
    @"+   eth0 IPv4 Asterisk                                      SIP Call Manager     local\n"
    @"=   eth0 IPv4 Asterisk                                      SIP Call Manager     local\n"
    @"   hostname = [asterisk.local]\n"
    @"   address = [192.168.0.100]\n"
    @"   port = [5060]\n"
    @"   txt = [\"path=[/sip]\"]\n"
    @"=   eth0 IPv4 Second                                        SIP Call Manager     local\n"
    @"   address = [192.168.0.101]\n";
  PASS_EQUAL(PhoneFirstAvahiAddress(browse), @"192.168.0.100", "the first resolved address is taken");
  PASS_EQUAL(PhoneFirstAvahiAddress(@"   address = [fe80::1%eth0]\n"), @"fe80::1%eth0", "an IPv6 address is read");
  PASS(PhoneFirstAvahiAddress(@"+   eth0 IPv4 Asterisk  SIP Call Manager  local\n") == nil,
       "a service not yet resolved gives no address");
  PASS(PhoneFirstAvahiAddress(@"   address = [broken\n") == nil, "an unclosed address is not read");
  PASS(PhoneFirstAvahiAddress(nil) == nil, "no output gives nothing");
  END_SET("servers found on the network")

  [pool release];
  return 0;
}
