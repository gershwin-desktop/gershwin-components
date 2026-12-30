/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NativeBSDBackend.h"
#include "bsd-wlan.h"
#include <net/if.h>
#include <stdlib.h>
#include <string.h>

/* Access points, not networks: several can belong to one network. */
static const int MaxAccessPoints = 256;

/* Network names are bytes; the ones that are not UTF-8 cannot be shown or
   handed to network-helper again, so they are left out (nil). */
static NSString *NameFromBytes(const void *bytes, size_t length)
{
    if (length == 0 || memchr(bytes, 0, length) != NULL) {
        return nil;
    }
    return [[[NSString alloc] initWithBytes:bytes length:length
                                   encoding:NSUTF8StringEncoding] autorelease];
}

/* "436166c3a9" as the name it stands for; nil when it is not hex. */
static NSString *NameFromHex(NSString *hex)
{
    uint8_t bytes[BW_SSID_MAX];
    NSUInteger length = [hex length];
    if (length == 0 || length % 2 != 0 || length > 2 * sizeof(bytes)) {
        return nil;
    }
    for (NSUInteger i = 0; i < length; i++) {
        unichar c = [hex characterAtIndex:i];
        int digit = c >= '0' && c <= '9' ? c - '0'
            : c >= 'a' && c <= 'f' ? c - 'a' + 10
            : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
        if (digit < 0) {
            return nil;
        }
        bytes[i / 2] = i % 2 == 0 ? digit << 4 : bytes[i / 2] | digit;
    }
    return NameFromBytes(bytes, length / 2);
}

static WLANSecurityType SecurityType(enum bw_security security)
{
    switch (security) {
        case BW_OPEN: return WLANSecurityNone;
        case BW_WEP: return WLANSecurityWEP;
        case BW_WPA1: return WLANSecurityWPA;
        case BW_WPA2: return WLANSecurityWPA2;
        case BW_WPA3: return WLANSecurityWPA3;
        case BW_ENTERPRISE: return WLANSecurityEnterprise;
    }
    return WLANSecurityWPA2;
}

@implementation NativeBSDBackend

+ (BOOL)isSupportedSystem
{
#if defined(__OpenBSD__) || defined(__NetBSD__)
    return YES;
#else
    return NO;
#endif
}

- (NSString *)backendName
{
    return @"BSD net80211";
}

#pragma mark - Interfaces

/* OpenBSD's ifconfig has no -l. */
- (NSArray *)listInterfaceNames
{
    NSMutableArray *names = [NSMutableArray array];
    struct if_nameindex *list = if_nameindex();
    for (struct if_nameindex *entry = list; entry && entry->if_name; entry++) {
        [names addObject:[NSString stringWithUTF8String:entry->if_name]];
    }
    if (list) {
        if_freenameindex(list);
    }
    return names;
}

- (NetworkInterfaceType)classifyInterface:(NSString *)ifaceName
{
    if (ifaceName && bw_is_wlan([ifaceName UTF8String])) {
        return NetworkInterfaceTypeWLAN;
    }
    return [super classifyInterface:ifaceName];
}

- (NetworkConnectionState)parseInterfaceState:(NSString *)output
{
    NetworkConnectionState state = [super parseInterfaceState:output];
    /* What both print for a card that has not joined a network. */
    if (state == NetworkConnectionStateConnected
        && [output rangeOfString:@"status: no network"].location != NSNotFound) {
        return NetworkConnectionStateDisconnected;
    }
    return state;
}

/* "lladdr" on OpenBSD, "address:" on NetBSD, where FreeBSD says "ether". */
- (NSString *)parseHardwareAddress:(NSString *)output
{
    for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:
                             [NSCharacterSet whitespaceCharacterSet]];
        for (NSString *word in @[@"lladdr ", @"address: "]) {
            if ([trimmed hasPrefix:word]) {
                return [trimmed substringFromIndex:[word length]];
            }
        }
    }
    return [super parseHardwareAddress:output];
}

+ (BOOL)getAddress:(NSString **)address subnetMask:(NSString **)mask ofPrefix:(NSString *)text
{
    NSArray *parts = [text componentsSeparatedByString:@"/"];
    if ([parts count] != 2) {
        return NO;
    }
    int bits = [[parts objectAtIndex:1] intValue];
    if (bits < 0 || bits > 32) {
        return NO;
    }
    uint32_t value = bits == 0 ? 0 : 0xffffffffU << (32 - bits);
    *address = [parts objectAtIndex:0];
    *mask = [NSString stringWithFormat:@"%u.%u.%u.%u", value >> 24, (value >> 16) & 0xff,
             (value >> 8) & 0xff, value & 0xff];
    return YES;
}

- (IPConfiguration *)parseIPv4Config:(NSString *)output
{
    IPConfiguration *config = [super parseIPv4Config:output];
    NSString *address = nil;
    NSString *mask = nil;
    if ([NativeBSDBackend getAddress:&address subnetMask:&mask ofPrefix:[config address]]) {
        [config setAddress:address];
        [config setSubnetMask:mask];
    }
    return config;
}

