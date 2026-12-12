/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* MailSmartMailboxPanel: Mailbox > New Smart Mailbox and Edit Smart Mailbox, a name and the conditions every
 * message in it meets (MailSmartQuery in MailUtil.h), one row each, added and taken away with + and -. */
#import <AppKit/AppKit.h>

/* runs the editor modally on *name and *query (either may be nil for a new one); YES with both set on OK */
BOOL MailEditSmartMailbox(NSString *title, NSString **name, NSString **query);
