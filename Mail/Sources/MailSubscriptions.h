/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * MailSubscriptions: Mailbox > Subscriptions. Every mailbox an account has
 * on the server, with a check box for each one subscribed to, and whether
 * the sidebar shows only those. Checking a box subscribes on the server,
 * so other mail programs see the same choice.
 */
#import <AppKit/AppKit.h>

@interface MailSubscriptions : NSObject <NSWindowDelegate>
{
	NSPanel *panel;
	NSArray *sessions;
	NSPopUpButton *accountPopup;
	NSTableView *table;
	NSButton *onlySubscribed;
	NSArray *rows;		/* the server's mailboxes of the chosen account, the Inbox left out */
}
- (void) setSessions: (NSArray *)s;
/* shown for the account at index (the one being looked at) */
- (void) showAccount: (NSUInteger)index;
@end
