/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* How to reach a discovered service: the URL the Open action hands to the
 * application registered for its scheme, and the text the Copy actions put
 * on the pasteboard. Foundation only so it can be unit tested. Full types
 * are such as "_ssh._tcp", with or without trailing dot or domain. */
@interface ServiceConnection : NSObject

/* "ssh" for _ssh._tcp, "smb" for _smb._tcp and so on; "http" for any other
 * TCP type, as before. nil for UDP types, for the device information type
 * (it has no port) and for nil. */
+ (NSString *)schemeForFullType:(NSString *)fullType;

/* The host without the trailing dot of a fully qualified name; nil if empty. */
+ (NSString *)cleanHost:(NSString *)host;

/* scheme://host[:port][path]; the port is left out when it is the default
 * of the scheme. nil without a scheme, host or port. */
+ (NSURL *)URLForFullType:(NSString *)fullType
                     host:(NSString *)host
                     port:(int)port
                     path:(NSString *)path;

/* "host:port"; nil without host or port. */
+ (NSString *)hostPortForHost:(NSString *)host port:(int)port;

/* What one types to connect: "ssh -p 2222 host" for _ssh, "sftp -P 2222 host"
 * for _sftp-ssh, otherwise the URL text. nil when the URL is nil. */
+ (NSString *)connectionTextForFullType:(NSString *)fullType
                                   host:(NSString *)host
                                   port:(int)port
                                   path:(NSString *)path;

@end
