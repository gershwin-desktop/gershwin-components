/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * MailMessageWindow: one message in a window of its own (Message > Open
 * Message, or a double click in the list), with a toolbar to delete it, mark
 * it as junk, answer it, pass it on and print it.  What it does to the message
 * it asks the viewer to do, so a move can be undone there like one from the
 * list; the window closes once the message has gone.
 */
#import <AppKit/AppKit.h>

@class MailWindow, MailMessageInfo, MailParsedMessage, MailMessageView;

@interface MailMessageWindow : NSObject <NSWindowDelegate, NSToolbarDelegate>
{
	MailWindow *viewer;	/* not retained: it outlives every window it opens */
	MailMessageInfo *message;
	MailParsedMessage *parsed;
	NSWindow *window;
	MailMessageView *messageView;
	NSMutableDictionary *buttons;	/* toolbar identifier -> its control */
}
/* a window showing m, placed a little below and right of near */
+ (MailMessageWindow *) openMessage: (MailMessageInfo *)m parsed: (MailParsedMessage *)p viewer: (MailWindow *)v
    near: (NSRect)near;
/* the message window in front, if the key window is one */
+ (MailMessageWindow *) keyMessageWindow;

- (BOOL) validateAction: (SEL)a;
- (NSString *) mailboxSpecial;	/* the special use of the mailbox the message is in ("junk", ...), or nil */
- (void) reply: (id)sender;
- (void) replyAll: (id)sender;
- (void) forward: (id)sender;
- (void) forwardAsAttachment: (id)sender;
- (void) redirect: (id)sender;
- (void) deleteMessages: (id)sender;
- (void) markJunk: (id)sender;
- (void) archive: (id)sender;
- (void) printMessage: (id)sender;
- (void) saveMessageAs: (id)sender;
- (void) saveAttachments: (id)sender;
@end
