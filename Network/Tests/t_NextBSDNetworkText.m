/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_NextBSDNetworkText.m - the NextBSD backend reads wlan(8) and scutil(8)
 * and writes scutil --prefs commands that run as root.  The samples are
 * what the tools print on NextBSD 27.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "NextBSDNetworkText.h"

static NSString *const kScan =
  @"SSID                             BSSID              SIGNAL   CH SECURITY\n"
  @"UPC147F912                       54:67:51:6f:0a:22  *    -75   40 WPA2\n"
  @"FRITZ!Box 7510 VG                80:23:95:0a:18:7c  *    -77    6 WPA2\n"
  @"Home                             a4:2b:b0:11:22:33  ****  -42   6 WPA2\n"
  @"mycloud                          40:b8:2d:a3:06:d0       -92  116 open\n"
  @"tpz-office                       66:dd:68:69:80:34       -85    1 802.1X\n"
  @"A very long network name that is longer 02:b8:2a:c7:8d:0a       -92   44 WPA3\n"
  @"Café im Park                    de:ad:be:ef:00:01  **    -71  36 open\n";

static NSString *const kStatusConnected =
  @"interface: wlan0\n"
  @"state:     connected\n"
  @"ssid:      Home\n"
  @"bssid:     a4:2b:b0:11:22:33\n"
  @"signal:    -42 dBm\n"
  @"channel:   6\n"
  @"security:  WPA2\n";

static NSString *const kStatusAssociated =
  @"interface: wlan0\n"
  @"state:     associated (not yet keyed)\n"
  @"ssid:      Home\n"
  @"bssid:     a4:2b:b0:11:22:33\n"
  @"signal:    -42 dBm\n"
  @"channel:   6\n"
  @"security:  WPA2\n"
  @"\n"
  @"note: associated but NOT yet keyed - DHCP is held until the 4-way handshake completes.\n";

