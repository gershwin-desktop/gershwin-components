/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* What Phone hands to the SIP stack and reads from avahi-browse, kept apart
 * from libre and baresip so the tests can check it without them. */

/* The baresip account line for a user on a server, with the password as
 * auth_pass when there is one and the local address to send from as laddr
 * when one is known. */
NSString *PhoneAccountString(NSString *username, NSString *password,
                             NSString *server, NSString *localAddress);

/* The SIP URI to call for what the user typed: a sip: or sips: URI as it
 * is, an address with an @ as a sip: URI, anything else as a number on the
 * user's server. */
NSString *PhoneCallURI(NSString *number, NSString *server);

/* Of the local IPv4 addresses, the first in the same /24 network as an
 * IPv4 server address, so the phone registers from the address the server
 * can reach; nil for a server given by name or in no local network. */
NSString *PhoneLocalAddressForServer(NSString *server, NSArray *localAddresses);

/* The first address avahi-browse -r printed for a resolved service. */
NSString *PhoneFirstAvahiAddress(NSString *output);
