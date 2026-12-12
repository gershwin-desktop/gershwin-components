/* MailViews: the pieces of the main window's three panes. */
#import <AppKit/AppKit.h>
#import "MailStore.h"
#import "MailMessage.h"

/* A table with a rounded selection; Delete/Backspace and Return go to its delegate's -tableDeleteKey: and
 * -tableReturnKey: when it has them. */
@interface MailTable : NSTableView
{
	BOOL sidebarStyle;
}
- (void) setSidebarStyle: (BOOL)s;
@end

/* what a MailTable asks its delegate, when the delegate answers it: the tint behind a row that is not selected */
@interface NSObject (MailTableDelegate)
- (NSColor *) tableView: (NSTableView *)t colorOfRow: (NSInteger)r;
@end

/* sidebar row: an account heading (NSString) or a mailbox (MailMailbox) */
@interface MailSidebarCell : NSCell
{
	id item;
	BOOL selected;
}
- (void) setItem: (id)i selected: (BOOL)s;
@end

/* message list row: unread dot, sender and date, subject, snippet */
@interface MailMessageCell : NSCell
{
	MailMessageInfo *msg;
	BOOL selected, child;
	int count;
}
- (void) setMessage: (MailMessageInfo *)m selected: (BOOL)s;
/* child: a message of an opened conversation, drawn indented; count > 1: a conversation's head, with its count */
- (void) setMessage: (MailMessageInfo *)m selected: (BOOL)s child: (BOOL)c count: (int)n;
@end

/* one column of a message row in the classic list (identifiers from MailSort.h): the unread dot or the replied
 * arrow, the flag, the paperclip, the sender (the recipients in Sent and Drafts), the subject (a conversation's with
 * its count), the date received */
@interface MailColumnCell : NSCell
{
	MailMessageInfo *msg;
	NSString *column;
	BOOL selected, child, recipients;
	int count;
}
- (void) setMessage: (MailMessageInfo *)m column: (NSString *)c selected: (BOOL)s child: (BOOL)ch count: (int)n
        recipients: (BOOL)r;
@end

/* the row height and font of the classic list */
/* Preferences > Fonts & Colors: the list's text (MailListFontSize, 12) and its row height, the message's text
 * (MailMessageFontSize, 13; MailFixedWidthText for a fixed-width face) */
NSFont *MailColumnFont(void);
CGFloat MailColumnRowHeight(void);
NSFont *MailMessageFont(void);

@interface MailAttachmentButton : NSButton
{
	MailAttachment *attachment;
}
- (void) setAttachment: (MailAttachment *)a;
@end

/* the right pane: the header block, the attachment strip and the body */
@interface MailMessageView : NSView
{
	NSView *header;
	NSView *attachBar;
	NSScrollView *scroll;
	NSTextView *text;
	NSTextField *empty;
	MailMessageInfo *msg;
	NSArray *attachments;
	NSButton *unsubButton;
	NSButton *saveAllButton;	/* on the header's Attachments line */
	NSView *junkBar;		/* under the header, for a message in Junk: Not Junk */
	MailParsedMessage *shown;	/* for Unsubscribe and Show Raw Source */
	NSArray *labelsShown;		/* Gmail's */
	int priorityShown;		/* the message's X-Priority or Importance, a line in the header when not normal */
	NSString *bccShown;		/* the Bcc of a message one sent, a line in the header */
}
- (void) showNothing: (NSString *)why;
- (NSString *) selectedText;	/* what is chosen in the message's text, nil when nothing is */		/* "No Message Selected", "3 messages selected" */
- (void) showMessage: (MailMessageInfo *)m body: (NSString *)body attachments: (NSArray *)att;
/* html and parts are for an HTML view to come; for now the body is always shown as text */
- (void) showMessage: (MailMessageInfo *)m body: (NSString *)body attachments: (NSArray *)att
                html: (NSString *)html inlineParts: (NSDictionary *)parts;
- (MailMessageInfo *) message;
/* a conversation: its messages (oldest first) and their parsed bodies, one after the other, the quotes of earlier
 * ones left out of the later; the header is the newest message's */
- (void) showConversation: (NSArray *)msgs parsed: (NSArray *)parsed;
/* the parsed message shown: an Unsubscribe button when it has List-Unsubscribe */
- (void) setParsed: (MailParsedMessage *)p;
- (void) highlightWords: (NSArray *)words;	/* a search's words, marked yellow in the text, the first scrolled to */
- (void) setLabels: (NSArray *)labels;	/* Gmail's, under To and Cc */
- (NSTextView *) textView;
/* Space in the list: the message a page further down (up), NO when it was already at its end (top) */
- (BOOL) scrollPage: (BOOL)down;
/* File > Save Attachments: every attachment of the message shown, into a folder chosen */
- (BOOL) hasAttachments;
- (void) saveAllAttachments: (id)sender;
@end

