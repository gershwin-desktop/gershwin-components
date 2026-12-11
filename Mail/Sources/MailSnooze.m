/* MailSnooze: snoozed messages and follow-up reminders (see MailSnooze.h). */
#import "MailSnooze.h"
#import "MailSession.h"
#import "MailStore.h"
#import "MailUtil.h"

NSString *const MailLaterChanged = @"MailLaterChanged";

static NSString *
later_path(void)
{
	return [MailSupportDirectory() stringByAppendingPathComponent: @"Later.plist"];
}

@implementation MailLater

+ (MailLater *) shared
{
	static MailLater *l;
	if (l == nil)
		l = [[MailLater alloc] init];
	return l;
}

- (id) init
{
	if ((self = [super init]) == nil)
		return nil;
	NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile: later_path()];
	snoozed = [[NSMutableArray alloc] initWithArray: [d objectForKey: @"Snoozed"] ? [d objectForKey: @"Snoozed"] : [NSArray array]];
	followUps = [[NSMutableArray alloc] initWithArray: [d objectForKey: @"FollowUps"] ? [d objectForKey: @"FollowUps"] : [NSArray array]];
	/* a reply to a reminded message arrives with new mail: look then, not on a clock */
	[[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(messagesChanged:) name: MailMessagesChanged object: nil];
	dueSeen = [self countDue];
	[self reschedule];
	return self;
}

- (void) setSessionLookup: (id (^)(NSString *))lookup
{
	[sessionFor release];
	sessionFor = [lookup copy];
	[self check];
}

- (void) save
{
	[[NSDictionary dictionaryWithObjectsAndKeys: snoozed, @"Snoozed", followUps, @"FollowUps", nil] writeToFile: later_path() atomically: YES];
	dueSeen = [self countDue];
	[[NSNotificationCenter defaultCenter] postNotificationName: MailLaterChanged object: self];
	[self reschedule];
}

- (NSUInteger) countDue
{
	NSUInteger n = 0;
	NSEnumerator *e = [followUps objectEnumerator];
	NSDictionary *d;
	while ((d = [e nextObject]) != nil)
		if ([[d objectForKey: @"Due"] timeIntervalSinceNow] <= 0)
			n++;
	return n;
}

/* One timer, for the next snooze to end or reminder to come due, instead of one a minute; none with nothing waiting.
 * Never more than 15 minutes ahead, in case the clock jumps (a board without a battery-backed clock has none until the network sets it). */
- (void) reschedule
{
	NSTimeInterval wait = -1;
	NSEnumerator *e = [snoozed objectEnumerator];
	NSDictionary *d;
	while ((d = [e nextObject]) != nil) {
		NSTimeInterval in = MAX([[d objectForKey: @"Until"] timeIntervalSinceNow], 30.0);	/* overdue: its session was not there */
		if (wait < 0 || in < wait)
			wait = in;
	}
	e = [followUps objectEnumerator];
	while ((d = [e nextObject]) != nil) {
		NSTimeInterval in = [[d objectForKey: @"Due"] timeIntervalSinceNow];
		if (in > 0 && (wait < 0 || in < wait))
			wait = in;
	}
	[timer invalidate];
	[timer autorelease];	/* it may be the one firing */
	timer = nil;
	if (wait < 0)
		return;
	timer = [[NSTimer alloc] initWithFireDate: [NSDate dateWithTimeIntervalSinceNow: MIN(wait + 1, 900.0)] interval: 0
	    target: self selector: @selector(timerFired:) userInfo: nil repeats: NO];
	[[NSRunLoop currentRunLoop] addTimer: timer forMode: NSDefaultRunLoopMode];
}

- (void) messagesChanged: (NSNotification *)n
{
	if ([followUps count])
		[self check];
}

/* ---- snooze ---- */

