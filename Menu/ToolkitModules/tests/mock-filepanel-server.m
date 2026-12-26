/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Stand-in for the file panel service of Workspace: registers the server name
 * ($GAD_FILEPANEL_SERVER_NAME), prints every request, waits MOCK_PANEL_DELAY
 * seconds (default 0.5) as a user would, and answers with the paths in
 * MOCK_PANEL_PATHS (separated by ':'), or Cancel when there are none.
 * MOCK_PANEL_FILTER is the index of the filter it reports as chosen.  A
 * cancelFilePanel: ends the wait at once and is printed.  With
 * MOCK_PANEL_RECORD set, the last request is also written there as a property
 * list, and the id of a cancelled one to that path with ".cancel" added. */

#import <Foundation/Foundation.h>

#import "../core/filepanel.h"

@interface MockPanels : NSObject <GWFilePanelServer>
{
  NSMutableSet *cancelled;
}
@end

@implementation MockPanels

- (id)init
{
  if ((self = [super init]) != nil)
    {
      cancelled = [NSMutableSet new];
    }
  return self;
}

- (bycopy NSDictionary *)runFilePanel:(bycopy NSDictionary *)request
{
  NSDictionary *env = [[NSProcessInfo processInfo] environment];
  NSString *requestID = [request objectForKey:@"RequestID"];
  printf("REQUEST %s\n", [[request description] UTF8String]);
  fflush(stdout);
  if (env[@"MOCK_PANEL_RECORD"])
    {
      [request writeToFile:env[@"MOCK_PANEL_RECORD"] atomically:YES];
    }
  double delay = env[@"MOCK_PANEL_DELAY"] ? [env[@"MOCK_PANEL_DELAY"] doubleValue] : 0.5;
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:delay];
  /* Runs the loop meanwhile, so a cancel of the program gets through. */
  while ([end timeIntervalSinceNow] > 0 && ![cancelled containsObject:requestID])
    {
      [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                               beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    }
  NSString *paths = env[@"MOCK_PANEL_PATHS"];
  if ([cancelled containsObject:requestID] || [paths length] == 0)
    {
      printf("ANSWER Cancel\n");
      fflush(stdout);
      return @{ @"Result" : @"Cancel" };
    }
  NSMutableDictionary *answer = [NSMutableDictionary dictionary];
  answer[@"Result"] = @"OK";
  answer[@"Paths"] = [paths componentsSeparatedByString:@":"];
  if (env[@"MOCK_PANEL_FILTER"])
    {
      answer[@"CurrentFilter"] = @([env[@"MOCK_PANEL_FILTER"] intValue]);
    }
  printf("ANSWER %s\n", [[answer description] UTF8String]);
  fflush(stdout);
  return answer;
}

- (oneway void)cancelFilePanel:(bycopy NSString *)requestID
{
  printf("CANCEL %s\n", [requestID UTF8String]);
  fflush(stdout);
  [cancelled addObject:requestID];
  NSString *record = [[[NSProcessInfo processInfo] environment] objectForKey:@"MOCK_PANEL_RECORD"];
  if (record)
    {
      [requestID writeToFile:[record stringByAppendingString:@".cancel"]
                  atomically:YES
                    encoding:NSUTF8StringEncoding
                       error:NULL];
    }
}

@end

int main(void)
{
  @autoreleasepool
    {
      NSString *name = [[[NSProcessInfo processInfo] environment]
        objectForKey:GWFilePanelServerNameVariable];
      NSConnection *connection = [NSConnection defaultConnection];
      [connection setRootObject:[MockPanels new]];
      if (![connection registerName:name ?: GWFilePanelServerName])
        {
          fprintf(stderr, "mock-filepanel-server: cannot register %s\n", [name UTF8String]);
          return 1;
        }
      printf("READY\n");
      fflush(stdout);
      [[NSRunLoop currentRunLoop] run];
    }
  return 0;
}