/* Only FreeBSD's rc.conf needs an entry before a card works. */
- (BOOL)setupNIC:(NSString *)deviceName
{
    return YES;
}

#pragma mark - The card

- (NSString *)discoverWLANDevice
{
    char name[BW_NAME_SIZE];
    NSString *found = bw_first_device(name, sizeof(name))
        ? [NSString stringWithUTF8String:name] : nil;
    @synchronized (self) {
        if (found != primaryWLANDevice && ![found isEqualToString:primaryWLANDevice]) {
            /* Another thread may be using the old name. */
            [primaryWLANDevice autorelease];
            primaryWLANDevice = [found retain];
        }
    }
    return found;
}

- (void)ensureWLANDevice
{
    [self discoverWLANDevice];
}

- (BOOL)isWLANEnabled
{
    struct bw_status status;
    NSString *device = [self discoverWLANDevice];
    wifiEnabled = device && bw_get_status([device UTF8String], &status) && status.up;
    return wifiEnabled;
}

#pragma mark - Networks

/* Asks the card to look again where it does not do so by itself.  With
   sudo -n, which fails instead of asking for a password: opening a menu must
   not bring up a password dialog. */
- (void)lookForNetworks:(NSString *)device
{
    struct bw_status status;
    if (!helperPath || !sudoPath || !bw_get_status([device UTF8String], &status) || !status.up) {
        return;
    }
#if defined(__NetBSD__)
    /* A scan would end the connection. */
    if (status.joined) {
        return;
    }
#else
    /* The kernel keeps looking until it has joined a network. */
    if (!status.joined) {
        return;
    }
#endif
    [self runCommandWithStatus:sudoPath arguments:@[@"-n", helperPath, @"wlan-scan"] output:NULL];
}

- (NSArray *)scanForWLANs
{
    return [self scanForWLANsRescanning:YES];
}

- (NSArray *)scanForWLANsRescanning:(BOOL)rescanning
{
    NSString *device = [self discoverWLANDevice];
    if (!device) {
        return @[];
    }
    if (rescanning) {
        [self lookForNetworks:device];
    }

    struct bw_network *heard = calloc(MaxAccessPoints, sizeof(*heard));
    if (!heard) {
        return @[];
    }
    struct bw_status status;
    BOOL joined = bw_get_status([device UTF8String], &status) && status.joined;
    NSString *joinedName = joined ? NameFromBytes(status.ssid, status.ssid_len) : nil;
    int count = bw_get_networks([device UTF8String], heard, MaxAccessPoints);
    NSMutableDictionary *byName = [NSMutableDictionary dictionary];
    NSMutableSet *saved = [NSMutableSet set];
    for (NetworkConnection *connection in [self savedConnections]) {
        [saved addObject:[connection ssid]];
    }

    for (int i = 0; i < count; i++) {
        NSString *name = NameFromBytes(heard[i].ssid, heard[i].ssid_len);
        if (!name) {
            continue;
        }
        /* One entry per network: the access point in use, else the
           strongest one. */
        BOOL inUse = [name isEqualToString:joinedName];
        BOOL thisPoint = inUse && memcmp(heard[i].bssid, status.bssid, sizeof(status.bssid)) == 0;
        WLAN *known = [byName objectForKey:name];
        if (known && !thisPoint && [known signalStrength] >= heard[i].dbm) {
            continue;
        }
        const uint8_t *b = heard[i].bssid;
        WLAN *network = [[[WLAN alloc] init] autorelease];
        [network setSsid:name];
        [network setBssid:[NSString stringWithFormat:@"%02x:%02x:%02x:%02x:%02x:%02x",
                           b[0], b[1], b[2], b[3], b[4], b[5]]];
        [network setChannel:heard[i].channel];
        [network setFrequency:heard[i].frequency];
        [network setSignalStrength:heard[i].dbm];
        [network setSecurity:SecurityType(heard[i].security)];
        [network setIsConnected:inUse];
        [network setIsSaved:[saved containsObject:name]];
        [byName setObject:network forKey:name];
        if (thisPoint) {
            /* Nothing after it may take its place. */
            for (int j = i + 1; j < count; j++) {
                if (heard[j].ssid_len == heard[i].ssid_len
                    && memcmp(heard[j].ssid, heard[i].ssid, heard[i].ssid_len) == 0) {
                    heard[j].ssid_len = 0;
                }
            }
        }
    }
    free(heard);

    return [[byName allValues] sortedArrayUsingComparator:
        ^NSComparisonResult(WLAN *a, WLAN *b) {
        if ([a signalStrength] != [b signalStrength]) {
            return [a signalStrength] > [b signalStrength] ? NSOrderedAscending
                                                           : NSOrderedDescending;
        }
        return [[a ssid] compare:[b ssid]];
    }];
}