- (void) snooze: (NSArray *)msgs of: (MailSession *)s until: (NSDate *)when
{
	NSEnumerator *e = [msgs objectEnumerator];
	MailMessageInfo *m;
	NSMutableArray *movable = [NSMutableArray array];
	while ((m = [e nextObject]) != nil) {
		MailMailbox *from = [[MailStore sharedStore] mailboxWithID: [m mbid]];
		if ([m messageId] == nil || from == nil)
			continue;	/* without a Message-ID it could not be found again */
		[snoozed addObject: [NSDictionary dictionaryWithObjectsAndKeys: [[s account] identifier], @"Account",
		    [m messageId], @"MessageId", when, @"Until", [from name], @"From", [m subject] ? [m subject] : @"", @"Subject", nil]];
		[movable addObject: m];
	}
	[self save];
	[s moveMessages: movable toNamedMailbox: @"Snoozed"];
}

- (NSArray *) snoozed { return [NSArray arrayWithArray: snoozed]; }

- (void) wakeItem: (NSDictionary *)d
{
	MailSession *s = sessionFor ? sessionFor([d objectForKey: @"Account"]) : nil;
	if (s == nil)
		return;
	[s moveBackFromNamed: @"Snoozed" messageIDs: [NSArray arrayWithObject: [d objectForKey: @"MessageId"]]
	          toNamed: [d objectForKey: @"From"] markUnread: YES];
	[snoozed removeObject: d];
}

- (void) wake: (NSString *)messageId
{
	NSEnumerator *e = [[NSArray arrayWithArray: snoozed] objectEnumerator];
	NSDictionary *d;
	while ((d = [e nextObject]) != nil)
		if ([[d objectForKey: @"MessageId"] isEqualToString: messageId])
			[self wakeItem: d];
	[self save];
}

/* ---- follow-up ---- */

- (void) remindAbout: (NSString *)messageId account: (NSString *)ident subject: (NSString *)subject to: (NSString *)to
               after: (NSTimeInterval)seconds
{
	if (messageId == nil)
		return;
	[followUps addObject: [NSDictionary dictionaryWithObjectsAndKeys: ident, @"Account", messageId, @"MessageId",
	    [NSDate dateWithTimeIntervalSinceNow: seconds], @"Due", subject ? subject : @"", @"Subject", to ? to : @"", @"To", nil]];
	[self save];
}

- (NSArray *) dueFollowUps
{
	NSMutableArray *r = [NSMutableArray array];
	NSEnumerator *e = [followUps objectEnumerator];
	NSDictionary *d;
	while ((d = [e nextObject]) != nil)
		if ([[d objectForKey: @"Due"] timeIntervalSinceNow] <= 0 &&
		    ![[MailStore sharedStore] hasReplyTo: [d objectForKey: @"MessageId"]])
			[r addObject: [d objectForKey: @"MessageId"]];
	return r;
}

- (void) stopReminding: (NSString *)messageId
{
	NSEnumerator *e = [[NSArray arrayWithArray: followUps] objectEnumerator];
	NSDictionary *d;
	while ((d = [e nextObject]) != nil)
		if ([[d objectForKey: @"MessageId"] isEqualToString: messageId])
			[followUps removeObject: d];
	[self save];
}

- (void) check
{
	BOOL changed = NO;
	NSEnumerator *e = [[NSArray arrayWithArray: snoozed] objectEnumerator];
	NSDictionary *d;
	while ((d = [e nextObject]) != nil)
		if ([[d objectForKey: @"Until"] timeIntervalSinceNow] <= 0 && sessionFor && sessionFor([d objectForKey: @"Account"])) {
			[self wakeItem: d];
			changed = YES;
		}
	/* a reminder answered meanwhile is done */
	e = [[NSArray arrayWithArray: followUps] objectEnumerator];
	while ((d = [e nextObject]) != nil)
		if ([[MailStore sharedStore] hasReplyTo: [d objectForKey: @"MessageId"]]) {
			[followUps removeObject: d];
			changed = YES;
		}
	if (changed)
		[self save];
	else if ([self countDue] != dueSeen) {	/* a reminder's day came: Follow Up shows it */
		dueSeen = [self countDue];
		[[NSNotificationCenter defaultCenter] postNotificationName: MailLaterChanged object: self];
	}
}

- (void) timerFired: (NSTimer *)t
{
	[self check];
	[self reschedule];
}

- (NSDate *) nextWake { return [timer isValid] ? [timer fireDate] : nil; }

@end
