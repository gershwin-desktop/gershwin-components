/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * MailActivityWindow: Window > Activity, what each account is doing right
 * now: its name, a moving bar while it works, and under it what it does
 * ("Checking Inbox…", "Sending…"), when it last finished, or what went wrong;
 * the round button at the end of the bar stops it.
 * It follows the accounts as they work.
 */
#import <AppKit/AppKit.h>

@interface MailActivityWindow : NSObject <NSWindowDelegate>
{
	NSPanel *panel;
	NSArray *sessions;
	NSMutableArray *rows;	/* one dictionary of views per account */
}
- (void) setSessions: (NSArray *)s;
- (void) show;
@end