/* From the kernel, not from the last scan, which may be older. */
- (WLAN *)connectedWLAN
{
    struct bw_status status;
    NSString *device = [self discoverWLANDevice];
    if (!device || !bw_get_status([device UTF8String], &status) || !status.joined) {
        return nil;
    }
    for (WLAN *network in [self scanForWLANsRescanning:NO]) {
        if ([network isConnected]) {
            return network;
        }
    }
    NSString *name = NameFromBytes(status.ssid, status.ssid_len);
    if (!name) {
        return nil;
    }
    WLAN *network = [[[WLAN alloc] init] autorelease];
    [network setSsid:name];
    [network setIsConnected:YES];
    return network;
}

- (BOOL)connectToWLAN:(WLAN *)network withPassword:(NSString *)password
{
    NSString *format = nil;
    switch ([network security]) {
        case WLANSecurityWEP:
            format = NSLocalizedString(@"'%@' uses WEP, which is not secure and not supported.",
                                       @"WLAN error");
            break;
        case WLANSecurityWPA3:
            format = NSLocalizedString(@"'%@' only accepts WPA3, which this system does not support yet.",
                                       @"WLAN error");
            break;
        case WLANSecurityEnterprise:
            format = NSLocalizedString(@"'%@' asks for a user name (802.1X), which is not supported yet.",
                                       @"WLAN error");
            break;
#if defined(__OpenBSD__)
        case WLANSecurityWPA:
            format = NSLocalizedString(@"'%@' uses the first version of WPA, which is not secure and not supported.",
                                       @"WLAN error");
            break;
#endif
        default:
            break;
    }
    if (format) {
        [self reportErrorWithMessage:[NSString stringWithFormat:format, [network ssid]]];
        return NO;
    }
    return [super connectToWLAN:network withPassword:password];
}

#pragma mark - Saved networks

+ (NSArray *)networkNamesInHostnameFile:(NSString *)text
{
    NSMutableArray *names = [NSMutableArray array];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:
                             [NSCharacterSet whitespaceCharacterSet]];
        if (![trimmed hasPrefix:@"join "] && ![trimmed hasPrefix:@"nwid "]) {
            continue;
        }
        NSString *name = [trimmed substringFromIndex:5];
        if ([name hasPrefix:@"\""]) {
            NSRange end = [name rangeOfString:@"\"" options:0
                                        range:NSMakeRange(1, [name length] - 1)];
            name = end.location == NSNotFound ? nil
                : [name substringWithRange:NSMakeRange(1, end.location - 1)];
        } else {
            name = [[name componentsSeparatedByString:@" "] objectAtIndex:0];
            if ([name hasPrefix:@"0x"]) {
                name = NameFromHex([name substringFromIndex:2]);
            }
        }
        if ([name length] > 0 && ![names containsObject:name]) {
            [names addObject:name];
        }
    }
    return names;
}

+ (NSArray *)networkNamesInSupplicantFile:(NSString *)text
{
    NSMutableArray *names = [NSMutableArray array];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:
                             [NSCharacterSet whitespaceCharacterSet]];
        if (![trimmed hasPrefix:@"ssid="]) {
            continue;
        }
        NSString *name = [trimmed substringFromIndex:5];
        if ([name length] >= 2 && [name hasPrefix:@"\""] && [name hasSuffix:@"\""]) {
            name = [name substringWithRange:NSMakeRange(1, [name length] - 2)];
        } else {
            name = NameFromHex(name);
        }
        if ([name length] > 0 && ![names containsObject:name]) {
            [names addObject:name];
        }
    }
    return names;
}

- (NSArray *)savedConnections
{
    NSArray *names = @[];
#if defined(__OpenBSD__)
    /* Readable for the group wheel. */
    NSString *device = [self discoverWLANDevice];
    if (device) {
        names = [NativeBSDBackend networkNamesInHostnameFile:
            [NSString stringWithContentsOfFile:[@"/etc/hostname." stringByAppendingString:device]
                                      encoding:NSUTF8StringEncoding error:NULL]];
    }
#else
    names = [NativeBSDBackend networkNamesInSupplicantFile:
        [NSString stringWithContentsOfFile:@"/etc/wpa_supplicant.conf"
                                  encoding:NSUTF8StringEncoding error:NULL]];
#endif
    NSMutableArray *connections = [NSMutableArray array];
    for (NSString *name in names) {
        NetworkConnection *connection = [[[NetworkConnection alloc] init] autorelease];
        [connection setName:name];
        [connection setSsid:name];
        [connection setType:NetworkInterfaceTypeWLAN];
        [connection setAutoConnect:YES];
        [connection setUuid:name];
        [connection setIdentifier:name];
        [connections addObject:connection];
    }
    /* connectionWithUUID: and refresh read the cache on the main thread. */
    if ([NSThread isMainThread]) {
        [cachedConnections setArray:connections];
    }
    return connections;
}

@end
