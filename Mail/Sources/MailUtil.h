/* MailUtil: small shared helpers. */
#import <Foundation/Foundation.h>

/* Runs the block on the main thread from any thread (performSelectorOnMainThread wakes GNUstep's run loop; work queued
 * on the main dispatch queue does not). Never waits. */
void MailRunOnMain(void (^block)(void));
/* posts an application-defined event so GNUstep's event loop runs and redraws (see MailUtil.m); the application's
 * -sendEvent: calls MailWakeEventHandled when it receives it */
#define MAILAPP_WAKE_SUBTYPE 0x4d32
void MailWakeEventLoop(void);
void MailWakeEventHandled(void);

/* ~/Library/Mail, created on first use */
NSString *MailSupportDirectory(void);
/* a downloaded message's file: mapped when large (its pages then come from the kernel's file cache, and can be
 * dropped and read again, instead of a private copy), read when small. Only for Mail's own Maildir files, which are
 * written whole and renamed into place, never changed in place: a mapped file cut short under it would be a crash. */
NSData *MailReadMessageFile(NSString *path);
/* the first NEEDLE in the N bytes at HAY, or NULL: memmem(), which glibc declares only with _GNU_SOURCE */
const char *MailFindBytes(const char *hay, size_t n, const char *needle, size_t m);

/* An RFC 2047 header value ("=?utf-8?B?...?=" words, or raw 8-bit text) as a string; nil in, nil out. */
NSString *MailDecodeHeader(const char *s);
/* An IMAP mailbox name (modified UTF-7, RFC 3501 5.1.3) as a string. */
NSString *MailDecodeMailboxName(const char *s);
/* and back: a name as IMAP wants it (printable ASCII as is, "&" as "&-", the rest as &...- modified base64) */
NSString *MailEncodeMailboxName(NSString *s);
/* A header value for an outgoing message: unchanged if ASCII, else RFC 2047 encoded words (UTF-8, base64). */
NSString *MailEncodeHeader(NSString *s);

/* "9:41", "Yesterday", "Monday", "12/3/26" for the message list */
NSString *MailListDate(NSDate *d);
/* "Saturday 7 November 2026 at 9:41" for the message header */
NSString *MailLongDate(NSDate *d);
/* the Date Received column: "Today 9:41 PM", "Yesterday 9:41 PM", else the short date and the time */
NSString *MailColumnDate(NSDate *d);
/* "12 KB" */
NSString *MailByteSize(unsigned long long n);
/* the signatures of Preferences > Signatures, in their order: each a dictionary of Name and Text */
NSArray *MailSignatures(void);
void MailSetSignatures(NSArray *signatures);

/* A search as typed: free words and from:, to:, subject:, has:attachment, is:unread, is:read, is:flagged,
 * before:YYYY-MM-DD, after:YYYY-MM-DD ("quotes" for values with spaces). Keys: Words, From, To, Subject (arrays of
 * strings), Attachment, Unread, Read, Flagged (YES when given), Before, After (NSDate, the start of that day). */
NSDictionary *MailParseSearch(NSString *text);
/* "1 message", "3 messages": the count and the noun, plural (s, or es after x and s) for any number but one */
NSString *MailCountOf(NSUInteger n, NSString *noun);
/* where attachments are saved first (Preferences > General > Downloads folder, MailDownloadsFolder): the folder
 * chosen while it is there, else Downloads in the home folder, else the home folder */
NSString *MailDownloadsFolder(void);

/* Mailbox > Use This Mailbox For: the mailboxes an account lists (dictionaries with Name and Special, as
 * MailIMAP's -listMailboxes gives them), with the user's choices (special use, e.g. "sent", -> mailbox name) put over
 * the server's: the mailbox chosen takes that use, any other with it loses it. The Inbox stays the Inbox. */
NSArray *MailApplyMailboxUses(NSArray *list, NSDictionary *uses);
/* an account's choices, kept in the defaults (MailMailboxUses: account identifier -> special -> name) */
NSDictionary *MailMailboxUses(NSString *account);
void MailSetMailboxUse(NSString *account, NSString *special, NSString *name);
/* Mailbox > Subscriptions: the mailboxes the sidebar shows when an account shows only those subscribed to. The
 * Inbox, mailboxes with a use (Sent, Drafts...) and those subscribed stay, and the mailboxes above one subscribed to,
 * so it keeps its place; list itself when subscribed is nil */
