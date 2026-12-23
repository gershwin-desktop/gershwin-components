/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The WLAN extra's menu commands: turning the radio on or off and leaving
   a network run nmcli or a helper through sudo, which can take seconds, so
   they must not run on the main thread that draws the bar.  The backend is
   a stand-in that notes the thread it was called on.  And a cancelled
   password dialog is no failure to show an alert for.  Headless: the alerts
   are counted, not made. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WLANExtra.h"
#import "NetworkBackend.h"
#import <AppKit/NSAlert.h>
#import <objc/runtime.h>

/* The menu items' actions. */
@interface WLANExtra (MenuActions)
- (void) turnWLANOn: (id)sender;
- (void) turnWLANOff: (id)sender;
- (void) disconnectNetwork: (id)sender;
- (void) tick;
@end

static NSMutableArray *commands = nil;
static NSUInteger commandsOnMainThread = 0;
static NSUInteger refreshesAfterCommands = 0;

/* The joined network and what the portal probe answers about it. */
static WLAN *joined = nil;
static NSString *portalURL = nil;
static BOOL portalFound = NO;
static NSUInteger probes = 0;
static NSMutableArray *openedURLs = nil;

/* The extra's way to the menu bar, noting what it asks to be opened. */
@interface FakeContext : NSObject
@end
@implementation FakeContext
- (void) invalidatePresentation
{
}
- (void) invalidateWidth
{
}
- (void) openURLInBrowser: (NSURL *)url
{
  [openedURLs addObject: [url absoluteString]];
}
@end

static void Note(NSString *command)
{
  @synchronized (commands)
    {
      [commands addObject: command];
      if ([NSThread isMainThread])
        {
          commandsOnMainThread++;
        }
    }
}

static NSUInteger CommandCount(void)
{
  @synchronized (commands)
    {
      return [commands count];
    }
}

/* WLANExtra takes the NextBSD backend when the system is one; the stand-in
   says it is and answers like a radio without networks. */
@interface NextBSDNetworkBackend : NSObject
@end

@implementation NextBSDNetworkBackend
+ (BOOL) isSupportedSystem
{
  return YES;
}
- (void) setDelegate: (id)delegate
{
}
- (BOOL) isAvailable
{
  return YES;
}
- (BOOL) isWLANEnabled
{
  @synchronized (commands)
    {
      if ([commands count] > 0)
        {
          refreshesAfterCommands++;
        }
    }
  return YES;
}
- (NSArray *) scanForWLANs
{
  return [NSArray array];
}
- (id) connectedWLAN
{
  return joined;
}
- (BOOL) setWLANEnabled: (BOOL)enabled
{
  /* nmcli and sudo take their time. */
  [NSThread sleepForTimeInterval: 0.2];
  Note(enabled ? @"on" : @"off");
  return YES;
}
- (BOOL) disconnectFromWLAN
{
  [NSThread sleepForTimeInterval: 0.2];
  Note(@"disconnect");
  return YES;
}
@end

/* Referred to by WLANExtra.m; not reached with the backend above. */
@interface NMBackend : NSObject
@end
@implementation NMBackend
@end
@interface BSDBackend : NSObject
@end
@implementation BSDBackend
@end
@interface CaptivePortalDetector : NSObject
@end
@implementation CaptivePortalDetector
+ (void) checkForCaptivePortalWithCompletion:
  (void (^)(BOOL, NSString *))completion
{
  probes++;
  completion(portalFound, portalURL);
}
+ (void) checkForCaptivePortalForceWithCompletion:
  (void (^)(BOOL, NSString *))completion
{
  [self checkForCaptivePortalWithCompletion: completion];
}
@end
@interface NetworkAccessPointPanel : NSObject
@end
@implementation NetworkAccessPointPanel
@end
@interface NetworkAccessPointSettings : NSObject
@end
@implementation NetworkAccessPointSettings
@end

/* Stands in for -[NSAlert init]: counts the alert and makes none, so no
   window and no modal loop are needed. */
