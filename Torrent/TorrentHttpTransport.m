/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentHttpTransport.h"

static NSString *const kHttpErrorDomain = @"io.github.gershwin-desktop.Torrent.Http";
static NSString *const kSessionHeader = @"X-Transmission-Session-Id";

static NSError *HttpError(NSString *text)
{
  return [NSError errorWithDomain: kHttpErrorDomain
                             code: 1
                         userInfo: @{NSLocalizedDescriptionKey: text}];
}

@implementation TorrentHttpTransport
{
  NSString *_name;
  NSURL *_url;
  NSString *_authorization;
  NSString *_sessionId;
}

- (instancetype)initWithHost: (NSString *)host
                        port: (NSInteger)port
                    username: (NSString *)username
                    password: (NSString *)password
{
  self = [super init];
  if (self == nil)
    {
      return nil;
    }
  _name = [NSString stringWithFormat: @"%@:%ld", host, (long)port];
  _url = [NSURL URLWithString: [NSString stringWithFormat: @"http://%@/transmission/rpc", _name]];
  if (username.length > 0)
    {
      NSData *pair = [[NSString stringWithFormat: @"%@:%@", username, password ?: @""]
                       dataUsingEncoding: NSUTF8StringEncoding];
      _authorization = [@"Basic " stringByAppendingString: [pair base64EncodedStringWithOptions: 0]];
    }
  return _url != nil ? self : nil;
}

- (NSString *)remoteName
{
  return _name;
}

- (NSDictionary *)responseToRequest: (NSDictionary *)request error: (NSError **)error
{
  NSData *body = [NSJSONSerialization dataWithJSONObject: request options: 0 error: error];
  if (body == nil)
    {
      return nil;
    }

  /* The daemon rejects the first request with 409 and names the session id
   * to send back, against cross-site request forgery. */
  for (int attempt = 0; attempt < 2; attempt++)
    {
      NSMutableURLRequest *post = [NSMutableURLRequest requestWithURL: _url];
      [post setHTTPMethod: @"POST"];
      [post setHTTPBody: body];
      [post setTimeoutInterval: 20];
      [post setValue: @"application/json" forHTTPHeaderField: @"Content-Type"];
      @synchronized (self)
        {
          if (_sessionId != nil)
            {
              [post setValue: _sessionId forHTTPHeaderField: kSessionHeader];
            }
        }
      if (_authorization != nil)
        {
          [post setValue: _authorization forHTTPHeaderField: @"Authorization"];
        }

      NSHTTPURLResponse *response = nil;
      NSData *data = [NSURLConnection sendSynchronousRequest: post
                                           returningResponse: &response
                                                       error: error];
      if (data == nil)
        {
          return nil;
        }
      if (response.statusCode == 409)
        {
          @synchronized (self)
            {
              _sessionId = [response.allHeaderFields[kSessionHeader] copy];
            }
          continue;
        }
      if (response.statusCode != 200)
        {
          if (error != NULL)
            {
              NSString *text = response.statusCode == 401
                ? @"The server did not accept the username or password."
                : [NSString stringWithFormat: @"The server answered with status %ld.", (long)response.statusCode];
              *error = HttpError(text);
            }
          return nil;
        }
      return [NSJSONSerialization JSONObjectWithData: data options: 0 error: error];
    }
  if (error != NULL)
    {
      *error = HttpError(@"The server rejected the session id twice.");
    }
  return nil;
}

- (void)shutdown
{
}

@end
