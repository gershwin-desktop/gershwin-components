/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"

/* Unit under test: compile its implementation directly into this TU. */
#include "../../ServiceTypeName.m"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  /* The type meta browse reports the name "_kdeconnect" and the protocol
   * label "_udp." (with the trailing dot of the Avahi backend) */
  PASS_EQUAL([ServiceTypeName protocolForLabel: @"_udp."], @"udp",
    "udp label with trailing dot");
  PASS_EQUAL([ServiceTypeName protocolForLabel: @"_tcp"], @"tcp",
    "tcp label without dot");
  PASS_EQUAL([ServiceTypeName protocolForLabel: @"_udp.local."], @"udp",
    "label followed by the domain");
  PASS([ServiceTypeName protocolForLabel: @"_sctp."] == nil,
    "unknown protocol is rejected");
  PASS([ServiceTypeName protocolForLabel: nil] == nil, "nil label");

  PASS_EQUAL([ServiceTypeName fullTypeForName: @"_ssh" protocolLabel: @"_tcp."],
    @"_ssh._tcp", "tcp type string");
  PASS_EQUAL([ServiceTypeName fullTypeForName: @"_apple-midi"
                                protocolLabel: @"_udp."],
    @"_apple-midi._udp", "udp type string is not forced to tcp");
  PASS([ServiceTypeName fullTypeForName: @"" protocolLabel: @"_udp."] == nil,
    "empty name");
  PASS([ServiceTypeName fullTypeForName: @"_ssh" protocolLabel: @"_xyz."] == nil,
    "bad protocol gives no type string");

  PASS_EQUAL([ServiceTypeName titleForName: @"_apple-midi"
                             protocolLabel: @"_udp."],
    @"_apple-midi (UDP)", "title shows the protocol");
  PASS_EQUAL([ServiceTypeName titleForName: @"_http" protocolLabel: @"_tcp."],
    @"_http (TCP)", "title shows tcp");

  PASS([ServiceTypeName typeCanOpenInBrowser: @"_http._tcp."], "http tcp opens");
  PASS([ServiceTypeName typeCanOpenInBrowser: @"_https._tcp"], "https tcp opens");
  PASS(![ServiceTypeName typeCanOpenInBrowser: @"_http._udp."],
    "http over udp does not open");
  PASS(![ServiceTypeName typeCanOpenInBrowser: @"_apple-midi._udp."],
    "udp service does not open");
  PASS([ServiceTypeName typeCanOpenInBrowser: @"_sane-port._tcp."],
    "other TCP services keep the open action");
  PASS(![ServiceTypeName typeCanOpenInBrowser: nil], "nil type");

  PASS([ServiceTypeName isDeviceInfoType: @"_device-info._tcp"], "device information type");
  PASS([ServiceTypeName isDeviceInfoType: @"_device-info._tcp.local."],
    "trailing dot and domain are ignored");
  PASS(![ServiceTypeName isDeviceInfoType: @"_device-info._udp"], "only the tcp variant exists");
  PASS(![ServiceTypeName isDeviceInfoType: @"_ssh._tcp"], "ssh is something else");
  PASS(![ServiceTypeName typeCanOpenInBrowser: @"_device-info._tcp."],
    "device info has no port to open");

  PASS_EQUAL([ServiceTypeName friendlyNameForFullType: @"_ssh._tcp."],
    @"Remote Login", "plain name of ssh");
  PASS([ServiceTypeName friendlyNameForFullType: @"_unknown._tcp"] == nil,
    "no plain name for an unknown type");
  PASS_EQUAL([ServiceTypeName displayTitleForName: @"_ssh" protocolLabel: @"_tcp."],
    @"Remote Login (_ssh, TCP)", "title with plain name");
  PASS_EQUAL([ServiceTypeName displayTitleForName: @"_unknown" protocolLabel: @"_udp."],
    @"_unknown (UDP)", "title without plain name");
  PASS([ServiceTypeName displayTitleForName: @"" protocolLabel: @"_tcp."] == nil,
    "no title for an empty name");

  PASS_EQUAL([ServiceTypeName keyForName: @"Web" type: @"_http._tcp." domain: @"local."],
    [ServiceTypeName keyForName: @"web" type: @"_http._tcp" domain: @"local"],
    "case and trailing dots do not make a second service");
  PASS(![[ServiceTypeName keyForName: @"A" type: @"_ssh._tcp." domain: @"local."]
    isEqual: [ServiceTypeName keyForName: @"A" type: @"_http._tcp." domain: @"local."]],
    "one name in two types is two services");
  PASS(![[ServiceTypeName keyForName: @"A" type: @"_ssh._tcp." domain: @"local."]
    isEqual: [ServiceTypeName keyForName: @"A" type: @"_ssh._tcp." domain: @"example.com."]],
    "one name in two domains is two services");

  PASS([ServiceTypeName text: @"Users Mac mini" matchesFilter: nil], "no filter");
  PASS([ServiceTypeName text: @"Users Mac mini" matchesFilter: @"  "], "blank filter");
  PASS([ServiceTypeName text: @"Users Mac mini" matchesFilter: @"MAC mini"],
    "words in any case");
  PASS([ServiceTypeName text: @"Users Mac mini" matchesFilter: @"mini users"],
    "words in any order");
  PASS(![ServiceTypeName text: @"Users Mac mini" matchesFilter: @"mac pro"],
    "every word must occur");

  PASS_EQUAL([ServiceTypeName deviceInfoRecordNameForInstance: @"Users Mac mini"],
    @"Users Mac mini._device-info._tcp.local.", "record name of an instance");
  PASS_EQUAL([ServiceTypeName deviceInfoRecordNameForInstance: @"Bob's Mac mini v2.1"],
    @"Bob's Mac mini v2\\.1._device-info._tcp.local.", "a dot in the name is escaped");
  PASS([ServiceTypeName deviceInfoRecordNameForInstance: @""] == nil, "no name, no record");

  [pool release];
  return 0;
}
