/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_MailAlert.m - an account's error brings up an alert, once and not at
 * every check for mail. The sessions are stand-ins; no server is needed. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MailAlert.h"
#import "MailSession.h"

NSString *const MailStatusChanged = @"MailStatusChanged";

@interface FakeSession : NSObject
@property (nonatomic, copy) NSString *email, *lastError;
@property (nonatomic) BOOL isBusy;
@end

@implementation FakeSession
@synthesize email, lastError, isBusy;

- (void) dealloc
{
	[email release];
	[lastError release];
	[super dealloc];
}

- (id) account
{
	return self;
}
@end

/* Dismisses the alerts and keeps what they said. */
@interface Reader : NSObject
{
	NSMutableArray *alerts;
}
- (NSArray *) alertsAfterStatusOf: (id)session;
@end

@implementation Reader
static void
collect_text(NSView *view, NSMutableArray *texts)
{
	NSView *v;
	if ([view isKindOfClass: [NSTextField class]] && [[(NSTextField *)view stringValue] length] > 0) {
		[texts addObject: [(NSTextField *)view stringValue]];
	} else if ([view isKindOfClass: [NSTextView class]]) {
		[texts addObject: [[[(NSTextView *)view string] copy] autorelease]];
	}
	for (v in [view subviews]) {
		collect_text(v, texts);
	}
}

- (void) look: (NSTimer *)t
{
	if ([NSApp modalWindow] != nil) {
		NSMutableArray *texts = [NSMutableArray array];
		collect_text([[NSApp modalWindow] contentView], texts);
		[alerts addObject: [texts componentsJoinedByString: @"|"]];
		[NSApp stopModal];
		/* the modal session looks whether it was stopped only when an event arrives */
		[NSApp postEvent: [NSEvent otherEventWithType: NSApplicationDefined location: NSZeroPoint modifierFlags: 0
		    timestamp: 0 windowNumber: 0 context: nil subtype: 0 data1: 0 data2: 0] atStart: NO];
	}
}

- (NSArray *) alertsAfterStatusOf: (id)session
{
	alerts = [NSMutableArray array];
	NSTimer *t = [NSTimer timerWithTimeInterval: 0.1 target: self selector: @selector(look:) userInfo: nil repeats: YES];
	[[NSRunLoop currentRunLoop] addTimer: t forMode: NSModalPanelRunLoopMode];
	[[NSNotificationCenter defaultCenter] postNotificationName: MailStatusChanged object: session];
	[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
	[t invalidate];
	return alerts;
}
@end

static BOOL
says(NSArray *alerts, NSString *text)
{
	return [alerts count] == 1 && [[alerts objectAtIndex: 0] rangeOfString: text].location != NSNotFound;
}

int
main(void)
{
	NSAutoreleasePool *pool = [NSAutoreleasePool new];
	[NSApplication sharedApplication];
	FakeSession *a = [[FakeSession new] autorelease], *b = [[FakeSession new] autorelease];
	[a setEmail: @"a@example.org"];
	[b setEmail: @"b@example.org"];
	MailErrorAlerts *errors = [[MailErrorAlerts new] autorelease];
	[errors setSessions: [NSArray arrayWithObjects: a, b, nil]];
	Reader *reader = [[Reader new] autorelease];

	START_SET("one account fails")
	PASS([[reader alertsAfterStatusOf: a] count] == 0, "no alert while all is well");
	[a setLastError: @"The server refused the password."];
	NSArray *alerts = [reader alertsAfterStatusOf: a];
	PASS(says(alerts, @"a@example.org") && says(alerts, @"The server refused the password."),
	    "an alert says which account and what went wrong");
	PASS([[reader alertsAfterStatusOf: a] count] == 0, "the same error at the next check is not told again");
	[a setLastError: @"The connection timed out."];
	PASS(says([reader alertsAfterStatusOf: a], @"The connection timed out."), "another error is");
	END_SET("one account fails")

	START_SET("an error comes back")
	[a setIsBusy: YES];
	[a setLastError: nil];
	[reader alertsAfterStatusOf: a];
	[a setIsBusy: NO];
	PASS([[reader alertsAfterStatusOf: a] count] == 0, "no alert when the account works again");
	[a setLastError: @"The connection timed out."];
	PASS(says([reader alertsAfterStatusOf: a], @"The connection timed out."), "it is told after the account had worked");
	[[NSNotificationCenter defaultCenter] postNotificationName: MailUserChecksMail object: nil];
	PASS(says([reader alertsAfterStatusOf: a], @"The connection timed out."), "and when the user asked for new mail");
	END_SET("an error comes back")

	START_SET("several accounts fail together")
	[a setLastError: @"No route to host."];
	[b setLastError: @"Network is unreachable."];
	NSArray *alerts = [reader alertsAfterStatusOf: b];
	PASS(says(alerts, @"a@example.org: No route to host.") && says(alerts, @"b@example.org: Network is unreachable."),
	    "one alert names them all");
	END_SET("several accounts fail together")

	[pool release];
	return 0;
}
