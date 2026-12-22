/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PodcastHTTP.h"

// NSURLConnection of the GNUstep base library takes a 304 for a broken
// redirect and fails, and it does not follow a redirect to a relative
// address (the request times out). NSURLSession does both right, so feeds,
// episodes and pictures are asked for through it.
static NSURLSession *sharedSession(void)
{
    static NSURLSession *session = nil;
    @synchronized ([NSURLSession class]) {
        if (session == nil) {
            NSURLSessionConfiguration *configuration = [NSURLSessionConfiguration ephemeralSessionConfiguration];
            session = [[NSURLSession sessionWithConfiguration:configuration] retain];
        }
    }
    return session;
}

NSData *PodcastHTTPGet(NSURLRequest *request, NSURLResponse **response, NSError **error)
{
    NSString *scheme = [[[request URL] scheme] lowercaseString];
    if (![scheme isEqualToString:@"http"] && ![scheme isEqualToString:@"https"]) {
        NSData *data = [NSData dataWithContentsOfURL:[request URL] options:0 error:error];
        if (response && [request URL]) {
            *response = [[[NSURLResponse alloc] initWithURL:[request URL] MIMEType:nil
                                      expectedContentLength:(NSInteger)[data length] textEncodingName:nil] autorelease];
        }
        return data;
    }
    NSCondition *done = [[NSCondition alloc] init];
    __block BOOL finished = NO;
    __block NSData *body = nil;
    __block NSURLResponse *answer = nil;
    __block NSError *failure = nil;
    NSURLSessionDataTask *task = [sharedSession() dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
            [done lock];
            body = [data retain];
            answer = [r retain];
            failure = [e retain];
            finished = YES;
            [done signal];
            [done unlock];
        }];
    [task resume];
    // The request's own timeout ends the task; this only guards against
    // a task that never reports back
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:[request timeoutInterval] + 30.0];
    [done lock];
    while (!finished && [done waitUntilDate:limit]) {
    }
    BOOL ended = finished;
    [done unlock];
    if (!ended) {
        [task cancel];
        if (error) {
            *error = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil];
        }
        [done release];
        return nil;
    }
    [done release];
    if (response) {
        *response = [answer autorelease];
    } else {
        [answer release];
    }
    if (error) {
        *error = [failure autorelease];
    } else {
        [failure release];
    }
    return [body autorelease];
}
