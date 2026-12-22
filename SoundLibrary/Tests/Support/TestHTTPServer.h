/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* TestHTTPServer.h - a web server on the loopback address for tests that
 * need real answers (redirects, 304, slow servers) without the Internet. */

#import <Foundation/Foundation.h>

/// The answer to one request: PATH and the request's HEADERS (names in
/// lower case) in, the whole response out; nil closes the connection.
typedef NSData *(^TestHTTPHandler)(NSString *path, NSDictionary *headers);

@interface TestHTTPServer : NSObject
{
@public
    int _socket;
    unsigned short _port;
    TestHTTPHandler _handler;
    NSMutableArray *_paths;
}
/// Listens on 127.0.0.1 on a free port and answers on a thread of its own.
- (instancetype)initWithHandler:(TestHTTPHandler)handler;
/// http://127.0.0.1:PORT
- (NSString *)base;
/// The paths asked for so far, in order.
- (NSArray *)paths;
@end

/// A response with the status, the headers and the body (Content-Length
/// is added).
NSData *TestHTTPResponse(int status, NSDictionary *headers, NSString *body);
