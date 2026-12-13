/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The name and password of the WLAN network this computer creates for
   others to join.  The pane and the menu extra run in different
   processes and must offer the same network, so both are kept in the
   defaults domain io.github.gershwin-desktop.Network. */
@interface NetworkAccessPointSettings : NSObject

/* The stored name, or the computer's name the first time. */
+ (NSString *)name;

/* The stored password, empty for an open network, or a new one, stored,
   the first time: a network is protected unless the user chose not to. */
+ (NSString *)password;

+ (void)setName:(NSString *)name password:(NSString *)password;

/* 1 to 32 bytes, as 802.11 allows. */
+ (BOOL)isValidName:(NSString *)name;

/* 8 to 63 printable ASCII characters, as WPA2 Personal allows. */
+ (BOOL)isValidPassword:(NSString *)password;

/* A valid password, or none for an open network. */
+ (BOOL)isAcceptablePassword:(NSString *)password;

/* Three groups of four letters and digits that cannot be mistaken for
   one another (no 0, O, 1, l, I), separated by "-": easy to read out
   and type on a phone. */
+ (NSString *)generatedPassword;

/* Installs what creating the network needs and the system may lack
   (NetworkManager's hotspot hands out addresses with dnsmasq), through
   OnDemand, from the Dependencies-AccessPoint.plist in bundle: only when
   someone creates a network, so no system carries it otherwise.  NO
   when the user declined or the install failed. */
+ (BOOL)installPackagesFromBundle:(NSBundle *)bundle;

/* A name of at most 32 bytes from the computer's host name, without
   its domain. */
+ (NSString *)nameFromHostName:(NSString *)hostName;

@end
