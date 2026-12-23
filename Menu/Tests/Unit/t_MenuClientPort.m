/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The port of a menu client stays usable from one use of the menu bar to the
   next.  The client is this tool, started again as a second process. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "GNUStepMenuActionHandler.h"
#import "MenuDOWorker.h"

/* Only choosing an item needs the importer. */
@interface GNUStepMenuImporter : NSObject
@end

@implementation GNUStepMenuImporter
+ (NSString *) currentClientNameForWindow: (unsigned long)window
{
  return nil;
}
@end

@protocol Answering
- (int) answer;
@end

@interface Client : NSObject <Answering>
@end

@implementation Client
- (int) answer
{
  return 42;
}
@end

static int serve(NSString *name)
{
  NSConnection *connection = [NSConnection defaultConnection];
  [connection setRootObject: [[Client new] autorelease]];
  if (![connection registerName: name])
    {
      return 1;
    }
  [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 20]];
  return 0;
}

static int ask(NSString *name)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSConnection *connection = [GNUStepMenuActionHandler existingConnectionForClient: name];
  int answer = -1;
  if (connection != nil)
    {
      id proxy = [connection rootProxy];
      [proxy setProtocolForProxy: @protocol(Answering)];
      answer = [(id<Answering>)proxy answer];
    }
  [pool release];
  return answer;
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  if (argc > 1)
    {
      return serve([NSString stringWithUTF8String: argv[1]]);
    }

  START_SET("the port of a menu client")
    NSString *name = [NSString stringWithFormat: @"io.github.gershwin-desktop.test.%d", getpid()];
    NSTask *client = [NSTask launchedTaskWithLaunchPath: [NSString stringWithUTF8String: argv[0]]
                                              arguments: [NSArray arrayWithObject: name]];
    NSCondition *done = [NSCondition new];
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 10];
    __block BOOL found = NO;
    __block BOOL looked = NO;

    /* As when a toolkit module sends its menu: looked up, nothing said yet. */
    MenuDOWorkerPerform(^{
      while (!found && [limit timeIntervalSinceNow] > 0)
        {
          NSConnection *connection = [NSConnection connectionWithRegisteredName: name host: nil];
          found = connection != nil;
          [GNUStepMenuActionHandler cacheConnection: connection forClient: name];
          [NSThread sleepForTimeInterval: 0.1];
        }
      [done lock];
      looked = YES;
      [done signal];
      [done unlock];
    });
    [done lock];
    while (!looked)
      {
        [done wait];
      }
    [done unlock];

    PASS(found, "the client is found");
    PASS(ask(name) == 42, "it answers when the menu bar is used");
    PASS(ask(name) == 42, "and the next time");
    PASS(ask(name) == 42, "and the time after that");
    [client terminate];
    [client waitUntilExit];
    [done release];
  END_SET("the port of a menu client")

  [pool release];
  return 0;
}
