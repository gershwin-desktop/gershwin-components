/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* How Menu reaches the programs whose menus it shows: a port found by the
   worker thread stays usable, a program that hangs is waited for once, not at every
   click, and answers again when it goes on, and nothing is kept of one that
   ended.  The program is this tool itself, started a second time. */

#import <Foundation/Foundation.h>
#import <AppKit/NSMenuItem.h>
#import "Testing.h"
#import "GNUStepMenuActionHandler.h"
#import "GNUStepMenuIPC.h"
#import "GSTestPlainTheme.h"
#import "MenuDOWorker.h"

#include <signal.h>

static const unsigned long kWindow = 7;

/* Stands in for the importer, the only other class the handler uses. */
@interface GNUStepMenuImporter : NSObject
+ (NSString *)currentClientNameForWindow:(unsigned long)windowId;
@end

@implementation GNUStepMenuImporter
+ (NSString *)currentClientNameForWindow:(unsigned long)windowId
{
  return nil;
}
@end

@interface Client : NSObject
{
  int requests;
  int activations;
}
@end

@implementation Client

- (oneway void)activateMenuItemAtPath:(NSArray *)indexPath forWindow:(NSNumber *)windowId
{
  activations++;
}

- (oneway void)requestMenuUpdateForWindow:(NSNumber *)windowId
{
  requests++;
}

- (oneway void)requestApplicationMenuUpdate
{
}

- (oneway void)menuBarDidBeginTracking
{
}

- (bycopy id)refreshedMenuDataForWindow:(NSNumber *)windowId
{
  return nil;
}

/* What it was sent so far. */
- (bycopy id)validateMenuStateForWindow:(NSNumber *)windowId
{
  return [NSString stringWithFormat: @"requests %d activations %d", requests, activations];
}

@end

static int RunClient(NSString *name)
{
  NSConnection *connection = [NSConnection defaultConnection];
  [connection setRootObject: [[Client new] autorelease]];
  if (![connection registerName: name])
    {
      return 1;
    }
  [[NSRunLoop currentRunLoop] run];
  return 0;
}

/* What the client answers, or the name of the exception. */
static NSString *Answer(id proxy)
{
  @try
    {
      id answer = [(id<GSGNUstepMenuClient>)proxy validateMenuStateForWindow: @(kWindow)];
      return answer ? [NSString stringWithFormat: @"%@", answer] : nil;
    }
  @catch (NSException *e)
    {
      return [e name];
    }
}

static void RunFor(NSTimeInterval seconds)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
  while ([end timeIntervalSinceNow] > 0)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                               beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
      [pool drain];
    }
}

/* As the probes do it: the connection is made and used on the worker thread,
   and nothing there holds on to it.  A connection that was used takes its port
   with it. */
static BOOL FindClient(NSString *name)
{
  __block BOOL found = NO;
  int i;
  for (i = 0; i < 100 && !found; i++)
    {
      NSConditionLock *asked = [[NSConditionLock alloc] initWithCondition: 0];
      MenuDOWorkerPerform(^{
        NSConnection *connection = [NSConnection connectionWithRegisteredName: name host: nil];
        [GNUStepMenuActionHandler cacheConnection: connection forClient: name];
        found = [connection rootProxy] != nil;
        [asked lock];
        [asked unlockWithCondition: 1];
      });
      [asked lockWhenCondition: 1];
      [asked unlock];
      [asked release];
      if (!found)
        {
          [NSThread sleepForTimeInterval: 0.1];
        }
    }
  return found;
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  if (argc > 1)
    {
      return RunClient([NSString stringWithUTF8String: argv[1]]);
    }

  /* A menu item loads the theme. */
  GSTestUsePlainTheme();

  START_SET("a program Menu asks")
    NSString *name = [NSString stringWithFormat: @"io.github.gershwin-desktop.t_MenuClientReach.%d",
      [[NSProcessInfo processInfo] processIdentifier]];
    NSTask *task = [NSTask launchedTaskWithLaunchPath: [[NSBundle mainBundle] executablePath]
                                            arguments: [NSArray arrayWithObject: name]];
    pid_t pid = [task processIdentifier];

    PASS(FindClient(name), "the worker thread finds the program");
    RunFor(0.2);

    NSAutoreleasePool *inner = [NSAutoreleasePool new];
    PASS([GNUStepMenuActionHandler existingConnectionForClient: name] != nil,
         "its port stays usable");
    [inner drain];

    id proxy = [GNUStepMenuActionHandler proxyForClient: name waitingAtMost: 0.3];
    PASS_EQUAL(Answer(proxy), @"requests 0 activations 0", "the program answers");
    PASS([GNUStepMenuActionHandler proxyForClient: name waitingAtMost: 0.3] == proxy,
         "and is not asked for its proxy again");

    kill(pid, SIGSTOP);
    NSDate *start = [NSDate date];
    PASS_EQUAL(Answer(proxy), NSPortTimeoutException, "a hung program does not answer");
    PASS(-[start timeIntervalSinceNow] < 0.6, "which takes no longer than the limit");
    [GNUStepMenuActionHandler clientDidNotAnswer: name forWindow: kWindow];

    start = [NSDate date];
    PASS([GNUStepMenuActionHandler proxyForClient: name waitingAtMost: 0.3] == nil,
         "it is not asked again");
    NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle: @"Item" action: NULL keyEquivalent: @""] autorelease];
    [item setRepresentedObject: [NSDictionary dictionaryWithObjectsAndKeys: name, @"clientName",
      @(kWindow), @"windowId", [NSArray arrayWithObject: @0], @"indexPath", nil]];
    [GNUStepMenuActionHandler performMenuAction: item];
    PASS(-[start timeIntervalSinceNow] < 0.1, "and choosing an item does not wait for it");

    kill(pid, SIGCONT);
    RunFor(0.5);
    PASS([GNUStepMenuActionHandler proxyForClient: name waitingAtMost: 0.3] == nil,
         "it counts as hung until it says something");
    [GNUStepMenuActionHandler clientIsAlive: name];
    proxy = [GNUStepMenuActionHandler proxyForClient: name waitingAtMost: 0.3];
    PASS_EQUAL(Answer(proxy), @"requests 1 activations 1",
               "then it is asked again, and got the request for its menu and the item, once each");

    kill(pid, SIGKILL);
    [task waitUntilExit];
    RunFor(1.0);
    PASS([GNUStepMenuActionHandler proxyForClient: name waitingAtMost: 0.3] == nil,
         "no proxy of a program that ended is kept");
    PASS([GNUStepMenuActionHandler existingConnectionForClient: name] == nil, "nor its port");
  END_SET("a program Menu asks")

  [pool release];
  return 0;
}
