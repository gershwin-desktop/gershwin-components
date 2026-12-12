/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * MailActivityWindow: Window > Activity, what each account is doing right
 * now, laid out as the desktop's file operation progress window: one row
 * per account with the application's icon, a line saying what happens
 * ("Getting mail in Inbox"), a bar (filling while messages are counted in,
 * moving for other work) with a stop button after it, and a grey line under
 * it (the account and how far it got, when it last checked, or what went
 * wrong). It follows the accounts as they work.
 */
#import <AppKit/AppKit.h>

@interface MailActivityWindow : NSObject <NSWindowDelegate>
{
	NSPanel *panel;
	NSScrollView *scroll;
	NSView *list;
	NSArray *sessions;
	NSMutableArray *rows;	/* one dictionary of views per account */
}
- (void) setSessions: (NSArray *)s;
- (void) show;
@end
