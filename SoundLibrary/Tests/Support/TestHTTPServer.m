/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TestHTTPServer.h"
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>
#include <string.h>

NSData *TestHTTPResponse(int status, NSDictionary *headers, NSString *body)
{
    NSData *bytes = [body dataUsingEncoding: NSUTF8StringEncoding] ?: [NSData data];
    NSMutableString *head = [NSMutableString stringWithFormat: @"HTTP/1.1 %d Status\r\n", status];
    for (NSString *name in headers) {
        [head appendFormat: @"%@: %@\r\n", name, [headers objectForKey: name]];
    }
    [head appendFormat: @"Content-Length: %lu\r\nConnection: close\r\n\r\n", (unsigned long)[bytes length]];
    NSMutableData *out = [NSMutableData dataWithData: [head dataUsingEncoding: NSUTF8StringEncoding]];
    [out appendData: bytes];
    return out;
}

@implementation TestHTTPServer

- (instancetype)initWithHandler:(TestHTTPHandler)handler
{
    if ((self = [super init])) {
        _handler = [handler copy];
        _paths = [NSMutableArray new];
        _socket = socket(AF_INET, SOCK_STREAM, 0);
        int yes = 1;
        setsockopt(_socket, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));
        struct sockaddr_in addr;
        memset(&addr, 0, sizeof(addr));
        addr.sin_family = AF_INET;
        addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        addr.sin_port = 0;
        socklen_t len = sizeof(addr);
        if (bind(_socket, (struct sockaddr *)&addr, sizeof(addr)) != 0 || listen(_socket, 16) != 0
            || getsockname(_socket, (struct sockaddr *)&addr, &len) != 0) {
            [self release];
            return nil;
        }
        _port = ntohs(addr.sin_port);
        [NSThread detachNewThreadSelector: @selector(serve) toTarget: self withObject: nil];
    }
    return self;
}

- (NSString *)base
{
    return [NSString stringWithFormat: @"http://127.0.0.1:%u", (unsigned)_port];
}

- (NSArray *)paths
{
    @synchronized (_paths) {
        return [[_paths copy] autorelease];
    }
}

- (void)serve
{
    for (;;) {
        int client = accept(_socket, NULL, NULL);
        if (client < 0) {
            return;
        }
        [NSThread detachNewThreadSelector: @selector(answer:) toTarget: self
                               withObject: [NSNumber numberWithInt: client]];
    }
}

- (void)answer:(NSNumber *)number
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    int client = [number intValue];
    NSMutableData *request = [NSMutableData data];
    char buffer[4096];
    while ([request length] < 65536) {
        ssize_t n = read(client, buffer, sizeof(buffer));
        if (n <= 0) {
            break;
        }
        [request appendBytes: buffer length: (NSUInteger)n];
        NSString *text = [[[NSString alloc] initWithData: request encoding: NSISOLatin1StringEncoding] autorelease];
        if ([text rangeOfString: @"\r\n\r\n"].location != NSNotFound) {
            break;
        }
    }
    NSString *text = [[[NSString alloc] initWithData: request encoding: NSISOLatin1StringEncoding] autorelease];
    NSArray *lines = [text componentsSeparatedByString: @"\r\n"];
    NSArray *first = [[lines firstObject] componentsSeparatedByString: @" "];
    NSString *path = [first count] > 1 ? [first objectAtIndex: 1] : @"";
    NSMutableDictionary *headers = [NSMutableDictionary dictionary];
    for (NSString *line in lines) {
        NSRange colon = [line rangeOfString: @":"];
        if (colon.location != NSNotFound) {
            [headers setObject: [[line substringFromIndex: NSMaxRange(colon)]
                                   stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]
                        forKey: [[line substringToIndex: colon.location] lowercaseString]];
        }
    }
    @synchronized (_paths) {
        [_paths addObject: path];
    }
    NSData *response = _handler(path, headers);
    if (response) {
        const char *bytes = [response bytes];
        NSUInteger sent = 0;
        while (sent < [response length]) {
            ssize_t n = write(client, bytes + sent, [response length] - sent);
            if (n <= 0) {
                break;
            }
            sent += (NSUInteger)n;
        }
    }
    close(client);
    [pool release];
}

@end
