/* MailMessage: reading a downloaded message (libetpan's MIME parser) and building an outgoing one (libetpan's
 * MIME writer). HTML bodies are turned into text with libxml2's HTML parser: no remote content is ever loaded. */
#import <Foundation/Foundation.h>

@interface MailAttachment : NSObject
{
	NSString *filename, *mimeType, *contentId;
	NSData *data;
}
- (id) initWithName: (NSString *)n type: (NSString *)t data: (NSData *)d;	/* t nil: from the name */
- (NSString *) contentId;		/* an inline picture's Content-ID (no <>), for cid: in HTML */
- (void) setContentId: (NSString *)c;
- (NSString *) filename;
- (NSString *) mimeType;
- (NSData *) data;	/* decoded */
@end

@interface MailParsedMessage : NSObject
{
	NSString *body;
	BOOL html;
	NSMutableArray *attachments;
	NSString *messageId, *inReplyTo, *bcc, *replyTo;
	NSArray *references;
	NSString *htmlSource;
	NSMutableDictionary *inlineParts;
	NSString *listUnsubscribe;
	BOOL oneClick;
	int priority;
	BOOL formatted;	/* it has an HTML text, shown or not */
	char *forcedCharset;	/* View > Text Encoding: read every text part in this, whatever it says */
}
/* nil if it cannot be parsed at all */
+ (MailParsedMessage *) parseData: (NSData *)raw preferPlainText: (BOOL)plain;
/* the same, the text read in charset ("iso-8859-1", "koi8-r"...) instead of what the message says; nil: what it says */
+ (MailParsedMessage *) parseData: (NSData *)raw preferPlainText: (BOOL)plain charset: (NSString *)charset;
- (NSString *) body;		/* the text to show */
- (BOOL) bodyWasHTML;
- (BOOL) isFormatted;	/* written formatted: an HTML text, alone or beside a plain one */
- (NSString *) htmlSource;	/* the HTML shown, as HTML (when the HTML part was chosen), else nil */
- (NSDictionary *) inlineParts;
/* List-Unsubscribe (RFC 2369): its https: address and its mailto:, either may be nil; one-click (RFC 8058,
 * List-Unsubscribe-Post) means a POST to the https: address unsubscribes, with nothing to open */
- (NSString *) unsubscribeURL;
- (NSString *) unsubscribeMailto;
- (BOOL) unsubscribeOneClick;	/* Content-ID (no <>) -> MailAttachment: the images an HTML body shows by cid: */
- (NSArray *) attachments;	/* MailAttachment */
- (NSString *) snippet;		/* the opening of the body, quotes and blank lines left out, at most 200 characters */
- (NSString *) messageId;	/* "<id@host>" */
- (NSArray *) references;	/* "<id@host>" each, oldest first */
- (NSString *) inReplyTo;	/* "<id@host>" or nil */
- (NSString *) bcc;		/* a draft's Bcc header, "Name <addr>, ..." or nil */
- (NSString *) replyTo;		/* the Reply-To header as written, "Name <addr>, ..." or nil */
- (int) priority;		/* MailPriorityHigh, MailPriorityLow or MailPriorityNormal, from X-Priority or Importance */
@end

/* a message's priority, as X-Priority (1 and 2 high, 4 and 5 low) or Importance (high, low) gives it */
enum {
	MailPriorityLow = -1,
	MailPriorityNormal = 0,
	MailPriorityHigh = 1
};

/* An RFC 5322 message: text/plain UTF-8, quoted-printable. `to`, `cc` are arrays of "Name <addr>" or "addr" strings
 * (Bcc recipients are not written into the message: MailSMTP gives them to the server only). `inReplyTo` and
 * `references` are "<id>" strings or nil. Returns nil if an address cannot be read. */
NSData *MailBuildMessage(NSString *from, NSArray *to, NSArray *cc, NSString *subject, NSString *body,
    NSString *inReplyTo, NSArray *references);
/* the same, with files (MailAttachment: multipart/mixed, each base64), a Bcc header (only for a draft, which keeps its
 * Bcc; never for a message sent) and a given Message-ID ("<id>"; nil makes one). */
NSData *MailBuildMessageEx(NSString *from, NSArray *to, NSArray *cc, NSArray *bccHeader, NSString *subject, NSString *body,
    NSString *inReplyTo, NSArray *references, NSArray *attachments, NSString *messageId);
/* With an HTML body as well: multipart/alternative of the plain text and the HTML, the HTML with its pictures
 * (MailAttachment with -contentId, shown by cid:) in multipart/related; files in multipart/mixed around it. */
NSData *MailBuildMessageRich(NSString *from, NSArray *to, NSArray *cc, NSArray *bccHeader, NSString *subject, NSString *body,
    NSString *html, NSArray *inlineImages, NSString *inReplyTo, NSArray *references, NSArray *attachments, NSString *messageId);
/* raw with a Reply-To header ("Name <addr>" or "addr" each) in front of its own; raw itself when replyTo is empty,
 * nil if an address cannot be read */
NSData *MailMessageWithReplyTo(NSData *raw, NSArray *replyTo);
/* the priority in a block of header lines ("X-Priority: 1\r\nImportance: high\r\n"), as -priority reads it */
int MailPriorityInHeaders(NSString *headers);
/* raw with X-Priority and Importance in front of its own headers for a high or low priority; raw itself for normal */
NSData *MailMessageWithPriority(NSData *raw, int priority);
/* raw without its Bcc header (the message as the recipients get it; the Sent copy keeps the Bcc). raw itself when
 * it has none */
NSData *MailMessageWithoutBcc(NSData *raw);
/* Message > Remove Attachments: raw with each attached file (and forwarded message) replaced by a short text part
 * that names it, everything else byte for byte as it was; *names: the files taken out. nil when there is nothing
 * to take out (a message that is one file and nothing else keeps it: there would be no message left). */
NSData *MailMessageWithoutAttachments(NSData *raw, NSArray **names);
/* Redirect: raw as it came, with a Resent-Date, Resent-From, Resent-To, Resent-Cc and Resent-Message-ID block on
 * top (RFC 5322 3.6.6), the rest unchanged. nil if an address cannot be read. */
NSData *MailResentMessage(NSData *raw, NSString *from, NSArray *to, NSArray *cc, NSString *messageId);
/* plain text as format=flowed (RFC 3676): each line wrapped at 72 characters, a soft break ending in a space,
 * space-stuffed, quotes ("> ") kept on every piece; the typed lines stay hard breaks */
NSString *MailFlowedText(NSString *text);
/* flowed text as it was written: soft breaks joined at the same quote depth, the stuffing taken out; delsp for
 * DelSp=yes, where the space of a soft break is not part of the text */
NSString *MailUnflowedText(NSString *text, BOOL delsp);
/* text as UTF-8 quoted-printable with CRLF lines of at most 76 characters (RFC 2045 6.7) */
NSData *MailQuotedPrintable(NSString *text);
NSString *MailMimeTypeForFilename(NSString *name);
NSString *MailNewMessageID(NSString *fromAddress);	/* "<unique.mail@the sender's domain>" */

/* whether HTML refers to anything on the web (images, styles): what Load Remote Content would fetch */
BOOL MailHTMLHasRemoteContent(NSString *html);
/* the styles of HTML shown as text: its text (as the body shows it) and the runs in it, each a dictionary of Kind
 * (bold, italic, heading with Value its level "1" to "6", link with Value the address, quote) and Range (NSValue) */
NSArray *MailHTMLStyleRuns(NSString *html, NSString **text);
