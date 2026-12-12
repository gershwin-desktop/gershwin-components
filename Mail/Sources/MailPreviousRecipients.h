/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * MailPreviousRecipients: Window > Previous Recipients. Everyone Mail sent
 * to, newest first, with the date last written to; a search narrows the
 * list, Remove From List takes people off it and out of completing an
 * address, and New Message (or a double-click) writes to the chosen people;
 * To, Cc and Bcc add them to the message being written.
 */
#import <AppKit/AppKit.h>

@interface MailPreviousRecipients : NSObject <NSWindowDelegate>
{
	NSPanel *panel;
	NSArray *sessions;
	NSArray *all;		/* {Name, Address, Date}, as the store gives them */
	NSArray *shown;		/* those the search leaves */
	NSTableView *table;
	NSSearchField *search;
	NSTextField *count;
	NSButton *removeButton, *writeButton;
	NSArray *addButtons;	/* To, Cc, Bcc: into the frontmost message being written */
}
- (void) setSessions: (NSArray *)s;
- (void) show;
@end