static NSUInteger alertsMade = 0;

static id CountAlert(id alert, SEL selector)
{
  alertsMade++;
  [alert release];
  return nil;
}

static void RunMainUntil(NSUInteger count, NSTimeInterval timeout)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: timeout];
  while (CommandCount() < count && [end timeIntervalSinceNow] > 0)
    {
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                               beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
    }
}

static void RunMainFor(NSTimeInterval interval);

/* The bar ticks every extra; every fifth tick reads the WLAN state. */
static void Refresh(WLANExtra *extra)
{
  int i;

  for (i = 0; i < 5; i++)
    {
      [(id)extra tick];
    }
  RunMainFor(0.3);
}

static void RunMainFor(NSTimeInterval interval)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: interval];
  while ([end timeIntervalSinceNow] > 0)
    {
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                               beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
    }
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  commands = [NSMutableArray new];
  WLANExtra *extra = [WLANExtra new];
  [extra menuExtraDidLoad];
  RunMainFor(0.3);

  START_SET("WLAN commands off the main thread")
  NSDate *start = [NSDate date];
  [extra turnWLANOff: nil];
  [extra turnWLANOn: nil];
  [extra disconnectNetwork: nil];
  PASS([[NSDate date] timeIntervalSinceDate: start] < 0.15,
       "the commands return at once, before the backend has finished");
  RunMainUntil(3, 5.0);
  PASS(CommandCount() == 3, "every command reaches the backend");
  PASS(commandsOnMainThread == 0, "none of them runs on the main thread");
  PASS([commands isEqual: (@[ @"off", @"on", @"disconnect" ])],
       "they run in the order they were chosen");
  RunMainFor(0.5);
  PASS(refreshesAfterCommands > 0, "the menu reads the state again afterwards");
  END_SET("WLAN commands off the main thread")

  START_SET("a cancelled password dialog")
  method_setImplementation(class_getInstanceMethod([NSAlert class], @selector(init)),
                           (IMP)CountAlert);
  NSError *cancelled = [NSError errorWithDomain: @"BSDBackendError" code: 3
    userInfo: [NSDictionary dictionaryWithObject: [NSNumber numberWithBool: YES]
                                          forKey: NetworkBackendCancelledKey]];
  [(id)extra networkBackend: nil didEncounterError: cancelled];
  RunMainFor(0.3);
  PASS(alertsMade == 0, "cancelling the password dialog shows no alert");
  NSError *failed = [NSError errorWithDomain: @"BSDBackendError" code: 1
    userInfo: [NSDictionary dictionaryWithObject: @"Failed to connect to 'Home'"
                                          forKey: NSLocalizedDescriptionKey]];
  [(id)extra networkBackend: nil didEncounterError: failed];
  RunMainFor(0.3);
  PASS(alertsMade == 1, "a connection that failed still shows one");
  END_SET("a cancelled password dialog")

  START_SET("a login page found while joined by itself")
  openedURLs = [NSMutableArray new];
  FakeContext *context = [FakeContext new];
  [extra setContext: (id)context];
  joined = [WLAN new];
  [joined setSsid: @"Cafe network"];
  portalFound = YES;
  Refresh(extra);
  PASS([openedURLs count] == 0, "a portal that names no page opens nothing");
  portalURL = @"http://portal.example.net/login";
  Refresh(extra);
  PASS([openedURLs isEqual: (@[ @"http://portal.example.net/login" ])],
       "a later refresh asks again and opens the page in the browser");
  Refresh(extra);
  PASS([openedURLs count] == 1, "the page is opened once per network");
  portalFound = NO;
  [joined setSsid: @"Home network"];
  Refresh(extra);
  NSUInteger before = probes;
  Refresh(extra);
  PASS(probes == before, "a network that reaches the Internet is not probed again");
  END_SET("a login page found while joined by itself")

  [extra menuExtraWillUnload];
  [extra release];
  [pool release];
  return 0;
}
