/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MailAlert.h"
#import "MailAccount.h"
#import "MailSession.h"

NSString *const MailUserChecksMail = @"MailUserChecksMail";

void
MailShowAlert(NSString *message, NSString *information)
{
	NSAlert *alert = [[[NSAlert alloc] init] autorelease];
	[alert setMessageText: message];
	[alert setInformativeText: information ? information : @""];
	[alert addButtonWithTitle: NSLocalizedString(@"OK", nil)];
	[alert runModal];
}

@implementation MailErrorAlerts

- (id) init
{
	if ((self = [super init]) != nil) {
		told = [[NSMutableDictionary alloc] init];
		NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
		[nc addObserver: self selector: @selector(statusChanged:) name: MailStatusChanged object: nil];
		[nc addObserver: self selector: @selector(userChecksMail:) name: MailUserChecksMail object: nil];
	}
	return self;
}

- (void) dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver: self];
	[NSObject cancelPreviousPerformRequestsWithTarget: self];
	[sessions release];
	[told release];
	[super dealloc];
}

- (void) setSessions: (NSArray *)s
{
	ASSIGN(sessions, s);
}

- (void) userChecksMail: (NSNotification *)n
{
	[told removeAllObjects];
}

/* The alert waits for the event loop: the status may change in the middle of something, and the accounts that fail
 * together, as without a network, then share one alert. Nothing is told while another modal window is open, since the
 * loop runs this only outside of one. */
- (void) statusChanged: (NSNotification *)n
{
	MailSession *s;
	for (s in sessions) {
		NSString *email = [[s account] email], *error = [s lastError];
		if (email == nil || [s isBusy]) {
			continue;
		}
		if (error == nil) {
			[told removeObjectForKey: email];
		} else if (!scheduled && ![error isEqualToString: [told objectForKey: email]]) {
			scheduled = YES;
			[self performSelector: @selector(tell) withObject: nil afterDelay: 0];
		}
	}
}

- (void) tell
{
	NSMutableArray *emails = [NSMutableArray array], *errors = [NSMutableArray array];
	MailSession *s;
	for (s in sessions) {
		NSString *email = [[s account] email], *error = [s lastError];
		if (email != nil && ![s isBusy] && error != nil && ![error isEqualToString: [told objectForKey: email]]) {
			[told setObject: error forKey: email];
			[emails addObject: email];
			[errors addObject: error];
		}
	}
	if ([emails count] == 1) {
		MailShowAlert([NSString stringWithFormat: NSLocalizedString(@"There is a problem with the account %@.", nil),
		    [emails objectAtIndex: 0]], [errors objectAtIndex: 0]);
	} else if ([emails count] > 1) {
		NSMutableArray *lines = [NSMutableArray array];
		NSUInteger i;
		for (i = 0; i < [emails count]; i++) {
			[lines addObject: [NSString stringWithFormat: @"%@: %@", [emails objectAtIndex: i], [errors objectAtIndex: i]]];
		}
		MailShowAlert(NSLocalizedString(@"There are problems with some accounts.", nil), [lines componentsJoinedByString: @"\n"]);
	}
	/* only now, so that an error while the alert was open is looked at again below */
	scheduled = NO;
	if ([emails count] > 0) {
		[self statusChanged: nil];
	}
}

@end