/* Windows whose Tab / Shift-Tab order is a given list of views (then round again), whatever GNUstep's key-view loop
 * would choose: on this desktop it went back and forth between the first two fields of the compose window. */
@interface MailKeyOrderWindow : NSWindow
{
	NSArray *keyOrder;
}
- (void) setKeyOrder: (NSArray *)views;
@end
@interface MailKeyOrderPanel : NSPanel
{
	NSArray *keyOrder;
}
- (void) setKeyOrder: (NSArray *)views;
@end



/* small modal questions: a name (nil if cancelled), and one of the mailboxes (nil if cancelled) */
NSString *MailAskString(NSString *title, NSString *message, NSString *initial, NSString *okTitle);
/* Send Later's question: in an hour, this evening, tomorrow morning, Monday morning, or a date typed; nil if cancelled */
NSDate *MailChooseSendTime(void);
/* Snooze's question: later today, this evening, tomorrow morning, next week, or a date typed; nil if cancelled */
NSDate *MailChooseSnoozeTime(void);
/* how many days without a reply before a reminder (1, 2, 3, 5, 7); 0 if cancelled */
int MailChooseFollowUpDays(void);
MailMailbox *MailChooseMailbox(NSString *title, NSString *message, NSArray *mailboxes, NSString *okTitle);

void MailSaveAttachment(MailAttachment *a);	/* the save panel, ~/Downloads first */
void MailOpenAttachment(MailAttachment *a);	/* a copy opened by the desktop's application for its kind */

/* quote levels coloured, the signature dimmed, links (NSLinkAttributeName) in a plain-text body */
void MailStyleBody(NSMutableAttributedString *as);
/* the colour of a quotation depth d (1 for "> "), as bars of the time had it: blue, then green, then brown */
NSColor *MailQuoteColor(NSUInteger d);
/* a message on paper: its header lines (rows of label and value; empty values left out), then its text */
void MailPrintMessage(NSArray *rows, NSAttributedString *text, NSWindow *owner);

/* tail-truncated attributed string with the font fallback of MailDisplayText */
NSAttributedString *MailFittedString(NSString *s, NSDictionary *attrs, CGFloat width);
/* the strip along the top of the viewer and the compose window that holds their actions */
@interface MailToolbarView : NSView
@end

/* A push button on the desktop's metrics: 20 px high, at least 100 px wide and wide enough for 16 px on each side of
 * its title. MailPlaceButtons sets a row of them right-aligned against RIGHT at Y, 12 px apart, the first (the
 * default) rightmost. */
NSButton *MailPushButton(NSString *title, id target, SEL action);
void MailPlaceButtons(NSArray *buttons, CGFloat right, CGFloat y);

/* the sidebar's tint, as the other source lists of the desktop have it */
NSColor *MailSourceListColor(void);

/* the light tint behind a message given color c (MailMessageColorNames), nil for none */
NSColor *MailMessageColor(int c);

NSImage *MailIcon(NSString *name);
/* The toolbars' parts, alike in the viewer and the compose window: a glyph (tb-<icon>-normal or -disabled), a
 * one-segment button showing it at the size of the desktop's toolbar segments, and the item holding a control as
 * wide as its label under it. */
NSImage *MailToolImage(NSString *icon, BOOL enabled);
/* a web address shown as a link (blue, underlined, the pointing hand over it); its action opens it */
@interface MailLinkButton : NSButton
- (void) setLink: (NSString *)url;
@end

NSSegmentedControl *MailToolButton(NSString *icon, NSString *tip, id target, SEL action);
/* tools that belong together: the touching segments of one control, a segment each */
NSSegmentedControl *MailToolGroup(NSArray *icons, NSArray *tips, id target, SEL action);
/* a segment's tooltip adds the shortcut of the menu item with this action name ("reply:"), else this key */
NSString *MailMenuShortcut(NSString *action);	/* "\u2318\u2325F" for "focusSearch:", or nil */
void MailSetToolShortcut(NSSegmentedControl *c, NSInteger seg, NSString *action, NSString *key);
NSToolbarItem *MailToolbarItem(NSString *ident, NSString *label, NSString *tip, NSView *control);
