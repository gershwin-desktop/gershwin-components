/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NextBSDNetworkText.h"

#include <arpa/inet.h>
#include <netinet/in.h>

static NSArray *Lines(NSString *text)
{
    if (!text) {
        return [NSArray array];
    }
    return [text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
}

static NSString *Trimmed(NSString *text)
{
    return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
}

static BOOL IsDecimal(NSString *text)
{
    NSUInteger i = 0;
    NSUInteger length = [text length];
    if (length > 0 && [text characterAtIndex:0] == '-') {
        i = 1;
    }
    if (i == length) {
        return NO;
    }
    for (; i < length; i++) {
        unichar c = [text characterAtIndex:i];
        if (c < '0' || c > '9') {
            return NO;
        }
    }
    return YES;
}

static BOOL IsBSSID(NSString *text)
{
    if ([text length] != 17) {
        return NO;
    }
    for (NSUInteger i = 0; i < 17; i++) {
        unichar c = [text characterAtIndex:i];
        if (i % 3 == 2) {
            if (c != ':') {
                return NO;
            }
        } else if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F'))) {
            return NO;
        }
    }
    return YES;
}

@implementation NextBSDNetworkText

#pragma mark - wlan(8)

+ (NSArray *)networksFromScanOutput:(NSString *)text
{
    NSMutableArray *networks = [NSMutableArray array];
    NSCharacterSet *space = [NSCharacterSet whitespaceCharacterSet];
    BOOL sawHeader = NO;

    for (NSString *line in Lines(text)) {
        if (!sawHeader) {
            sawHeader = [line hasPrefix:@"SSID "];
            continue;
        }
        NSMutableArray *words = [NSMutableArray array];
        for (NSString *word in [line componentsSeparatedByCharactersInSet:space]) {
            if ([word length] > 0) {
                [words addObject:word];
            }
        }
        /* BSSID, an optional bar of stars, signal, channel, security */
        if ([words count] < 4) {
            continue;
        }
        NSUInteger n = [words count];
        NSString *security = [words objectAtIndex:n - 1];
        NSString *channel = [words objectAtIndex:n - 2];
        NSString *rssi = [words objectAtIndex:n - 3];
        if (!IsDecimal(channel) || !IsDecimal(rssi)) {
            continue;
        }
        NSUInteger bssidIndex = n - 4;
        NSCharacterSet *stars = [NSCharacterSet characterSetWithCharactersInString:@"*"];
        if (bssidIndex > 0 && [[[words objectAtIndex:bssidIndex]
                stringByTrimmingCharactersInSet:stars] length] == 0) {
            bssidIndex--;
        }
        NSString *bssid = [words objectAtIndex:bssidIndex];
        if (!IsBSSID(bssid)) {
            continue;
        }
        /* The name is everything before the BSSID; the last match, since
           a name may itself look like one. */
        NSRange at = [line rangeOfString:bssid options:NSBackwardsSearch];
        NSString *name = [line substringToIndex:at.location];
        while ([name hasSuffix:@" "]) {
            name = [name substringToIndex:[name length] - 1];
        }
        if ([name length] == 0) {
            continue;
        }
        [networks addObject:[NSDictionary dictionaryWithObjectsAndKeys:
            name, @"ssid",
            [bssid lowercaseString], @"bssid",
            [NSNumber numberWithInt:[rssi intValue]], @"rssi",
            [NSNumber numberWithInt:[channel intValue]], @"channel",
            security, @"security",
            nil]];
    }
    return networks;
}

+ (NSDictionary *)statusFromStatusOutput:(NSString *)text
{
    NSMutableDictionary *status = [NSMutableDictionary dictionary];
    for (NSString *line in Lines(text)) {
        NSRange colon = [line rangeOfString:@":"];
        if (colon.location == NSNotFound || [line hasPrefix:@" "]) {
            continue;
        }
        NSString *key = [line substringToIndex:colon.location];
        if ([key isEqualToString:@"note"]) {
            continue;
        }
        NSString *value = Trimmed([line substringFromIndex:NSMaxRange(colon)]);
        [status setObject:value forKey:key];
    }
    return status;
}

