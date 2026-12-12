/* MailCompose: a compose window (To, Cc, Bcc, Subject, a plain-text body, attached files) for new messages, replies,
 * forwards and drafts.
 * Send builds the message (MailBuildMessage) and hands it to the account's session; the window closes when the
 * server has taken it and stays open with the reason when it has not. */
#import <AppKit/AppKit.h>
#import "MailSession.h"
#import "MailMessage.h"

@interface MailBodyView : NSTextView
{
	id fileTarget;	/* not retained: the compose window's controller */
	NSArray *misspelled;	/* NSValue ranges, underlined in red (the layout manager's, never in the text sent) */
}
- (void) setFileTarget: (id)t;
- (void) checkSpellingSoon;
@end

@interface MailCompose : NSObject <NSWindowDelegate>
{
	NSWindow *window;
	MailSession *session;
	NSArray *sessions;
	NSPopUpButton *fromPopup;
	NSPopUpButton *signaturePopup;	/* None, the account's signature, those of Preferences > Signatures */
	NSTextField *signatureLabel;
	NSTextField *toField, *ccField, *bccField, *subjectField;
	NSTextField *replyToField, *replyToLabel;	/* View > Reply-To Address Field: hidden unless chosen or used */
	NSTextField *bccLabel;	/* View > Bcc Address Field: hidden unless chosen or used */
	NSMutableArray *headerRows;	/* each a dictionary of Views and Y (where its field stands now) */
	NSView *headerRule;
	CGFloat ruleOffset;	/* how far the rule stands above where it was laid out */
	NSPopUpButton *priorityPopup;	/* View > Priority Field: Low, Normal, High, at the end of the Subject row */
	NSTextField *priorityLabel;
	NSTextView *bodyView;
	NSScrollView *bodyScroll;
	NSSegmentedControl *sendButton;	/* the toolbar's */
	NSSegmentedControl *attachButton;	/* Attach and Address */
	NSView *attachBar;
	NSMutableArray *attachments;	/* MailAttachment */
	MailMessageInfo *original;	/* the message replied to */
	NSArray *forwarded;		/* the messages forwarded, marked so once sent */
	NSString *inReplyTo;
	NSArray *references;
	NSArray *originalAttachments;	/* a reply's: the files of the message replied to, to include or leave out */
	NSString *draftId;		/* Message-ID of the copy in Drafts, nil before the first save */
	NSTimer *autosave;
	NSString *insertedSig;		/* the signature block put in the body, to swap when From changes */
	NSString *afterSig;		/* what followed it (the quote of a reply), for one chosen later */
	NSMutableDictionary *lastLengths;	/* per address field: its length at the last change */
	BOOL sending, saving, dirty, closeAfterSave, sent;
	BOOL rich;			/* the body is rich text (sent as HTML when it has formatting) */
	int followUpDays;		/* "Remind me if no reply" after these days; 0 for none */
	NSData *redirectRaw;		/* Redirect: the message sent on as it came; only its recipients are written here */
}
+ (MailCompose *) newMessageWithSessions: (NSArray *)sessions to: (NSString *)to;
/* the message being written that is nearest the front, or nil */
+ (MailCompose *) frontmost;
/* "Name <addr>" people added to To (0), Cc (1) or Bcc (2), after those there; the window comes to the front */
- (void) addAddresses: (NSArray *)people toField: (NSInteger)which;
/* from a mailto: URL, with its cc, bcc, subject and body */
+ (MailCompose *) newMessageWithSessions: (NSArray *)sessions mailto: (NSString *)url;
/* the Services Mail > Send Selection and Mail > Send File: text in the body, files attached */
+ (MailCompose *) newMessageWithSessions: (NSArray *)sessions text: (NSString *)text files: (NSArray *)paths;
/* all: Reply All */
+ (MailCompose *) replyTo: (MailMessageInfo *)m parsed: (MailParsedMessage *)p session: (MailSession *)s
                  sessions: (NSArray *)all replyAll: (BOOL)replyAll;
/* the same, quoting only the text chosen in the message (nil: all of it), as a reply to one point */
+ (MailCompose *) replyTo: (MailMessageInfo *)m parsed: (MailParsedMessage *)p session: (MailSession *)s
                  sessions: (NSArray *)all replyAll: (BOOL)replyAll quoting: (NSString *)selection;
+ (MailCompose *) forward: (MailMessageInfo *)m parsed: (MailParsedMessage *)p session: (MailSession *)s sessions: (NSArray *)all;
/* Redirect: raw goes to the recipients entered as it is, its sender and text unchanged, with Resent- headers that
 * say who sent it on */
+ (MailCompose *) redirect: (MailMessageInfo *)m raw: (NSData *)raw parsed: (MailParsedMessage *)p session: (MailSession *)s
    sessions: (NSArray *)all;
/* msgs, each attached as it came (raws: their NSData, in the same order), to a new message */
+ (MailCompose *) forwardAsAttachments: (NSArray *)msgs raws: (NSArray *)raws session: (MailSession *)s sessions: (NSArray *)all;
/* a draft from the Drafts mailbox, to go on with; saving replaces it there, sending removes it */
+ (MailCompose *) editDraft: (MailMessageInfo *)m parsed: (MailParsedMessage *)p session: (MailSession *)s sessions: (NSArray *)all;
/* Message > Send Again: a sent message as a new one, to send as it is or changed */
+ (MailCompose *) sendAgain: (MailMessageInfo *)m parsed: (MailParsedMessage *)p session: (MailSession *)s sessions: (NSArray *)all;
- (NSWindow *) window;
- (void) attachFile: (id)sender;
- (void) attachPaths: (NSArray *)paths;
- (void) sendLater: (id)sender;
- (void) remindIfNoReply: (id)sender;
/* the Outbox's item (MailOutbox -takeBack:) in a compose window again */
+ (MailCompose *) reopenOutgoing: (NSDictionary *)item sessions: (NSArray *)sessions;
/* Format */
- (void) addLink: (id)sender;
- (void) toggleBulletList: (id)sender;
- (void) toggleNumberedList: (id)sender;
- (void) increaseQuoteLevel: (id)sender;
- (void) pasteAsQuotation: (id)sender;
- (void) decreaseQuoteLevel: (id)sender;
- (void) togglePlainText: (id)sender;
- (void) setRich: (BOOL)rich;	/* plain or rich, for a window with no text of its own yet */
- (void) saveDraft: (id)sender;
- (void) toggleIncludeAttachments: (id)sender;
- (void) toggleReplyToField: (id)sender;		/* also every minute while there are unsaved changes */
- (void) togglePriorityField: (id)sender;
- (void) toggleBccField: (id)sender;
@end
