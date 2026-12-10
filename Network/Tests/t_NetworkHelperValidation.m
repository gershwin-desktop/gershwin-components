/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_NetworkHelperValidation.m - network-helper runs as root, so interface
 * names, network names and passwords reach its programs only in forms that
 * nothing can read as commands or options.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "NetworkHelperValidation.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  char buf[160];

  START_SET("interface names")
    PASS(nh_is_interface_name("eth0"), "eth0");
    PASS(nh_is_interface_name("enp0s31f6"), "a long Linux name");
    PASS(nh_is_interface_name("wlan0.1"), "a VLAN name");
    PASS(nh_is_interface_name("em0:1"), "an alias");
    PASS(!nh_is_interface_name(""), "nothing");
    PASS(!nh_is_interface_name(NULL), "no text");
    PASS(!nh_is_interface_name("-down"), "an option");
    PASS(!nh_is_interface_name("eth0;reboot"), "shell text");
    PASS(!nh_is_interface_name("eth0 up"), "a space");
    PASS(!nh_is_interface_name("abcdefghijklmnop"), "longer than the kernel allows");
  END_SET("interface names")

  START_SET("network names")
    PASS(nh_ssid_hex("Cafe", buf, sizeof(buf)) && strcmp(buf, "43616665") == 0,
         "a name becomes its hex bytes");
    PASS(nh_ssid_hex("x'\";reboot;'", buf, sizeof(buf))
         && strspn(buf, "0123456789abcdef") == strlen(buf),
         "a name with quotes and shell text is only hex digits");
    /* A broadcast name as the pane passes it on, from an NSString */
    PASS(nh_ssid_hex([@"Café im Park" UTF8String], buf, sizeof(buf))
         && strncmp(buf, "436166c3a9", 10) == 0, "UTF-8 bytes are kept");
    PASS(nh_ssid_hex("0123456789abcdef0123456789abcdef", buf, sizeof(buf)), "32 bytes");
    PASS(!nh_ssid_hex("0123456789abcdef0123456789abcdef0", buf, sizeof(buf)), "33 bytes");
    PASS(!nh_ssid_hex("", buf, sizeof(buf)), "an empty name");
    PASS(!nh_ssid_hex("Cafe", buf, 8), "an output that is too small");
  END_SET("network names")

  START_SET("passwords")
    PASS(nh_psk_argument("secret12", buf, sizeof(buf)) && strcmp(buf, "\"secret12\"") == 0,
         "a passphrase is quoted for wpa_supplicant");
    PASS(nh_psk_argument("it's \"$(id)\"", buf, sizeof(buf)), "any printable characters");
    PASS(!nh_psk_argument("short", buf, sizeof(buf)), "fewer than 8 characters");
    PASS(!nh_psk_argument("line\nbreak", buf, sizeof(buf)), "a line break");
    PASS(!nh_psk_argument("0123456789012345678901234567890123456789012345678901234567890123x",
                          buf, sizeof(buf)), "more than 64 characters");
    PASS(nh_psk_argument("0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
                         buf, sizeof(buf)) && buf[0] == '0', "a 64 digit key is passed as it is");
    PASS(!nh_psk_argument("0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdeg",
                          buf, sizeof(buf)), "64 characters that are not all hex");
  END_SET("passwords")

  [arp release];
  return 0;
}
