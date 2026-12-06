/* t_NotificationCenter.m - ObjectTesting coverage for the rules that decide
 * what the notification server shows: identifiers, replacing, room for only
 * so many at once, Do Not Disturb, expiry and the close reasons.  Headless.
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "NotificationCenter.h"

@interface Recorder : NSObject <GWNotificationCenterDelegate>
@property (nonatomic, strong) NSMutableArray *events;
@end

@implementation Recorder
- (instancetype)init
{
    self = [super init];
    _events = [NSMutableArray array];
    return self;
}
- (void)notificationCenter:(GWNotificationCenter *)c didShow:(GWNotification *)n
{
    [_events addObject:[NSString stringWithFormat:@"show %u", [n identifier]]];
}
- (void)notificationCenter:(GWNotificationCenter *)c didClose:(GWNotification *)n reason:(uint32_t)r
{
    [_events addObject:[NSString stringWithFormat:@"close %u %u", [n identifier], r]];
}
- (void)notificationCenter:(GWNotificationCenter *)c didInvokeAction:(NSString *)k forNotification:(GWNotification *)n
{
    [_events addObject:[NSString stringWithFormat:@"action %u %@", [n identifier], k]];
}
@end

static GWNotification *Make(GWNotificationCenter *c, uint32_t replaces, NSString *summary)
{
    GWNotification *n = [[GWNotification alloc] init];
    [n setIdentifier:[c allocateIdentifierReplacing:replaces]];
    [n setSummary:summary];
    [n setUrgency:GWNotificationUrgencyNormal];
    [n setTimeoutMs:-1];
    return n;
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];

    {
        GWNotificationCenter *c = [[GWNotificationCenter alloc] init];
        uint32_t a = [c allocateIdentifierReplacing:0];
        uint32_t b = [c allocateIdentifierReplacing:0];
        PASS(a != 0 && b != 0 && a != b, "fresh identifiers are non-zero and distinct");
        PASS([c allocateIdentifierReplacing:42] == 42, "a replaced identifier is kept");
    }

    {
        GWNotificationCenter *c = [[GWNotificationCenter alloc] init];
        Recorder *r = [[Recorder alloc] init];
        [c setDelegate:r];
        GWNotification *n = Make(c, 0, @"one");
        [c post:n];
        PASS_EQUAL([r events], (@[ [NSString stringWithFormat:@"show %u", [n identifier]] ]),
                   "a posted notification is shown");
        GWNotification *again = Make(c, [n identifier], @"one, changed");
        [c post:again];
        PASS([[c visible] count] == 1, "replacing keeps one visible entry");
        PASS_EQUAL([[[c visible] objectAtIndex:0] summary], @"one, changed", "the replacement wins");
        PASS([[c history] count] == 1, "replacing keeps one history entry");
    }

    {
        GWNotificationCenter *c = [[GWNotificationCenter alloc] init];
        Recorder *r = [[Recorder alloc] init];
        [c setDelegate:r];
        [c setMaxVisible:2];
        GWNotification *n1 = Make(c, 0, @"1");
        GWNotification *n2 = Make(c, 0, @"2");
        GWNotification *n3 = Make(c, 0, @"3");
        [c post:n1]; [c post:n2]; [c post:n3];
        PASS([[c visible] count] == 2, "only maxVisible are shown");
        [r.events removeAllObjects];
        PASS([c closeIdentifier:[n1 identifier] reason:GWNotificationClosedDismissed], "closing a visible one succeeds");
        PASS_EQUAL([r events], (@[ [NSString stringWithFormat:@"close %u 2", [n1 identifier]],
                                   [NSString stringWithFormat:@"show %u", [n3 identifier]] ]),
                   "the waiting one takes the freed place");
        PASS(![c closeIdentifier:9999 reason:GWNotificationClosedByCall], "closing an unknown identifier fails");
    }

    {
        GWNotificationCenter *c = [[GWNotificationCenter alloc] init];
        Recorder *r = [[Recorder alloc] init];
        [c setDelegate:r];
        [c setDoNotDisturb:YES];
        GWNotification *n = Make(c, 0, @"quiet");
        [c post:n];
        PASS([[c visible] count] == 0, "Do Not Disturb shows nothing");
        PASS([[c history] count] == 1, "but keeps it in the history");
        PASS_EQUAL([r events], (@[ [NSString stringWithFormat:@"close %u 4", [n identifier]] ]),
                   "and tells the client it is closed");
        GWNotification *crit = Make(c, 0, @"loud");
        [crit setUrgency:GWNotificationUrgencyCritical];
        [c post:crit];
        PASS([[c visible] count] == 1, "a critical one still shows");
    }

    {
        GWNotificationCenter *c = [[GWNotificationCenter alloc] init];
        Recorder *r = [[Recorder alloc] init];
        [c setDelegate:r];
        GWNotification *n = Make(c, 0, @"act");
        [n setActions:@[ @"default", @"Open" ]];
        [c post:n];
        PASS([n hasDefaultAction], "a default action is recognized");
        [r.events removeAllObjects];
        [c invokeAction:@"default" identifier:[n identifier]];
        PASS_EQUAL([r events], (@[ [NSString stringWithFormat:@"action %u default", [n identifier]],
                                   [NSString stringWithFormat:@"close %u 2", [n identifier]] ]),
                   "an action is delivered, then the notification is dismissed");
    }

    {
        GWNotificationCenter *c = [[GWNotificationCenter alloc] init];
        [c setHistoryLimit:3];
        for (int i = 0; i < 5; i++) {
            [c post:Make(c, 0, [NSString stringWithFormat:@"%d", i])];
        }
        PASS([[c history] count] == 3, "history keeps only historyLimit entries");
        PASS_EQUAL([[[c history] objectAtIndex:0] summary], @"4", "newest first");
        [c clearHistory];
        PASS([[c history] count] == 0, "history can be cleared");
    }

    {
        GWNotification *n = [[GWNotification alloc] init];
        [n setUrgency:GWNotificationUrgencyNormal];
        [n setTimeoutMs:-1];
        PASS([GWNotificationCenter expiryIntervalForNotification:n] == 5.0, "default timeout is 5 s");
        [n setTimeoutMs:2500];
        PASS([GWNotificationCenter expiryIntervalForNotification:n] == 2.5, "a client timeout is honored");
        [n setTimeoutMs:0];
        PASS([GWNotificationCenter expiryIntervalForNotification:n] == 0, "0 never expires");
        [n setTimeoutMs:3000];
        [n setUrgency:GWNotificationUrgencyCritical];
        PASS([GWNotificationCenter expiryIntervalForNotification:n] == 0, "a critical one never expires");
    }

    {
        GWNotificationCenter *c = [[GWNotificationCenter alloc] init];
        GWNotification *n = [[GWNotification alloc] init];
        [n setUrgency:GWNotificationUrgencyNormal];
        [n setTimeoutMs:3000];
        PASS(![c hidesAutomatically], "notifications stay until clicked by default");
        PASS([c expiryIntervalForNotification:n] == 0, "so none expires on its own");
        [n setTimeoutMs:-1];
        PASS([c expiryIntervalForNotification:n] == 0, "not even with the default timeout");
        [c setHidesAutomatically:YES];
        PASS([c expiryIntervalForNotification:n] == 5.0, "hiding automatically brings the default timeout back");
        [n setTimeoutMs:2500];
        PASS([c expiryIntervalForNotification:n] == 2.5, "and a sender's own timeout");
        [n setUrgency:GWNotificationUrgencyCritical];
        PASS([c expiryIntervalForNotification:n] == 0, "a critical one still stays");
    }

    [arp release];
    return 0;
}
