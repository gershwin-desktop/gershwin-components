/* MailWindow: the viewer window, laid out as a classic mail reader: a toolbar over three panes -- mailboxes, the messages of the
 * selected mailbox, and the selected message. The panes are an NSSplitView; on a window resize the sidebar and the
 * list keep their widths and the message pane takes the rest. */
#import <AppKit/AppKit.h>
#import "MailSession.h"
#import "MailViews.h"

@interface MailWindow : NSObject <NSWindowDelegate, NSSplitViewDelegate, NSToolbarDelegate>
{
	NSWindow *window;
	NSArray *sessions;
	NSMutableArray *sidebarItems;	/* NSString account headings and MailMailbox */
	MailTable *sidebar, *list;
	MailSidebarCell *sidebarCell;
	MailMessageCell *messageCell;
	MailMessageView *messageView;
	NSTextField *statusField;
	NSMutableDictionary *buttons;
	MailMailbox *current;
	NSArray *messages;
	MailParsedMessage *parsed;	/* the shown message's body */
	NSString *textEncoding;		/* View > Text Encoding for the message encodingRowid; nil: as it says */
	long long encodingRowid;
	long long lastMoveMbid;		/* where Move To or a drag last moved messages: Message > Move Again */
	BOOL syncingSelection;
	unsigned showGeneration;
	SEL pendingAction;	/* chosen from a right click menu before the message was read; done once it is */
	NSSearchField *searchField;
	NSString *searchText;		/* nil: no search */
	NSArray *serverHits;		/* UIDs the server's search found */
	unsigned searchGeneration;
	NSString *expanded;		/* the opened conversation */
	NSMutableSet *childRows;	/* rowids of its messages shown under it */
	NSMutableSet *stickyRows;	/* Unread: rows shown since it was opened, kept when read */
	BOOL loadingOlder;
	NSUndoManager *undo;		/* moves (Archive, Delete, Junk, Move To, drops) */
	NSView *undoBar;		/* Undo Send */
	NSTextField *undoLabel;
	NSView *activityBar;		/* what is going on, with a progress bar, over the status line */
	NSTextField *activityLabel, *activityCount;
	NSProgressIndicator *activityProgress;
	NSDate *busySince;		/* when the accounts last started work; nil while idle */
	NSScrollView *sidebarScroll;
	/* the panes: classic has the list above the message, widescreen beside it */
	BOOL classic;
	BOOL mailboxesHidden;	/* View > Hide Mailboxes */
	NSSplitView *outerSplit, *innerSplit;
	NSView *sidebarPane;
	NSScrollView *listScroll;
	NSView *listPane;		/* the scope bar over the list while searching */
	NSView *scopeBar;
	NSSegmentedControl *scopeWhere, *scopeField;
	BOOL searchEverywhere;
	MailColumnCell *columnCell;
	NSTableHeaderView *listHeader;
	NSString *sortKey;		/* a MailSort key */
	BOOL sortAscending;
}
- (id) initWithSessions: (NSArray *)s;
- (void) setSessions: (NSArray *)s;
- (NSWindow *) window;
- (MailMessageInfo *) selectedMessage;	/* the message shown, or the first chosen; nil for none */
- (MailSession *) currentSession;	/* the account of the mailbox shown (in All Inboxes, of the selected message) */

