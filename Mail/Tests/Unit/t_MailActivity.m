/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_MailActivity.m - the Activity window: a row for each account, what it
 * says while an account works, rests or has failed, and its stop button.
 * The sessions are stand-ins; no server is needed. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MailActivityWindow.h"
#import "MailSession.h"

NSString *const MailStatusChanged = @"MailStatusChanged";

@interface FakeSession : NSObject
@property (nonatomic, copy) NSString *email, *status, *progressWhat, *lastError;
@property (nonatomic, retain) NSDate *lastFinished;
@property (nonatomic) BOOL isBusy, wasStopped;
@property (nonatomic) NSUInteger progressDone, progressTotal, stops;
@end

@implementation FakeSession
@synthesize email, status, progressWhat, lastError, lastFinished, isBusy, wasStopped, progressDone, progressTotal, stops;

- (void) dealloc
{
	[email release];
	[status release];
	[progressWhat release];
	[lastError release];
	[lastFinished release];
	[super dealloc];
}

- (id) account
{
	return self;
}

- (void) stopWork
{
	stops++;
	wasStopped = YES;
}
@end

static FakeSession *
session(NSString *email)
{
	FakeSession *s = [[FakeSession new] autorelease];
	[s setEmail: email];
	return s;
}

static BWProgressPanel *
activity_panel(void)
{
	NSWindow *w;
	for (w in [NSApp windows]) {
		if ([w isKindOfClass: [BWProgressPanel class]]) {
			return (BWProgressPanel *)w;
		}
	}
	return nil;
}

int
main(void)
{
	NSAutoreleasePool *pool = [NSAutoreleasePool new];
	[NSApplication sharedApplication];
	MailActivityWindow *window = [[MailActivityWindow new] autorelease];
	BWProgressPanel *panel = activity_panel();

	START_SET("without accounts")
	[window show];
	PASS([panel isVisible] && [[panel title] isEqual: @"Activity"], "the shared progress window, titled Activity");
	PASS([[panel rows] count] == 1 && [[[panel row] title] isEqual: @"No accounts"] && [[[panel row] bar] isHidden],
	    "one row says that there are none");
	END_SET("without accounts")

	START_SET("a row for each account")
	FakeSession *counts = session(@"a@example.org"), *works = session(@"b@example.org"), *failed = session(@"c@example.org");
	[counts setIsBusy: YES];
	[counts setProgressWhat: @"Getting mail in Inbox"];
	[counts setProgressDone: 12];
	[counts setProgressTotal: 40];
	[works setIsBusy: YES];
	[works setStatus: @"Checking mail..."];
	[failed setLastError: @"The server refused the password."];
	[window setSessions: [NSArray arrayWithObjects: counts, works, failed, nil]];
	PASS([[panel rows] count] == 3, "three accounts have three rows");
	BWProgressRow *first = [[panel rows] objectAtIndex: 0], *second = [[panel rows] objectAtIndex: 1],
	    *third = [[panel rows] objectAtIndex: 2];
	PASS([[first title] isEqual: @"Getting mail in Inbox"] && [[first status] isEqual: @"a@example.org - 12 of 40 messages"] &&
	    ![first isIndeterminate] && [first maxValue] == 40 && [first doubleValue] == 12, "messages are counted");
	PASS([[second title] isEqual: @"Checking mail..."] && [[second status] isEqual: @"b@example.org"] &&
	    [second isIndeterminate], "other work has a bar that only moves");
	PASS([[third title] isEqual: @"c@example.org"] && [[third status] isEqual: @"The server refused the password."] &&
	    [[third bar] isHidden] && [[third stopButton] isHidden], "an account at rest has no bar, and says what went wrong");

	[[second stopButton] performClick: nil];
	PASS([works stops] == 1 && [counts stops] == 0, "a stop button stops its own account");
	[[NSNotificationCenter defaultCenter] postNotificationName: MailStatusChanged object: works];
	PASS(![second isStopEnabled] && [first isStopEnabled], "and cannot be pressed twice");
	[works setIsBusy: NO];
	[[NSNotificationCenter defaultCenter] postNotificationName: MailStatusChanged object: works];
	PASS([[second status] isEqual: @"Stopped"] && [[second bar] isHidden], "then the account rests");
	END_SET("a row for each account")

	START_SET("accounts that change while the window is away")
	[panel performClose: nil];
	[window setSessions: [NSArray arrayWithObject: session(@"d@example.org")]];
	[window show];
	PASS([[panel rows] count] == 1 && [[[panel row] title] isEqual: @"d@example.org"], "are there when it comes back");
	END_SET("accounts that change while the window is away")

	[pool release];
	return 0;
}