+ (NSString *)messageFromErrorOutput:(NSString *)text
{
    NSString *message = nil;
    for (NSString *line in Lines(text)) {
        if ([Trimmed(line) length] > 0) {
            message = Trimmed(line);
            break;
        }
    }
    if (!message) {
        return nil;
    }
    if ([message hasPrefix:@"wlan: "]) {
        message = [message substringFromIndex:6];
    }
    NSArray *verbs = [NSArray arrayWithObjects:@"connect: ", @"disconnect: ", @"scan: ", nil];
    for (NSString *verb in verbs) {
        if ([message hasPrefix:verb]) {
            message = [message substringFromIndex:[verb length]];
            break;
        }
    }
    /* "'Home': the passphrase is incorrect" */
    if ([message hasPrefix:@"'"]) {
        NSRange end = [message rangeOfString:@"': "];
        if (end.location != NSNotFound) {
            message = [message substringFromIndex:NSMaxRange(end)];
        }
    }
    if ([message length] > 0) {
        message = [[[message substringToIndex:1] uppercaseString]
            stringByAppendingString:[message substringFromIndex:1]];
    }
    return message;
}

#pragma mark - scutil(8)

/* One value starting at lines[*index]: either the rest of a "key : value"
   line or a nested "<dictionary> {" / "<array> {" block. */
static id ScutilValue(NSString *start, NSArray *lines, NSUInteger *index);

static id ScutilBlock(BOOL isArray, NSArray *lines, NSUInteger *index)
{
    NSMutableDictionary *dict = [NSMutableDictionary dictionary];
    NSMutableArray *array = [NSMutableArray array];
    while (*index < [lines count]) {
        NSString *line = Trimmed([lines objectAtIndex:*index]);
        (*index)++;
        if ([line isEqualToString:@"}"]) {
            break;
        }
        NSRange sep = [line rangeOfString:@" : "];
        if (sep.location == NSNotFound) {
            continue;
        }
        NSString *key = [line substringToIndex:sep.location];
        id value = ScutilValue([line substringFromIndex:NSMaxRange(sep)], lines, index);
        if (isArray) {
            [array addObject:value];
        } else {
            [dict setObject:value forKey:key];
        }
    }
    return isArray ? (id)array : (id)dict;
}

static id ScutilValue(NSString *start, NSArray *lines, NSUInteger *index)
{
    if ([start isEqualToString:@"<dictionary> {"]) {
        return ScutilBlock(NO, lines, index);
    }
    if ([start isEqualToString:@"<array> {"]) {
        return ScutilBlock(YES, lines, index);
    }
    return start;
}

+ (NSArray *)valuesFromScutilOutput:(NSString *)text
{
    NSMutableArray *values = [NSMutableArray array];
    NSArray *lines = Lines(text);
    NSUInteger index = 0;
    NSMutableArray *keys = nil;

    while (index < [lines count]) {
        NSString *line = Trimmed([lines objectAtIndex:index]);
        index++;
        if ([line hasPrefix:@"subKey ["]) {
            /* A list's keys are numbered from 0, so a 0 starts the next
               list even right after another one. */
            if (!keys || [line hasPrefix:@"subKey [0]"]) {
                keys = [NSMutableArray array];
                [values addObject:keys];
            }
            NSRange eq = [line rangeOfString:@" = "];
            if (eq.location != NSNotFound) {
                [keys addObject:[line substringFromIndex:NSMaxRange(eq)]];
            }
            continue;
        }
        keys = nil;
        if ([line isEqualToString:@"no keys."]) {
            [values addObject:[NSArray array]];
        } else if ([line isEqualToString:@"No such key"]) {
            [values addObject:[NSNull null]];
        } else if ([line isEqualToString:@"<dictionary> {"] || [line isEqualToString:@"<array> {"]) {
            [values addObject:ScutilValue(line, lines, &index)];
        }
    }
    return values;
}

+ (BOOL)scutilOutputReportsFailure:(NSString *)text
{
    for (NSString *line in Lines(text)) {
        NSString *trimmed = Trimmed(line);
        if ([trimmed isEqualToString:@"Failed!"] || [trimmed hasPrefix:@"preference changes abandoned"]) {
            return YES;
        }
    }
    return NO;
}

#pragma mark - preferences.plist

