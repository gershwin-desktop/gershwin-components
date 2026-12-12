/* MailRichText: the compose window's formatted text as the HTML of a message.
 *
 * Paragraph by paragraph: lines starting with ">" become nested <blockquote type="cite"> (replies quote that way),
 * lines starting with "• " or "1. " become list items, the rest <div>s. Within a line: bold, italic, underline, a size
 * other than the body's, a colour other than black, and links; pictures (NSTextAttachment) become <img src="cid:...">
 * with the picture returned as a MailAttachment carrying its Content-ID. */
#import <AppKit/AppKit.h>

/* images (out, may be nil): the inline pictures in order; plain (out, may be nil): the text without pictures */
NSString *MailHTMLFromRichText(NSAttributedString *as, NSMutableArray *images, NSString **plain);
/* whether the text has anything plain text would lose (formatting, links, pictures) */
BOOL MailRichTextHasFormatting(NSAttributedString *as, NSFont *bodyFont);
/* marks the colour a quoted line gets while it is written, so that it is not taken for a colour of one's own: the
 * blockquote around the line says it is a quotation */
extern NSString *const MailQuoteColorAttributeName;
/* "&", "<", ">", '"' as entities */
NSString *MailEscapeHTML(NSString *s);
