/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * MailConnectionDoctor: Window > Connection Doctor. It connects and signs in
 * to every account's incoming and outgoing server, one row per server, and
 * shows a light for each: green when the server took the account, red with
 * the reason when it did not, yellow while it is being checked.
 */
#import <AppKit/AppKit.h>

@interface MailConnectionDoctor : NSObject <NSWindowDelegate>
{
	NSPanel *panel;
	NSArray *sessions;
	NSMutableArray *rows;	/* one dictionary of views per server */
	NSTextField *summary;
	NSButton *again;
	unsigned generation;	/* a check's answers are dropped once another check started */
	NSUInteger pending;
}
- (void) setSessions: (NSArray *)s;
- (void) show;
- (void) checkAgain: (id)sender;
@end