NSArray *MailSubscribedMailboxes(NSArray *list, NSSet *subscribed);
/* whether an account shows only the mailboxes subscribed to (MailSubscribedOnly: account identifier -> bool). Until
 * the user says, it does when the server keeps subscriptions: any besides the Inbox */
BOOL MailShowsSubscribedOnly(NSString *account, NSSet *subscribed);
void MailSetShowsSubscribedOnly(NSString *account, BOOL on);
/* a mailbox of the listing ({Name, Delimiter}) as a line of a list of them all: its last part, decoded, indented
 * by its depth; and the order of such a list, each mailbox under its parent */
NSString *MailMailboxEntryTitle(NSDictionary *entry);
NSInteger MailCompareMailboxEntries(NSDictionary *a, NSDictionary *b, void *unused);
/* the search narrowed to one field by the scope bar ("from", "to", "subject"; nil: the entire message): each free word,
 * or quoted phrase, as field:word; filters typed by hand stay */
NSString *MailScopedSearch(NSString *text, NSString *field);

/* The conditions of a smart mailbox (Mailbox > New Smart Mailbox), all of which a message meets: each a dictionary of
 * Field (NSNumber, a MailSmartField) and Value (NSString: the text, or YYYY-MM-DD for the dates, empty for the rest).
 * A smart mailbox keeps them as the search they make, so one saved from the search field opens in the editor too. */
typedef enum {
	MailSmartFrom, MailSmartTo, MailSmartSubject, MailSmartText,
	MailSmartUnread, MailSmartRead, MailSmartFlagged, MailSmartAttachment,
	MailSmartBefore, MailSmartAfter
} MailSmartField;
BOOL MailSmartFieldTakesValue(MailSmartField field);
NSString *MailSmartQuery(NSArray *conditions);
NSArray *MailSmartConditions(NSString *query);

/* the messages of an mbox file (each a "From " line after an empty line, or at the start), as NSData with CRLF line
 * ends and the "From " line dropped; ">From " lines lose one '>' (mboxrd). A file that does not start with "From " is
 * one message (an .eml). */
NSArray *MailMboxMessages(NSData *mbox);
/* raws (NSData messages) as an mbox file: each after a "From sender date" line (senders: bare addresses, dates:
 * NSDate, both in raws' order; missing ones as MAILER-DAEMON and now), LF line ends, "From " lines quoted with '>'
 * (mboxrd), an empty line after each */
NSData *MailMboxData(NSArray *raws, NSArray *senders, NSArray *dates);

/* A mailto: URL (RFC 6068) as {To, Cc, Bcc, Subject, Body}: the address part and its ?query, decoded. */
NSDictionary *MailParseMailto(NSString *url);

/* "Name <addr>", the name quoted when it holds a comma or another character that would split or end it, or the
 * bare address without a name. */
NSString *MailFormatAddress(NSString *name, NSString *addr);
/* The people of an address list as a list shows them: each one's name, else the address, joined by ", ". */
NSString *MailDisplayNames(NSString *list);
/* a file name for a message: its subject without "/", control characters or a leading dot, at most 100 characters;
 * "Message" when nothing is left */
NSString *MailFileNameForSubject(NSString *subject);
/* The address in "Name <addr>" or bare "addr". */
NSString *MailAddressPart(NSString *s);
/* Splits "a@b, \"Last, First\" <c@d>" into address strings, honouring quotes and angle brackets. */
NSArray *MailSplitAddresses(NSString *s);

/* Window > Previous Recipients: the people in rows ({address list, NSDate} pairs, the To and Cc of sent messages),
 * one {Name, Address, Date} each, whatever the address's case, with the name and date of the newest message;
 * newest first; addresses in forgotten (lowercase) left out. */
NSArray *MailRecipientsWrittenTo(NSArray *rows, NSSet *forgotten);

/* The message ids ("<a@b>") in a header value, in order, joined by single spaces; nil if there are none. */
NSString *MailMessageIDsIn(NSString *s);
/* A subject without its Re:/Fwd:/AW:/[list] prefixes, lowercased: what replies in a conversation share. */
NSString *MailBaseSubject(NSString *s);

/* base64 (RFC 4648, with padding) */
NSString *MailBase64(NSData *d);

/* Whether -MailDebug YES or MAILAPP_DEBUG=1 is set: logs the IMAP/SMTP conversation (passwords masked). */
BOOL MailDebug(void);