static NSString *const kScutil =
  @"<dictionary> {\n"
  @"  PrimaryInterface : cgem0\n"
  @"  PrimaryService : 0490FED4-0D46-4082-BC67-0347DBBBB434\n"
  @"}\n"
  @"  No such key\n"
  @"  subKey [0] = Setup:/Network/Service/0490FED4/Interface\n"
  @"  subKey [1] = Setup:/Network/Service/FD8F7C9D/Interface\n"
  @"  subKey [0] = State:/Network/Interface/wlan0/AirPort\n"
  @"  no keys.\n"
  @"<dictionary> {\n"
  @"  DomainName : home\n"
  @"  ServerAddresses : <array> {\n"
  @"    0 : 192.168.0.1\n"
  @"    1 : 2a02:908:2:b::1\n"
  @"  }\n"
  @"  UserDefinedName : Ethernet 2\n"
  @"}\n";

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("wlan scan")
    NSArray *nets = [NextBSDNetworkText networksFromScanOutput:kScan];
    PASS([nets count] == 7, "every network row is read");
    NSDictionary *n = [nets objectAtIndex:0];
    PASS_EQUAL([n objectForKey:@"ssid"], @"UPC147F912", "name");
    PASS_EQUAL([n objectForKey:@"bssid"], @"54:67:51:6f:0a:22", "BSSID");
    PASS([[n objectForKey:@"rssi"] intValue] == -75, "signal in dBm");
    PASS([[n objectForKey:@"channel"] intValue] == 40, "channel");
    PASS_EQUAL([n objectForKey:@"security"], @"WPA2", "security");
    PASS_EQUAL([[nets objectAtIndex:1] objectForKey:@"ssid"], @"FRITZ!Box 7510 VG",
               "a name with spaces");
    PASS([[[nets objectAtIndex:2] objectForKey:@"rssi"] intValue] == -42,
         "a full bar of stars");
    PASS_EQUAL([[nets objectAtIndex:3] objectForKey:@"security"], @"open",
               "an open network with no stars");
    PASS([[[nets objectAtIndex:3] objectForKey:@"channel"] intValue] == 116,
         "a three digit channel");
    PASS_EQUAL([[nets objectAtIndex:4] objectForKey:@"security"], @"802.1X",
               "an enterprise network");
    PASS_EQUAL([[nets objectAtIndex:5] objectForKey:@"ssid"],
               @"A very long network name that is longer",
               "a name past its column");
    PASS_EQUAL([[nets objectAtIndex:6] objectForKey:@"ssid"], @"Café im Park",
               "a name with non-ASCII letters");
    PASS([[NextBSDNetworkText networksFromScanOutput:@"no networks found\n"] count] == 0,
         "no networks");
    PASS([[NextBSDNetworkText networksFromScanOutput:nil] count] == 0, "no output");
  END_SET("wlan scan")

  START_SET("wlan status")
    NSDictionary *s = [NextBSDNetworkText statusFromStatusOutput:kStatusConnected];
    PASS_EQUAL([s objectForKey:@"state"], @"connected", "state");
    PASS_EQUAL([s objectForKey:@"ssid"], @"Home", "network");
    PASS_EQUAL([s objectForKey:@"signal"], @"-42 dBm", "signal");
    s = [NextBSDNetworkText statusFromStatusOutput:kStatusAssociated];
    PASS([[s objectForKey:@"state"] hasPrefix:@"associated"], "associated, not keyed");
    PASS([s objectForKey:@"note"] == nil, "the note is no field");
    s = [NextBSDNetworkText statusFromStatusOutput:
           @"interface: wlan0\nstate:     disconnected\nlast join: 'Home': the network is not in range\n"];
    PASS_EQUAL([s objectForKey:@"last join"], @"'Home': the network is not in range",
               "how the last join went");
  END_SET("wlan status")

  START_SET("wlan errors")
    PASS_EQUAL([NextBSDNetworkText messageFromErrorOutput:
                  @"wlan: connect: 'Home': the passphrase is incorrect\n"],
               @"The passphrase is incorrect", "a refused join");
    PASS_EQUAL([NextBSDNetworkText messageFromErrorOutput:
                  @"wlan: connect: this is a WPA-Enterprise (802.1X) network; connect with --eap peap|ttls|tls\n"],
               @"This is a WPA-Enterprise (802.1X) network; connect with --eap peap|ttls|tls",
               "a refused request");
    PASS_EQUAL([NextBSDNetworkText messageFromErrorOutput:@"wlan: no WLAN interfaces\n"],
               @"No WLAN interfaces", "no verb");
    PASS([NextBSDNetworkText messageFromErrorOutput:@"\n"] == nil, "nothing");
  END_SET("wlan errors")

  START_SET("scutil")
    NSArray *v = [NextBSDNetworkText valuesFromScutilOutput:kScutil];
    PASS([v count] == 6, "one value per command");
    PASS_EQUAL([[v objectAtIndex:0] objectForKey:@"PrimaryInterface"], @"cgem0", "a dictionary");
    PASS([v objectAtIndex:1] == [NSNull null], "a missing key");
    PASS([[v objectAtIndex:2] count] == 2, "a list");
    PASS_EQUAL([[v objectAtIndex:2] objectAtIndex:1], @"Setup:/Network/Service/FD8F7C9D/Interface",
               "a listed key");
    PASS([[v objectAtIndex:3] count] == 1, "a list right after another one");
    PASS([v count] == 6 && [[v objectAtIndex:4] count] == 0, "an empty list after a list");
    NSDictionary *dns = [v lastObject];
    PASS([v count] == 6 && [[dns objectForKey:@"ServerAddresses"] count] == 2, "a nested array");
    PASS_EQUAL([[dns objectForKey:@"ServerAddresses"] objectAtIndex:1], @"2a02:908:2:b::1",
               "an IPv6 address in an array");
    PASS_EQUAL([dns objectForKey:@"UserDefinedName"], @"Ethernet 2", "a value with a space");
    v = [NextBSDNetworkText valuesFromScutilOutput:@"  no keys.\n  No such key\n"];
    PASS([v count] == 2 && [[v objectAtIndex:0] count] == 0, "an empty list");
    PASS([NextBSDNetworkText scutilOutputReportsFailure:@"Failed!\npreference changes abandoned\n"],
         "a refused change");
    PASS(![NextBSDNetworkText scutilOutputReportsFailure:@"set \"Automatic\" selected\n"],
         "a change that worked");
  END_SET("scutil")

  START_SET("scutil --prefs commands")
    NSString *c = [NextBSDNetworkText prefsCommandsForService:@"FD8F7C9D-02F5"
                                                       method:@"DHCP"
                                                      address:nil subnetMask:nil router:nil
                                                   dnsServers:[NSArray array]
                                                searchDomains:[NSArray array]];
    PASS_EQUAL(c, @"d.init\nd.add ConfigMethod DHCP\nset /NetworkServices/FD8F7C9D-02F5/IPv4\n"
                  @"d.init\nset /NetworkServices/FD8F7C9D-02F5/DNS\ncommit\napply\nquit\n",
               "DHCP with the network's DNS");
    c = [NextBSDNetworkText prefsCommandsForService:@"FD8F7C9D-02F5"
                                             method:@"DHCP"
                                            address:nil subnetMask:nil router:nil
                                         dnsServers:nil searchDomains:nil];
    PASS_EQUAL(c, @"d.init\nd.add ConfigMethod DHCP\nset /NetworkServices/FD8F7C9D-02F5/IPv4\n"
                  @"commit\napply\nquit\n",
               "DHCP leaving the stored DNS alone");
    c = [NextBSDNetworkText prefsCommandsForService:@"ETH0"
                                             method:@"Manual"
                                            address:@"192.168.1.50"
                                         subnetMask:@"255.255.255.0"
                                             router:@"192.168.1.1"
                                         dnsServers:[NSArray arrayWithObjects:@"192.168.1.1", @"2001:db8::1", nil]
                                      searchDomains:[NSArray arrayWithObject:@"example.com"]];
    PASS_EQUAL(c, @"d.init\nd.add ConfigMethod Manual\nd.add Addresses * 192.168.1.50\n"
                  @"d.add SubnetMasks * 255.255.255.0\nd.add Router 192.168.1.1\n"
                  @"set /NetworkServices/ETH0/IPv4\n"
                  @"d.init\nd.add ServerAddresses * 192.168.1.1 2001:db8::1\n"
                  @"d.add SearchDomains * example.com\nset /NetworkServices/ETH0/DNS\n"
                  @"commit\napply\nquit\n",
               "a static address with router and DNS");
    c = [NextBSDNetworkText prefsCommandsForService:@"ETH0" method:@"Off"
                                            address:nil subnetMask:nil router:nil
                                         dnsServers:nil searchDomains:nil];
    PASS([c hasPrefix:@"remove /NetworkServices/ETH0/IPv4\n"], "IPv4 off removes the entity");
    PASS([NextBSDNetworkText prefsCommandsForService:@"ETH0" method:@"Manual"
                                             address:@"192.168.1.50\nquit" subnetMask:@"255.255.255.0"
                                              router:nil dnsServers:nil searchDomains:nil] == nil,
         "an address carrying a command");
    PASS([NextBSDNetworkText prefsCommandsForService:@"ETH0" method:@"Manual"
                                             address:@"192.168.1.50" subnetMask:@"255.255.255.0"
                                              router:@"router" dnsServers:nil searchDomains:nil] == nil,
         "a router that is no address");
    PASS([NextBSDNetworkText prefsCommandsForService:@"ETH0" method:@"DHCP"
                                             address:nil subnetMask:nil router:nil
                                          dnsServers:[NSArray arrayWithObject:@"1.1.1.1 x"]
                                       searchDomains:nil] == nil,
         "a DNS server with a space");
    PASS([NextBSDNetworkText prefsCommandsForService:@"ETH0" method:@"DHCP"
                                             address:nil subnetMask:nil router:nil
                                          dnsServers:nil
                                       searchDomains:[NSArray arrayWithObject:@"a.b\nquit"]] == nil,
         "a search domain carrying a command");
    PASS([NextBSDNetworkText prefsCommandsForService:@"../Sets" method:@"DHCP"
                                             address:nil subnetMask:nil router:nil
                                          dnsServers:nil searchDomains:nil] == nil,
         "a service ID that is a path");
    PASS([NextBSDNetworkText prefsCommandsForService:@"ETH0" method:@"BOOTP"
                                             address:nil subnetMask:nil router:nil
                                          dnsServers:nil searchDomains:nil] == nil,
         "a method the pane does not offer");
  END_SET("scutil --prefs commands")

  START_SET("scutil --net commands")
    PASS_EQUAL([NextBSDNetworkText netCommandsForService:@"FD8F" enable:NO],
               @"select service FD8F\ndisable service\ncommit\napply\nquit\n", "disable");
    PASS_EQUAL([NextBSDNetworkText netCommandsForService:@"FD8F" enable:YES],
               @"select service FD8F\nenable service\ncommit\napply\nquit\n", "enable");
    PASS([NextBSDNetworkText netCommandsForService:@"a b" enable:YES] == nil, "a name with a space");
  END_SET("scutil --net commands")

  START_SET("preferences.plist")
    NSDictionary *wlanService = [NSDictionary dictionaryWithObjectsAndKeys:
      @"WLAN", @"UserDefinedName",
      [NSDictionary dictionaryWithObjectsAndKeys:@"wlan0", @"DeviceName", @"AirPort", @"Hardware", nil], @"Interface",
      [NSDictionary dictionaryWithObject:@"DHCP" forKey:@"ConfigMethod"], @"IPv4",
      [NSNumber numberWithBool:YES], @"__INACTIVE__",
      nil];
    NSDictionary *ethService = [NSDictionary dictionaryWithObjectsAndKeys:
      [NSDictionary dictionaryWithObjectsAndKeys:@"cgem0", @"DeviceName", @"Ethernet", @"Hardware",
                                                 @"Ethernet", @"UserDefinedName", nil], @"Interface",
      [NSDictionary dictionary], @"DNS",
      nil];
    NSDictionary *strayService = [NSDictionary dictionaryWithObjectsAndKeys:
      [NSDictionary dictionaryWithObject:@"em1" forKey:@"DeviceName"], @"Interface", nil];
    NSDictionary *members = [NSDictionary dictionaryWithObjectsAndKeys:
      [NSDictionary dictionaryWithObject:@"/NetworkServices/WLAN1" forKey:@"__LINK__"], @"WLAN1",
      [NSDictionary dictionaryWithObject:@"/NetworkServices/ETH0" forKey:@"__LINK__"], @"ETH0",
      [NSDictionary dictionaryWithObject:@"/NetworkServices/ETH0" forKey:@"__LINK__"], @"BAD",
      nil];
    NSDictionary *set = [NSDictionary dictionaryWithObject:
      [NSDictionary dictionaryWithObjectsAndKeys:
        members, @"Service",
        [NSDictionary dictionaryWithObject:
          [NSDictionary dictionaryWithObject:[NSArray arrayWithObjects:@"ETH0", @"GONE", nil]
                                      forKey:@"ServiceOrder"]
                                    forKey:@"IPv4"], @"Global",
        nil]
                                                    forKey:@"Network"];
    NSDictionary *prefs = [NSDictionary dictionaryWithObjectsAndKeys:
      @"/Sets/SET0", @"CurrentSet",
      [NSDictionary dictionaryWithObject:set forKey:@"SET0"], @"Sets",
      [NSDictionary dictionaryWithObjectsAndKeys:wlanService, @"WLAN1", ethService, @"ETH0",
                                                 strayService, @"OTHER", nil], @"NetworkServices",
      nil];
    NSArray *services = [NextBSDNetworkText servicesFromPreferences:prefs];
    PASS([services count] == 2, "the current set's services, not a link to another one's");
    PASS_EQUAL([[services objectAtIndex:0] objectForKey:@"id"], @"ETH0", "in service order");
    PASS_EQUAL([[services objectAtIndex:0] objectForKey:@"name"], @"Ethernet",
               "named after the interface when the service has no name");
    PASS([[services objectAtIndex:0] objectForKey:@"IPv4"] == nil, "no IPv4 entity: IPv4 off");
    PASS_EQUAL([[services objectAtIndex:1] objectForKey:@"device"], @"wlan0", "the device");
    PASS_EQUAL([[services objectAtIndex:1] objectForKey:@"hardware"], @"AirPort", "the hardware");
    PASS([[[services objectAtIndex:1] objectForKey:@"inactive"] boolValue], "a disabled service");
    PASS([[NextBSDNetworkText servicesFromPreferences:[NSDictionary dictionary]] count] == 0,
         "no preferences yet");
  END_SET("preferences.plist")

  START_SET("wlan connect arguments")
    NSArray *a = [NextBSDNetworkText connectArgumentsForSSID:@"Home" passphrase:@"hunter2hunter2"
                                                   eapMethod:nil identity:nil anonymousIdentity:nil
                                                  caCertPath:nil clientCertPath:nil privateKeyPath:nil
                                                   interface:@"wlan0"];
    PASS_EQUAL(a, ([NSArray arrayWithObjects:@"connect", @"-w", @"Home", @"hunter2hunter2", @"wlan0", nil]),
               "WPA");
    a = [NextBSDNetworkText connectArgumentsForSSID:@"-Cafe" passphrase:nil
                                          eapMethod:nil identity:nil anonymousIdentity:nil
                                         caCertPath:nil clientCertPath:nil privateKeyPath:nil
                                          interface:@"wlan0"];
    PASS_EQUAL(a, ([NSArray arrayWithObjects:@"connect", @"-w", @"-Cafe", @"", @"wlan0", nil]),
               "an open network keeps the interface in its place");
    a = [NextBSDNetworkText connectArgumentsForSSID:@"Corp" passphrase:nil
                                          eapMethod:@"peap" identity:@"alice" anonymousIdentity:@"anon"
                                         caCertPath:@"/Local/Library/Corp/ca.pem" clientCertPath:nil
                                     privateKeyPath:nil interface:@"wlan0"];
    PASS_EQUAL(a, ([NSArray arrayWithObjects:@"connect", @"-w", @"Corp", @"--eap", @"peap",
                    @"--user", @"alice", @"--anonymous-identity", @"anon",
                    @"--ca-cert", @"/Local/Library/Corp/ca.pem", @"wlan0", nil]),
               "802.1X");
    PASS([NextBSDNetworkText connectArgumentsForSSID:@"Corp" passphrase:nil eapMethod:@"peap"
                                            identity:@"--no-verify-server" anonymousIdentity:nil
                                          caCertPath:nil clientCertPath:nil privateKeyPath:nil
                                           interface:@"wlan0"] == nil,
         "a user name that is an option");
    PASS([NextBSDNetworkText connectArgumentsForSSID:@"Corp" passphrase:nil eapMethod:@"md5"
                                            identity:@"alice" anonymousIdentity:nil
                                          caCertPath:nil clientCertPath:nil privateKeyPath:nil
                                           interface:@"wlan0"] == nil,
         "an EAP type wlan does not know");
    PASS([NextBSDNetworkText connectArgumentsForSSID:@"Home" passphrase:@"--eap"
                                           eapMethod:nil identity:nil anonymousIdentity:nil
                                          caCertPath:nil clientCertPath:nil privateKeyPath:nil
                                           interface:@"wlan0"] == nil,
         "a passphrase wlan would take for the 802.1X form");
    PASS([NextBSDNetworkText connectArgumentsForSSID:@"Home" passphrase:@"x"
                                           eapMethod:nil identity:nil anonymousIdentity:nil
                                          caCertPath:nil clientCertPath:nil privateKeyPath:nil
                                           interface:@"-wlan0"] == nil,
         "an interface that is an option");
    PASS([NextBSDNetworkText connectArgumentsForSSID:@"123456789012345678901234567890123" passphrase:nil
                                           eapMethod:nil identity:nil anonymousIdentity:nil
                                          caCertPath:nil clientCertPath:nil privateKeyPath:nil
                                           interface:@"wlan0"] == nil,
         "a name longer than 802.11 allows");
  END_SET("wlan connect arguments")

  [arp release];
  return 0;
}
