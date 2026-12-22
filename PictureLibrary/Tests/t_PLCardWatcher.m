/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PLCardWatcher.m - looking for cards on demand: what is run after a
 * look sees the cards as they are, a change announced before it, and a
 * look asked for while one runs looks again.  The cards come from a
 * stand-in finder.  Headless; runs the run loop. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PLCardWatcher.h"
#import "PLCameraCard.h"

static NSArray *found;
static NSUInteger announced;

@interface Listener : NSObject
@end

@implementation Listener
- (void)changed: (NSNotification *)n
{
  announced++;
}
@end

static PLCameraCard *card(NSString *name)
{
  NSString *point = [@"/media/kim" stringByAppendingPathComponent: name];
  return [[[PLCameraCard alloc] initWithMountPoint: point device: nil
                                              dcim: [point stringByAppendingPathComponent: @"DCIM"]] autorelease];
}

static void runUntil(BOOL *flag)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 5];
  while (!*flag && [limit timeIntervalSinceNow] > 0)
    {
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
    }
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  PLCardWatcher *watcher = [[PLCardWatcher new] autorelease];
  Listener *listener = [[Listener new] autorelease];
  [[NSNotificationCenter defaultCenter] addObserver: listener selector: @selector(changed:)
                                               name: PLCardsDidChangeNotification object: watcher];
  watcher.finder = ^NSArray *(void) {
    [NSThread sleepForTimeInterval: 0.1];
    @synchronized (listener)
      {
        return [[found copy] autorelease];
      }
  };

  START_SET("looking on demand")
    found = [@[card(@"EOS DIGITAL")] retain];
    __block BOOL done = NO;
    __block NSArray *seen = nil;
    __block NSUInteger announcedBefore = 0;
    [watcher lookNowThen: ^{
      done = YES;
      seen = [watcher.cards retain];
      announcedBefore = announced;
    }];
    PASS(!done, "nothing is said before the cards are looked at");
    runUntil(&done);
    PASS(done && [seen count] == 1, "what follows a look sees the card put in");
    PASS(announcedBefore == 1, "after the change was announced");

    /* The card is taken out while a look runs that began before */
    [watcher lookNow];
    @synchronized (listener)
      {
        [found release];
        found = [@[] retain];
      }
    done = NO;
    [watcher lookNowThen: ^{
      done = YES;
      [seen release];
      seen = [watcher.cards retain];
    }];
    runUntil(&done);
    PASS(done && [seen count] == 0, "a look asked for while one runs looks again, so a card taken out is gone");
    [seen release];
  END_SET("looking on demand")

  [arp release];
  return 0;
}
