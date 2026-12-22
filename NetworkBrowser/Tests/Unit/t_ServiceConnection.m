/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"

/* Units under test: compile their implementations directly into this TU. */
#include "../../ServiceTypeName.m"
#include "../../ServiceConnection.m"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  PASS_EQUAL([ServiceConnection schemeForFullType: @"_ssh._tcp."], @"ssh", "ssh");
  PASS_EQUAL([ServiceConnection schemeForFullType: @"_afpovertcp._tcp"], @"afp", "afp");
  PASS_EQUAL([ServiceConnection schemeForFullType: @"_rfb._tcp"], @"vnc", "vnc");
  PASS_EQUAL([ServiceConnection schemeForFullType: @"_https._tcp"], @"https", "https");
  PASS_EQUAL([ServiceConnection schemeForFullType: @"_sane-port._tcp"], @"http",
    "other TCP types keep opening as web pages");
  PASS([ServiceConnection schemeForFullType: @"_apple-midi._udp"] == nil, "udp");
  PASS([ServiceConnection schemeForFullType: @"_device-info._tcp"] == nil,
    "device information has nothing to open");
  PASS([ServiceConnection schemeForFullType: nil] == nil, "nil type");

  PASS_EQUAL([ServiceConnection cleanHost: @"mini.local."], @"mini.local",
    "trailing dot of a fully qualified name");
  PASS([ServiceConnection cleanHost: @"."] == nil, "only a dot");

  PASS_EQUAL([[ServiceConnection URLForFullType: @"_http._tcp." host: @"a.local."
    port: 80 path: nil] absoluteString], @"http://a.local", "default port left out");
  PASS_EQUAL([[ServiceConnection URLForFullType: @"_http._tcp." host: @"a.local"
    port: 8080 path: @"x/y"] absoluteString], @"http://a.local:8080/x/y",
    "port and path");
  PASS_EQUAL([[ServiceConnection URLForFullType: @"_ssh._tcp" host: @"a.local"
    port: 2222 path: nil] absoluteString], @"ssh://a.local:2222", "ssh port");
  PASS([ServiceConnection URLForFullType: @"_ssh._tcp" host: nil port: 22
    path: nil] == nil, "no host");
  PASS([ServiceConnection URLForFullType: @"_ssh._tcp" host: @"a" port: 0
    path: nil] == nil, "no port");

  PASS_EQUAL([ServiceConnection hostPortForHost: @"a.local." port: 22], @"a.local:22",
    "host and port");
  PASS([ServiceConnection hostPortForHost: @"a" port: 0] == nil, "host without port");

  PASS_EQUAL([ServiceConnection connectionTextForFullType: @"_ssh._tcp"
    host: @"a.local" port: 22 path: nil], @"ssh a.local", "ssh command");
  PASS_EQUAL([ServiceConnection connectionTextForFullType: @"_ssh._tcp"
    host: @"a.local" port: 2222 path: nil], @"ssh -p 2222 a.local",
    "ssh command with port");
  PASS_EQUAL([ServiceConnection connectionTextForFullType: @"_sftp-ssh._tcp"
    host: @"a.local" port: 2222 path: nil], @"sftp -P 2222 a.local",
    "sftp command with port");
  PASS_EQUAL([ServiceConnection connectionTextForFullType: @"_http._tcp"
    host: @"a.local" port: 80 path: nil], @"http://a.local", "web page as URL");
  PASS([ServiceConnection connectionTextForFullType: @"_device-info._tcp"
    host: @"a.local" port: 9 path: nil] == nil, "nothing to connect to");

  [pool release];
  return 0;
}
