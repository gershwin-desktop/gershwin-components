/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_NativeBSDBackend.m - what the OpenBSD and NetBSD backend reads: signal
 * strengths, the security of a network, saved networks, and what ifconfig
 * prints there.  Headless; no wireless card, runs on every system. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "NativeBSDBackend.h"
#include "bsd-wlan.h"

static NSArray *Array(NSArray *array)
{
  return array ? array : [NSArray array];
}

/* Asks for the list again while the first request is still being answered, as
   a timer does while the backend waits for a command. */
@interface ReentrantBackend : BSDBackend
{
  BOOL inside;
}
@end

@implementation ReentrantBackend

- (BOOL)isAvailable
{
  return backendAvailable = YES;
}

- (NSArray *)listInterfaceNames
{
  return [NSArray arrayWithObjects: @"em0", @"em1", nil];
}

- (NetworkInterfaceType)classifyInterface:(NSString *)ifaceName
{
  return NetworkInterfaceTypeEthernet;
}

- (BOOL)setupNIC:(NSString *)deviceName
{
  return YES;
}

- (NetworkInterface *)parseInterfaceDetails:(NSString *)ifaceName
{
  if (!inside)
    {
      inside = YES;
      [self availableInterfaces];
    }
  NetworkInterface *card = [[NetworkInterface new] autorelease];
  [card setIdentifier: ifaceName];
  return card;
}

@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("signal strength")
    PASS(bw_dbm(-60, 0) == -60, "dBm stays dBm");
    PASS(bw_dbm(40, 0) == -60, "NetBSD counts up from -100 dBm");
    PASS(bw_dbm(40, 67) == -60, "so do OpenBSD's Intel drivers, up to 67");
    PASS(bw_dbm(100, 100) == -33, "another driver's maximum");
    PASS(bw_dbm(0, 67) == -100 && bw_dbm(127, 0) == -20, "never beyond the real range");
  END_SET("signal strength")

  START_SET("security")
    /* id, length, version, group cipher, pairwise ciphers, key management */
