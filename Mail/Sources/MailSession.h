/* MailSession: everything an account does on the network. Syncing and checking for mail run in order on the
 * account's serial dispatch queue over one IMAP connection; what the user asks for (the message to show, flags,
 * moving, deleting, copying) runs on a second queue over a connection of its own, so it never waits behind a long
 * sync; new mail is watched on a third connection that IDLEs on the Inbox in a thread of its own. Results reach the main thread as notifications (object: the session):
 *
 *   MailMailboxesChanged   the mailbox list was refreshed
 *   MailMessagesChanged    userInfo {Mailbox: NSNumber mbid}: rows were added, changed or removed
 *   MailStatusChanged      -status changed ("Checking mail…", an error, or nil when idle)
 *
 * Local changes (read, flagged, moved) are written to the store at once, so the UI shows them before the server
 * hears of them. */
#import <Foundation/Foundation.h>
#import "MailAccount.h"
#import "MailStore.h"

extern NSString *const MailMailboxesChanged;
extern NSString *const MailMessagesChanged;
extern NSString *const MailStatusChanged;

@interface MailSession : NSObject
{
	MailAccount *account;
	void *queue;		/* dispatch_queue_t: syncing and checking */
	id syncImap;		/* MailIMAP, used only on queue */
	void *userQueue;	/* dispatch_queue_t: what the user asked for */
	id userImap;		/* MailIMAP, used only on userQueue */
	NSMutableDictionary *userFlagChanges;	/* "mbid:uid": when the user last changed its flags */
	NSString *status, *lastError;
	NSString *progressWhat;		/* what is counted ("Getting mail in Inbox"), nil when nothing is */
	NSUInteger progressDone, progressTotal;
	NSDate *lastFinished;	/* when the queued work last all came to an end without an error */
	int busy;
	NSThread *idleThread;
	int idleWake[2];
	volatile BOOL stopping;
	volatile unsigned stopGeneration;	/* counts Stop: work queued before it finds it changed */
	unsigned runGeneration;		/* the stopGeneration the work running on queue was queued in */
	BOOL stopped;			/* Stop ended the last work; nothing queued since */
	NSTimer *timer;
	volatile BOOL idleLive;		/* the IDLE connection is watching the Inbox */
	NSMutableSet *fetching;	/* rowids being downloaded */
	NSMutableSet *complete;	/* mbids with nothing older left on the server */
	NSArray *serverMailboxes;	/* every mailbox the server lists, shown or not (main thread) */
	NSSet *subscribedMailboxes;	/* names from LSUB; nil when the server has none to give (main thread) */
}
- (id) initWithAccount: (MailAccount *)a;
- (MailAccount *) account;
- (void) restartCheckTimer;	/* after Preferences changed how often mail is checked */
- (void) start;		/* lists mailboxes, syncs the Inbox, starts IDLE and the 5-minute check */
- (void) stop;
- (NSString *) status;
- (BOOL) isBusy;		/* queued network work not finished yet */
/* a piece of work whose size is known (the messages of a sync): what it is, and how far it got; nil when none */
- (NSString *) progressWhat;
- (NSUInteger) progressDone;
- (NSUInteger) progressTotal;
- (NSString *) lastError;
/* Window > Activity's Stop: the checking and getting of mail queued so far ends at its next safe point (between
 * mailboxes, between batches of a first sync's headers, between bodies); what the user asked for still goes. */
- (void) stopWork;
- (BOOL) wasStopped;	/* until new work is queued */
- (NSDate *) lastFinished;	/* nil until the first check is done */

- (void) refreshMailboxes;
/* Mailbox > Subscriptions: every mailbox on the server ({Name, Delimiter, Selectable, ...}, as last listed) and the
 * names subscribed to (nil when the server keeps none) */
- (NSArray *) serverMailboxes;
- (NSSet *) subscribedMailboxes;
/* subscribes or unsubscribes on the server, then lists the mailboxes again */
- (void) setSubscribed: (BOOL)on toMailbox: (NSString *)name;
- (void) syncMailbox: (MailMailbox *)mb;
- (void) rebuildMailbox: (MailMailbox *)mb;	/* reads it from the server again */
- (void) checkAll;	/* the Inbox and the given mailbox (the one shown), from the toolbar's Get Mail */
- (void) checkInboxAnd: (MailMailbox *)mb;
/* every other folder by STATUS, syncing the ones that changed (every 2 minutes, and Get Mail) */
- (void) watchFolders;

