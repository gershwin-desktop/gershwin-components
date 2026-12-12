/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * MailAddressPanel: Window > Address Panel. The desktop's address book, its
 * groups and people with their addresses; To, Cc and Bcc add the people (or
 * every member of a group) to the message being written, New Message (or a
 * double-click) writes to them.
 */
#import <AppKit/AppKit.h>

@class ABPeoplePickerView;

@interface MailAddressPanel : NSObject <NSWindowDelegate>
{
	NSPanel *panel;
	NSArray *sessions;
	ABPeoplePickerView *picker;
	NSArray *addButtons;	/* To, Cc, Bcc: into the frontmost message being written */
	NSButton *writeButton;
}
- (void) setSessions: (NSArray *)s;
- (void) show;
@end