- (void) getMail: (id)sender;
- (void) compose: (id)sender;
- (void) reply: (id)sender;
- (void) replyAll: (id)sender;
- (void) forward: (id)sender;
- (void) forwardAsAttachment: (id)sender;
/* m as it came from the server (or as it waits in the Outbox) */
- (NSData *) rawMessage: (MailMessageInfo *)m;
- (void) forwardMessagesAsAttachment: (NSArray *)msgs;
- (void) redirect: (id)sender;
/* m sent on as it came (parsed: its body, shown in the window; nil reads it) */
- (void) redirectMessage: (MailMessageInfo *)m parsed: (MailParsedMessage *)p;
- (void) archive: (id)sender;
- (void) deleteMessages: (id)sender;
- (void) toggleFlag: (id)sender;
- (void) toggleRead: (id)sender;
- (void) markAllRead: (id)sender;
- (void) getOlderMessages: (id)sender;
- (void) focusSearch: (id)sender;
- (void) toggleConversations: (id)sender;
- (void) editDraft: (id)sender;
- (void) moveTo: (id)sender;
- (void) moveAgain: (id)sender;
- (void) markJunk: (id)sender;
- (void) applyRules: (id)sender;
- (void) showSource: (id)sender;
- (void) sendNow: (id)sender;
- (void) saveSearch: (id)sender;
/* Mailbox > Use This Mailbox For: the shown mailbox as the account's Drafts, Sent, Junk, Trash or Archive (the
 * sender's representedObject) */
- (void) useMailboxFor: (id)sender;
- (void) newSmartMailbox: (id)sender;	/* Mailbox > New Smart Mailbox: the editor of MailSmartMailboxPanel.h */
- (void) editSmartMailbox: (id)sender;	/* the shown smart mailbox, in the same editor */
- (void) showSavedSearch: (NSInteger)index;	/* selects the smart mailbox at this index of MailSavedSearches */
- (void) toggleMute: (id)sender;
- (void) removeAttachments: (id)sender;
- (void) newMessageTo: (NSString *)address;	/* from the account being looked at */
- (void) searchForAddress: (id)sender;	/* the address menu of a header: every mailbox, by its representedObject */
- (void) setMessageColor: (id)sender;	/* the item's tag: a color of MailMessageColorNames, 0 for none */
- (void) toggleBlock: (id)sender;
- (void) snooze: (id)sender;
- (void) labelAs: (id)sender;
- (void) stopReminding: (id)sender;
- (void) undoSend: (id)sender;
- (void) outboxChanged: (NSNotification *)n;
- (void) newMailbox: (id)sender;
- (void) importMailboxes: (id)sender;
- (void) exportMailbox: (id)sender;
- (void) renameMailbox: (id)sender;
- (void) deleteMailbox: (id)sender;
+ (BOOL) organizesByConversation;
+ (BOOL) showsColumn: (NSString *)ident;	/* a MailSort key */
- (void) toggleColumn: (id)sender;	/* the sender's representedObject is the column's MailSort key */
- (void) useClassicLayout: (id)sender;
- (void) useWidescreenLayout: (id)sender;
- (void) toggleMailboxes: (id)sender;
- (BOOL) mailboxesHidden;
- (void) sortBy: (id)sender;
/* View > Sort By > Ascending and Descending: the sender's tag is 1 for ascending */
- (void) sortOrder: (id)sender;
- (void) openMessage: (id)sender;
- (void) printMessage: (id)sender;
- (void) saveMessageAs: (id)sender;
- (void) saveAttachments: (id)sender;
- (void) sendAgain: (id)sender;
- (void) rebuildMailbox: (id)sender;
/* for a message in a window of its own */
- (NSArray *) sessions;
- (MailSession *) sessionForMessage: (MailMessageInfo *)m;
- (BOOL) canMoveMessage: (MailMessageInfo *)m toSpecial: (NSString *)special;
- (BOOL) moveMessage: (MailMessageInfo *)m toSpecial: (NSString *)special action: (NSString *)name;
- (void) printMessage: (MailMessageInfo *)m shown: (NSTextView *)shown window: (NSWindow *)owner;
- (void) saveMessage: (MailMessageInfo *)m text: (NSString *)text;
- (void) goToMailbox: (id)sender;	/* the sender's representedObject is the special name */		/* the sender's representedObject is the key */
- (BOOL) usesClassicLayout;
- (void) preferenceChanged: (NSString *)key;	/* a defaults key Preferences changed */
- (NSString *) sortKey;
- (BOOL) sortAscending;
- (BOOL) validateAction: (SEL)a;
- (void) eraseDeletedItems: (id)sender;
- (void) eraseJunkMail: (id)sender;
@end
