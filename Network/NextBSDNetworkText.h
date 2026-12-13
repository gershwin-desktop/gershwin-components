/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Reads what NextBSD's wlan(8) and scutil(8) print, and writes the
   commands scutil --prefs and scutil --net read.  Pure, so it is tested
   on any system. */
@interface NextBSDNetworkText : NSObject

/* "wlan scan": one dictionary per network with "ssid", "bssid",
   "rssi" (NSNumber, dBm), "channel" (NSNumber) and "security" (open,
   WEP, WPA, WPA2, WPA3 or 802.1X).  Read from the right, because the
   tool pads the name to 32 bytes and a longer name, or one with
   non-ASCII letters, shifts every column after it. */
+ (NSArray *)networksFromScanOutput:(NSString *)text;

/* "wlan status": "interface", "state", "ssid", "bssid", "signal",
   "channel", "security" and "last join" as the tool names them, each
   as printed. */
+ (NSDictionary *)statusFromStatusOutput:(NSString *)text;

/* What scutil prints for a sequence of "show" and "list" commands, one
   value per command: NSDictionary and NSArray as nested, everything
   else as NSString, NSNull for "No such key", and an NSArray of key
   names for a "list" ("no keys." is an empty one). */
+ (NSArray *)valuesFromScutilOutput:(NSString *)text;

/* Whether scutil --prefs or scutil --net refused a command: both exit 0
   whatever happens and only print "Failed!". */
+ (BOOL)scutilOutputReportsFailure:(NSString *)text;

/* What wlan(8) printed on standard error, as one sentence without the
   "wlan: verb: 'network':" prefix. */
+ (NSString *)messageFromErrorOutput:(NSString *)text;

/* The network services of the current set in
   /Local/Library/Preferences/SystemConfiguration/preferences.plist, in
   the set's service order: one dictionary per service with "id",
   "name", "device", "hardware", "inactive" (NSNumber), and "IPv4" and
   "DNS" when the service has them.  Disabled services are included:
   configd's Setup: keys leave them out, so they could not be enabled
   again from there. */
+ (NSArray *)servicesFromPreferences:(NSDictionary *)preferences;

/* The arguments of "wlan connect -w" for a WPA or open network
   (passphrase nil or empty), or with an eapMethod ("peap", "ttls",
   "tls") for 802.1X; the 802.1X password is not among them, wlan reads
   it from standard input.  nil when a value could be read as an option
   or the arguments are incomplete. */
+ (NSArray *)connectArgumentsForSSID:(NSString *)ssid
                          passphrase:(NSString *)passphrase
                           eapMethod:(NSString *)eapMethod
                            identity:(NSString *)identity
                   anonymousIdentity:(NSString *)anonymousIdentity
                          caCertPath:(NSString *)caCertPath
                      clientCertPath:(NSString *)clientCertPath
                      privateKeyPath:(NSString *)privateKeyPath
                           interface:(NSString *)interfaceName;

+ (BOOL)isInterfaceName:(NSString *)text;

/* The scutil --prefs commands that store IPv4 and DNS for a network
   service and apply them.  method is "DHCP", "Manual" or "Off";
   address, subnetMask and router are used for "Manual" only (router may
   be nil).  dnsServers and searchDomains both nil leave the DNS entity
   alone; otherwise it is replaced, and empty ones leave the servers and
   domains to the network.  nil when a value could reach scutil as anything but one
   address, name or service ID. */
+ (NSString *)prefsCommandsForService:(NSString *)serviceID
                               method:(NSString *)method
                              address:(NSString *)address
                           subnetMask:(NSString *)subnetMask
                               router:(NSString *)router
                           dnsServers:(NSArray *)dnsServers
                        searchDomains:(NSArray *)searchDomains;

/* The scutil --net commands that enable or disable a network service.
   nil for an ID that is not one. */
+ (NSString *)netCommandsForService:(NSString *)serviceID enable:(BOOL)enable;

+ (BOOL)isServiceID:(NSString *)text;
+ (BOOL)isIPv4Address:(NSString *)text;
+ (BOOL)isIPAddress:(NSString *)text;
+ (BOOL)isDomainName:(NSString *)text;

@end
