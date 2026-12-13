/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TDGistClient.h"

NSString * const TDGistClientErrorDomain = @"TDGistClientErrorDomain";

static NSError *
TDError(NSInteger code, NSString *message)
{
  return [NSError errorWithDomain: TDGistClientErrorDomain
                              code: code
                          userInfo: [NSDictionary dictionaryWithObject: message
                                                                 forKey: NSLocalizedDescriptionKey]];
}

@implementation TDGistClient

- (instancetype)initWithGistId: (NSString *)gistId
                          token: (NSString *)token
                      transport: (id <TDGistTransport>)transport
{
  self = [super init];
  if (self)
    {
      _gistId = [gistId copy];
      _token = [token copy];
      _transport = [transport retain];
    }
  return self;
}

- (void)dealloc
{
  [_gistId release];
  [_token release];
  [_transport release];
  [super dealloc];
}

- (NSMutableURLRequest *)requestForMethod: (NSString *)method
{
  NSString *urlString = [NSString stringWithFormat: @"https://api.github.com/gists/%@", _gistId];
  NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL: [NSURL URLWithString: urlString]];

  [request setHTTPMethod: method];
  [request setValue: @"application/vnd.github+json" forHTTPHeaderField: @"Accept"];
  [request setValue: [NSString stringWithFormat: @"token %@", _token] forHTTPHeaderField: @"Authorization"];
  [request setValue: @"Todo/1.0" forHTTPHeaderField: @"User-Agent"];
  [request setValue: @"2022-11-28" forHTTPHeaderField: @"X-GitHub-Api-Version"];
  [request setTimeoutInterval: 30.0];
  return request;
}

- (NSDictionary *)fetchGistWithError: (NSError **)error
{
  NSMutableURLRequest *request = [self requestForMethod: @"GET"];
  NSHTTPURLResponse *response = nil;
  NSError *connError = nil;
  NSData *data = [_transport sendSynchronousRequest: request
                                   returningResponse: &response
                                               error: &connError];
  id json;
  NSDictionary *rawFiles;
  NSMutableDictionary *files;
  NSString *updatedAt;

  if (data == nil)
    {
      if (error != NULL)
        {
          *error = (connError != nil) ? connError : TDError(-1, NSLocalizedString(@"No response fetching the gist", nil));
        }
      return nil;
    }

  if ([response statusCode] != 200)
    {
      if (error != NULL)
        {
          NSString *msg = [NSString stringWithFormat:
            NSLocalizedString(@"GitHub returned HTTP %ld fetching the gist", nil), (long)[response statusCode]];
          *error = TDError([response statusCode], msg);
        }
      return nil;
    }

  json = [NSJSONSerialization JSONObjectWithData: data options: 0 error: error];
  if (![json isKindOfClass: [NSDictionary class]])
    {
      if (error != NULL && *error == nil)
        {
          *error = TDError(-2, NSLocalizedString(@"Gist response was not a JSON object", nil));
        }
      return nil;
    }

  rawFiles = [(NSDictionary *)json objectForKey: @"files"];
  files = [NSMutableDictionary dictionary];
  for (NSString *filename in rawFiles)
    {
      NSDictionary *fileInfo = [rawFiles objectForKey: filename];
      NSString *content = [fileInfo objectForKey: @"content"];

      if (content != nil)
        {
          [files setObject: content forKey: filename];
        }
    }

  updatedAt = [(NSDictionary *)json objectForKey: @"updated_at"];
  return [NSDictionary dictionaryWithObjectsAndKeys:
            files, @"files",
            (updatedAt != nil ? updatedAt : @""), @"updated_at",
            nil];
}

- (BOOL)updateGistFiles: (NSDictionary *)filenameToContent
                   error: (NSError **)error
{
  NSMutableDictionary *filesPayload = [NSMutableDictionary dictionary];
  NSDictionary *payload;
  NSData *body;
  NSMutableURLRequest *request;
  NSHTTPURLResponse *response = nil;
  NSError *connError = nil;
  NSData *data;

  for (NSString *filename in filenameToContent)
    {
      NSDictionary *contentDict = [NSDictionary dictionaryWithObject: [filenameToContent objectForKey: filename]
                                                                forKey: @"content"];
      [filesPayload setObject: contentDict forKey: filename];
    }
  payload = [NSDictionary dictionaryWithObject: filesPayload forKey: @"files"];
  body = [NSJSONSerialization dataWithJSONObject: payload options: 0 error: error];
  if (body == nil)
    {
      return NO;
    }

  request = [self requestForMethod: @"PATCH"];
  [request setValue: @"application/json" forHTTPHeaderField: @"Content-Type"];
  [request setHTTPBody: body];

  data = [_transport sendSynchronousRequest: request
                          returningResponse: &response
                                      error: &connError];

  if (data == nil || [response statusCode] != 200)
    {
      if (error != NULL)
        {
          NSString *msg = [NSString stringWithFormat:
            NSLocalizedString(@"GitHub returned HTTP %ld updating the gist", nil), (long)[response statusCode]];
          *error = (connError != nil) ? connError : TDError([response statusCode], msg);
        }
      return NO;
    }

  return YES;
}

@end