#define RSN(akm) 48, 20, 1, 0, 0, 0x0f, 0xac, 4, 1, 0, 0, 0x0f, 0xac, 4, 1, 0, 0, 0x0f, 0xac, akm, 0, 0
    const uint8_t wpa2[] = { RSN(2) };
    const uint8_t wpa3[] = { RSN(8) };
    const uint8_t enterprise[] = { RSN(1) };
    const uint8_t mixed[] = { 48, 24, 1, 0, 0, 0x0f, 0xac, 4, 1, 0, 0, 0x0f, 0xac, 4,
                              2, 0, 0, 0x0f, 0xac, 8, 0, 0x0f, 0xac, 2, 0, 0 };
    const uint8_t wpa1[] = { 221, 22, 0, 0x50, 0xf2, 1, 1, 0, 0, 0x50, 0xf2, 2,
                             1, 0, 0, 0x50, 0xf2, 2, 1, 0, 0, 0x50, 0xf2, 2 };
    const uint8_t wme[] = { 221, 7, 0, 0x50, 0xf2, 2, 0, 1, 0 };
    const uint8_t wpa1_wpa2[] = { 221, 22, 0, 0x50, 0xf2, 1, 1, 0, 0, 0x50, 0xf2, 2,
                                  1, 0, 0, 0x50, 0xf2, 2, 1, 0, 0, 0x50, 0xf2, 2, RSN(2) };
    PASS(bw_security_from_elements(0, NULL, 0) == BW_OPEN, "open");
    PASS(bw_security_from_elements(1, wme, sizeof(wme)) == BW_WEP, "WEP: private, no WPA");
    PASS(bw_security_from_elements(1, wpa1, sizeof(wpa1)) == BW_WPA1, "the first WPA");
    PASS(bw_security_from_elements(1, wpa2, sizeof(wpa2)) == BW_WPA2, "WPA2");
    PASS(bw_security_from_elements(1, wpa1_wpa2, sizeof(wpa1_wpa2)) == BW_WPA2, "WPA and WPA2");
    PASS(bw_security_from_elements(1, wpa3, sizeof(wpa3)) == BW_WPA3, "WPA3 only");
    PASS(bw_security_from_elements(1, mixed, sizeof(mixed)) == BW_WPA2,
         "WPA2 and WPA3 can be joined with WPA2");
    PASS(bw_security_from_elements(1, enterprise, sizeof(enterprise)) == BW_ENTERPRISE, "802.1X");
    BOOL survived = YES;
    for (size_t i = 0; i < sizeof(mixed); i++)
      {
        uint8_t cut[sizeof(mixed)];
        memcpy(cut, mixed, sizeof(mixed));
        cut[1] = i;
        survived = survived && bw_security_from_elements(1, cut, i) != BW_OPEN;
      }
    PASS(survived, "a cut off element from the air is not read past its end");
  END_SET("security")

  START_SET("saved networks")
    NSArray *names = Array([NativeBSDBackend networkNamesInHostnameFile:
      @"inet autoconf\n# join Comment\njoin 0x436166c3a9 wpakey 0x00ff\n"
      @"join \"two words\" wpakey secret12\njoin plain\nnwid 0x43616665\njoin 0x43616665\n"
      @"join 0xff\njoin \njoin \"open\n"]);
    NSArray *wanted = [NSArray arrayWithObjects: @"Café", @"two words", @"plain", @"Cafe", nil];
    PASS_EQUAL(names, wanted, "hostname.if: hex, quoted and plain names, each once");
    PASS([[NativeBSDBackend networkNamesInHostnameFile: nil] count] == 0, "no file");

    names = Array([NativeBSDBackend networkNamesInSupplicantFile:
      @"ctrl_interface=/var/run/wpa_supplicant\n\nnetwork={\n\tssid=436166c3a9\n\tscan_ssid=1\n"
      @"\tpsk=\"it s $x secret\"\n}\n\nnetwork={\n\tssid=\"Cafe A\"\n\tkey_mgmt=NONE\n"
      @"\tdisabled=1\n}\n"]);
    wanted = [NSArray arrayWithObjects: @"Café", @"Cafe A", nil];
    PASS_EQUAL(names, wanted, "wpa_supplicant.conf as wpa_supplicant writes it");
  END_SET("saved networks")

  START_SET("what ifconfig prints")
    NativeBSDBackend *backend = [[NativeBSDBackend alloc] init];
    NSString *openbsd =
      @"iwm0: flags=808843<UP,BROADCAST,RUNNING,SIMPLEX,MULTICAST,AUTOCONF4> mtu 1500\n"
      @"\tlladdr 52:54:00:12:34:57\n\tindex 1 priority 4 llprio 3\n\tgroups: wlan\n"
      @"\tmedia: IEEE802.11 autoselect (DS1)\n\tstatus: %@\n\tieee80211: nwid \"\"\n";
    NSString *netbsd =
      @"iwm0: flags=0x8843<UP,BROADCAST,RUNNING,SIMPLEX,MULTICAST> mtu 1500\n"
      @"\taddress: 52:54:00:12:34:58\n\tstatus: active\n";
    NSString *away = [NSString stringWithFormat: openbsd, @"no network"];
    PASS([backend parseInterfaceState: away] == NetworkConnectionStateDisconnected,
         "a card without a network is not connected");
    NSString *active = [NSString stringWithFormat: openbsd, @"active"];
    PASS([backend parseInterfaceState: active]
         == NetworkConnectionStateConnected, "one that has joined is");
    NSString *down = [away stringByReplacingOccurrencesOfString: @"UP," withString: @""];
    PASS([backend parseInterfaceState: down]
         == NetworkConnectionStateUnavailable, "one that is down is off");
    PASS_EQUAL([backend parseHardwareAddress: away], @"52:54:00:12:34:57", "OpenBSD's lladdr");
    PASS_EQUAL([backend parseHardwareAddress: netbsd], @"52:54:00:12:34:58", "NetBSD's address");

    NSString *address = nil, *mask = nil;
    PASS([NativeBSDBackend getAddress: &address subnetMask: &mask ofPrefix: @"10.0.2.15/24"]
         && [address isEqualToString: @"10.0.2.15"] && [mask isEqualToString: @"255.255.255.0"],
         "an address with its prefix length");
    PASS([NativeBSDBackend getAddress: &address subnetMask: &mask ofPrefix: @"10.0.0.1/22"]
         && [mask isEqualToString: @"255.255.252.0"], "a prefix that ends inside a byte");
    PASS(![NativeBSDBackend getAddress: &address subnetMask: &mask ofPrefix: @"10.0.2.15"]
         && ![NativeBSDBackend getAddress: &address subnetMask: &mask ofPrefix: nil],
         "an address without one is left alone");
    [backend release];
  END_SET("what ifconfig prints")

  START_SET("the list of cards")
    ReentrantBackend *backend = [ReentrantBackend new];
    [backend isAvailable];
    PASS([[backend availableInterfaces] count] == 2, "no card twice when asked again meanwhile");
    PASS([backend interfaceWithIdentifier: @"em1"] != nil, "the cards can be looked up");
    [backend release];
  END_SET("the list of cards")

  [arp release];
  return 0;
}