static id DictionaryAt(id container, NSString *key)
{
    if (![container isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    id value = [container objectForKey:key];
    return [value isKindOfClass:[NSDictionary class]] ? value : nil;
}

+ (NSArray *)servicesFromPreferences:(NSDictionary *)preferences
{
    NSMutableArray *services = [NSMutableArray array];
    id currentSet = [preferences objectForKey:@"CurrentSet"];
    if (![currentSet isKindOfClass:[NSString class]] || ![currentSet hasPrefix:@"/Sets/"]) {
        return services;
    }
    NSDictionary *set = DictionaryAt(DictionaryAt(preferences, @"Sets"),
                                     [currentSet substringFromIndex:6]);
    NSDictionary *network = DictionaryAt(set, @"Network");
    NSDictionary *members = DictionaryAt(network, @"Service");
    NSDictionary *all = DictionaryAt(preferences, @"NetworkServices");

    NSMutableArray *ids = [NSMutableArray array];
    id order = [DictionaryAt(DictionaryAt(network, @"Global"), @"IPv4") objectForKey:@"ServiceOrder"];
    if ([order isKindOfClass:[NSArray class]]) {
        for (id serviceID in order) {
            if ([serviceID isKindOfClass:[NSString class]] && [members objectForKey:serviceID]) {
                [ids addObject:serviceID];
            }
        }
    }
    for (NSString *serviceID in [[members allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        if (![ids containsObject:serviceID]) {
            [ids addObject:serviceID];
        }
    }

    for (NSString *serviceID in ids) {
        /* A set's member is a link; only a link to the service's own
           entry is followed. */
        id link = [DictionaryAt(members, serviceID) objectForKey:@"__LINK__"];
        NSString *expected = [@"/NetworkServices/" stringByAppendingString:serviceID];
        NSDictionary *service = DictionaryAt(all, serviceID);
        if (![link isEqual:expected] || !service || ![self isServiceID:serviceID]) {
            continue;
        }
        NSDictionary *interface = DictionaryAt(service, @"Interface");
        NSString *device = [interface objectForKey:@"DeviceName"];
        if (![device isKindOfClass:[NSString class]] || ![self isInterfaceName:device]) {
            continue;
        }
        NSMutableDictionary *entry = [NSMutableDictionary dictionary];
        [entry setObject:serviceID forKey:@"id"];
        [entry setObject:device forKey:@"device"];
        id name = [service objectForKey:@"UserDefinedName"];
        if (![name isKindOfClass:[NSString class]]) {
            name = [interface objectForKey:@"UserDefinedName"];
        }
        [entry setObject:([name isKindOfClass:[NSString class]] ? name : device) forKey:@"name"];
        id hardware = [interface objectForKey:@"Hardware"];
        [entry setObject:([hardware isKindOfClass:[NSString class]] ? hardware : @"") forKey:@"hardware"];
        id inactive = [service objectForKey:@"__INACTIVE__"];
        [entry setObject:[NSNumber numberWithBool:[inactive respondsToSelector:@selector(boolValue)]
                                                  && [inactive boolValue]]
                  forKey:@"inactive"];
        if (DictionaryAt(service, @"IPv4")) {
            [entry setObject:DictionaryAt(service, @"IPv4") forKey:@"IPv4"];
        }
        if (DictionaryAt(service, @"DNS")) {
            [entry setObject:DictionaryAt(service, @"DNS") forKey:@"DNS"];
        }
        [services addObject:entry];
    }
    return services;
}

#pragma mark - Validation

+ (BOOL)isServiceID:(NSString *)text
{
    if ([text length] == 0 || [text length] > 64) {
        return NO;
    }
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"];
    return [[text stringByTrimmingCharactersInSet:allowed] length] == 0;
}

+ (BOOL)isInterfaceName:(NSString *)text
{
    if ([text length] == 0 || [text length] > 15) {
        return NO;
    }
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789."];
    unichar first = [text characterAtIndex:0];
    return first >= 'a' && first <= 'z'
        && [[text stringByTrimmingCharactersInSet:allowed] length] == 0;
}

+ (BOOL)isIPv4Address:(NSString *)text
{
    struct in_addr addr;
    return [text length] > 0 && inet_pton(AF_INET, [text UTF8String], &addr) == 1;
}

+ (BOOL)isIPAddress:(NSString *)text
{
    struct in6_addr addr6;
    if ([self isIPv4Address:text]) {
        return YES;
    }
    return [text length] > 0 && inet_pton(AF_INET6, [text UTF8String], &addr6) == 1;
}

+ (BOOL)isDomainName:(NSString *)text
{
    if ([text length] == 0 || [text length] > 253 || [text hasPrefix:@"-"] || [text hasPrefix:@"."]) {
        return NO;
    }
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-."];
    return [[text stringByTrimmingCharactersInSet:allowed] length] == 0;
}

#pragma mark - scutil --prefs and --net

+ (NSString *)prefsCommandsForService:(NSString *)serviceID
                               method:(NSString *)method
                              address:(NSString *)address
                           subnetMask:(NSString *)subnetMask
                               router:(NSString *)router
                           dnsServers:(NSArray *)dnsServers
                        searchDomains:(NSArray *)searchDomains
{
    if (![self isServiceID:serviceID]) {
        return nil;
    }
    NSString *service = [@"/NetworkServices/" stringByAppendingString:serviceID];
    NSMutableString *commands = [NSMutableString string];

    if ([method isEqualToString:@"DHCP"]) {
        [commands appendFormat:@"d.init\nd.add ConfigMethod DHCP\nset %@/IPv4\n", service];
    } else if ([method isEqualToString:@"Manual"]) {
        if (![self isIPv4Address:address] || ![self isIPv4Address:subnetMask]) {
            return nil;
        }
        [commands appendFormat:@"d.init\nd.add ConfigMethod Manual\n"
            @"d.add Addresses * %@\nd.add SubnetMasks * %@\n", address, subnetMask];
        if ([router length] > 0) {
            if (![self isIPv4Address:router]) {
                return nil;
            }
            [commands appendFormat:@"d.add Router %@\n", router];
        }
        [commands appendFormat:@"set %@/IPv4\n", service];
    } else if ([method isEqualToString:@"Off"]) {
        /* A service without an IPv4 entity runs no IPv4. */
        [commands appendFormat:@"remove %@/IPv4\n", service];
    } else {
        return nil;
    }

    if (!dnsServers && !searchDomains) {
        [commands appendString:@"commit\napply\nquit\n"];
        return commands;
    }
    /* An empty DNS entity, as the default services have, leaves the
       servers and domains to the network. */
    [commands appendString:@"d.init\n"];
    if ([dnsServers count] > 0) {
        for (NSString *server in dnsServers) {
            if (![self isIPAddress:server]) {
                return nil;
            }
        }
        [commands appendFormat:@"d.add ServerAddresses * %@\n", [dnsServers componentsJoinedByString:@" "]];
    }
    if ([searchDomains count] > 0) {
        for (NSString *domain in searchDomains) {
            if (![self isDomainName:domain]) {
                return nil;
            }
        }
        [commands appendFormat:@"d.add SearchDomains * %@\n", [searchDomains componentsJoinedByString:@" "]];
    }
    [commands appendFormat:@"set %@/DNS\n", service];

    [commands appendString:@"commit\napply\nquit\n"];
    return commands;
}

+ (NSArray *)connectArgumentsForSSID:(NSString *)ssid
                          passphrase:(NSString *)passphrase
                           eapMethod:(NSString *)eapMethod
                            identity:(NSString *)identity
                   anonymousIdentity:(NSString *)anonymousIdentity
                          caCertPath:(NSString *)caCertPath
                      clientCertPath:(NSString *)clientCertPath
                      privateKeyPath:(NSString *)privateKeyPath
                           interface:(NSString *)interfaceName
{
    /* 802.11 allows 32 bytes of name, and WPA 8 to 63 characters (or 64
       hex digits) of passphrase. */
    NSUInteger ssidBytes = [ssid lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if (ssidBytes == 0 || ssidBytes > 32 || ![self isInterfaceName:interfaceName]) {
        return nil;
    }
    NSMutableArray *args = [NSMutableArray arrayWithObjects:@"connect", @"-w", ssid, nil];

    if ([eapMethod length] == 0) {
        NSString *psk = passphrase ? passphrase : @"";
        /* wlan switches to the 802.1X form on any later "--eap". */
        if ([psk length] > 64 || [psk isEqualToString:@"--eap"]) {
            return nil;
        }
        [args addObject:psk];
        [args addObject:interfaceName];
        return args;
    }

    NSArray *methods = [NSArray arrayWithObjects:@"peap", @"ttls", @"tls", nil];
    if (![methods containsObject:eapMethod] || [identity length] == 0) {
        return nil;
    }
    NSArray *pairs = [NSArray arrayWithObjects:
        @"--user", identity,
        @"--anonymous-identity", anonymousIdentity ? anonymousIdentity : @"",
        @"--ca-cert", caCertPath ? caCertPath : @"",
        @"--client-cert", clientCertPath ? clientCertPath : @"",
        @"--private-key", privateKeyPath ? privateKeyPath : @"",
        nil];
    [args addObject:@"--eap"];
    [args addObject:eapMethod];
    for (NSUInteger i = 0; i < [pairs count]; i += 2) {
        NSString *value = [pairs objectAtIndex:i + 1];
        if ([value length] == 0) {
            continue;
        }
        /* getopt_long would take a value that starts with "-" for the
           next option. */
        if ([value hasPrefix:@"-"]) {
            return nil;
        }
        [args addObject:[pairs objectAtIndex:i]];
        [args addObject:value];
    }
    [args addObject:interfaceName];
    return args;
}

+ (NSString *)netCommandsForService:(NSString *)serviceID enable:(BOOL)enable
{
    if (![self isServiceID:serviceID]) {
        return nil;
    }
    return [NSString stringWithFormat:@"select service %@\n%@ service\ncommit\napply\nquit\n",
        serviceID, enable ? @"enable" : @"disable"];
}

@end
