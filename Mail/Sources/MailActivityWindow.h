/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * MailActivityWindow: Window > Activity, what each account is doing right
 * now, in the progress window all applications share: one row
 * per account with the application's icon, a line saying what happens
 * ("Getting mail in Inbox"), a bar (filling while messages are counted in,
 * moving for other work) with a stop button after it, and a smaller line under
 * it (the account and how far it got, when it last checked, or what went
 * wrong). It follows the accounts as they work.
 */
#import <AppKit/AppKit.h>
#import "BWProgressPanel.h"

@interface MailActivityWindow : NSObject <BWProgressRowDelegate>
{
	BWProgressPanel *panel;	/* a row for each of the sessions */
	NSArray *sessions;
}
- (void) setSessions: (NSArray *)s;
- (void) show;
@end