/* downloads the message into its Maildir; the completion runs on the main thread with nil or an error */
- (void) fetchMessage: (MailMessageInfo *)m completion: (void (^)(NSString *err))done;
- (void) setFlag: (int)flag on: (BOOL)on forMessages: (NSArray *)msgs;
/* special: "trash" or "archive" (falls back to Gmail's All Mail for archive); deleting in the Trash itself
 * removes for good */
- (void) moveMessages: (NSArray *)msgs toSpecial: (NSString *)special;
/* every message in the account's Trash or Junk mailbox, for good; NO when the account has none */
- (BOOL) eraseMailboxWithSpecial: (NSString *)special;
/* to one of this account's mailboxes (Move To, a drop on the sidebar) */
- (void) moveMessages: (NSArray *)msgs toMailbox: (MailMailbox *)dest;
/* a copy in another mailbox (on Gmail: the label that mailbox is, added; the message stays where it is) */
- (void) copyMessages: (NSArray *)msgs toMailbox: (MailMailbox *)dest;
/* Gmail's labels of a message; the completion (main thread) gets nil elsewhere */
- (void) labelsOf: (MailMessageInfo *)m completion: (void (^)(NSArray *labels))done;
- (BOOL) isGmail;
/* to the mailbox with this display name at the top of the account, made if it is missing (Snoozed) */
- (void) moveMessages: (NSArray *)msgs toNamedMailbox: (NSString *)name;
/* from the mailbox with that display name back to the one with this IMAP name, by Message-ID, unread if asked */
- (void) moveBackFromNamed: (NSString *)fromDisplayName messageIDs: (NSArray *)ids toNamed: (NSString *)imapName markUnread: (BOOL)unread;
/* Undo of a move: the messages with these Message-IDs go from dest back to src */
- (void) moveBackMessageIDs: (NSArray *)ids from: (MailMailbox *)dest to: (MailMailbox *)src;
/* folders: a new one at the top (under INBOX. on servers that keep them there), and renaming or deleting one of the
 * user's own (never a special mailbox) */
- (void) createMailboxNamed: (NSString *)name;
- (void) renameMailbox: (MailMailbox *)mb to: (NSString *)name;
- (void) deleteMailbox: (MailMailbox *)mb;
/* the rules (MailRules.h) on these messages now: Message > Apply Rules */
- (void) applyRulesTo: (NSArray *)msgs;
/* sends, then saves a copy in Sent (not on Gmail, whose server does that) and marks the original answered or the
 * forwarded messages forwarded; completion on the main thread */
- (void) sendMessage: (NSData *)raw recipients: (NSArray *)rcpts replyingTo: (MailMessageInfo *)orig
          forwarding: (NSArray *)forwarded completion: (void (^)(NSString *err))done;
- (MailMailbox *) mailboxWithSpecial: (NSString *)special;

/* the first sync takes the last 30 days (at most 500); this takes the `count` messages before the oldest one here.
 * The completion (main thread) gets how many came; 0 also means there are no more. */
- (void) loadOlderMessagesIn: (MailMailbox *)mb count: (int)count completion: (void (^)(int added))done;
- (BOOL) hasOlderMessagesIn: (MailMailbox *)mb;
/* UID SEARCH TEXT on the server; matches without a row yet get one (newest 200). Completion on the main thread. */
- (void) searchServer: (NSString *)text inMailbox: (MailMailbox *)mb completion: (void (^)(NSArray *uids, NSString *err))done;
/* APPENDs a draft (\Draft \Seen) to Drafts (made if missing), then removes the copy with Message-ID oldId */
- (void) saveDraft: (NSData *)raw replacing: (NSString *)oldId completion: (void (^)(NSString *err))done;
- (void) deleteDraft: (NSString *)messageId;
/* Remove Attachments: each of msgs (all of one mailbox) replaced on the server by the message in raws at the same
 * place, with its flags and date: the new copy is added first, then the old one expunged */
- (void) replaceMessages: (NSArray *)msgs withData: (NSArray *)raws completion: (void (^)(NSString *err))done;
/* File > Import Mailboxes: raws (NSData) into a new mailbox of that name (or the one there already), read; the
 * completion (main thread) gets how many went in and what stopped the rest */
- (void) importMessages: (NSArray *)raws intoMailboxNamed: (NSString *)display
    completion: (void (^)(NSUInteger imported, NSString *err))done;
@end

/* Shows the unread count of every Inbox (or of every mailbox, Preferences > General) as a badge on Mail's icon in the
 * dock. */
void MailUpdateDockBadge(void);
void MailClearDockBadge(void);
