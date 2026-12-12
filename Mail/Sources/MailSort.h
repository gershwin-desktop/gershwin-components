/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* MailSort: the orders of the message list's columns. */
#import <Foundation/Foundation.h>
#import "MailStore.h"

/* the list's sort keys, the identifiers of its columns */
extern NSString *const MailSortStatus;		/* unread first */
extern NSString *const MailSortFlag;		/* flagged first */
extern NSString *const MailSortAttachment;	/* with attachments first */
extern NSString *const MailSortFrom;
extern NSString *const MailSortSubject;
extern NSString *const MailSortDate;
/* the columns View > Columns can add */
extern NSString *const MailSortTo;
extern NSString *const MailSortMailbox;	/* by the mailbox's name */
extern NSString *const MailSortSize;
extern NSString *const MailSortPriority;	/* high first, low last */

/* the subject as it sorts: without the Re: and Fwd: in front, any case */
NSString *MailSubjectForSorting(NSString *subject);

/* MSGS in the order of KEY; equal ones newest first, so a conversation's replies stay in their order */
NSArray *MailSortedMessages(NSArray *msgs, NSString *key, BOOL ascending);
