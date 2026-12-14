/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PhoneSettings.h"

#include <arpa/inet.h>

NSString *PhoneAccountString(NSString *username, NSString *password,
                             NSString *server, NSString *localAddress)
{
    NSString *addr;
    /* baresip reads the credentials from the auth_user and auth_pass
     * parameters of the account line; a "password" parameter is not one it
     * knows, so a server that asks for authentication refused every
     * registration. */
    if (password.length > 0) {
        addr = [NSString stringWithFormat:@"\"%@\" <sip:%@@%@>;auth_user=%@;auth_pass=%@;transport=udp",
                username, username, server, username, password];
    } else {
        addr = [NSString stringWithFormat:@"<sip:%@@%@>;transport=udp", username, server];
    }
    if (localAddress.length > 0) {
        addr = [addr stringByAppendingFormat:@";laddr=%@", localAddress];
    }
    return addr;
}

NSString *PhoneCallURI(NSString *number, NSString *server)
{
    if ([number hasPrefix:@"sip:"] || [number hasPrefix:@"sips:"]) {
        return number;
    }
    /* A full address names its own domain; putting the user's server after
     * it made "sip:alice@example.org@server", which no server accepts. */
    if ([number rangeOfString:@"@"].location != NSNotFound) {
        return [@"sip:" stringByAppendingString:number];
    }
    return [NSString stringWithFormat:@"sip:%@@%@", number, server];
}

NSString *PhoneLocalAddressForServer(NSString *server, NSArray *localAddresses)
{
    struct in_addr serverAddr;
    if (server.length == 0 || inet_pton(AF_INET, server.UTF8String, &serverAddr) != 1) {
        return nil;
    }
    /* Assumes a /24 network, the size of nearly every home and office LAN. */
    uint32_t serverNet = ntohl(serverAddr.s_addr) & 0xFFFFFF00;
    for (NSString *local in localAddresses) {
        struct in_addr localAddr;
        if (inet_pton(AF_INET, local.UTF8String, &localAddr) != 1) {
            continue;
        }
        if ((ntohl(localAddr.s_addr) & 0xFFFFFF00) == serverNet) {
            return local;
        }
    }
    return nil;
}

NSString *PhoneFirstAvahiAddress(NSString *output)
{
    // Example output from avahi-browse -t -r _sip._udp:
    // = eth0 IPv4 Asterisk                                    SIP Call Manager     local
    //   hostname = [asterisk.local]
    //   address = [192.168.0.100]
    //   port = [5060]
    NSArray *lines = [output componentsSeparatedByString:@"\n"];
    for (NSString *line in lines) {
        NSRange tag = [line rangeOfString:@"address = ["];
        if (tag.location == NSNotFound) {
            continue;
        }
        NSUInteger start = NSMaxRange(tag);
        NSRange close = [line rangeOfString:@"]" options:0
                                      range:NSMakeRange(start, [line length] - start)];
        if (close.location != NSNotFound) {
            return [line substringWithRange:NSMakeRange(start, close.location - start)];
        }
    }
    return nil;
}
