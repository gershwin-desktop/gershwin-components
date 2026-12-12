/* MailMessage: parsing and building messages with libetpan (see MailMessage.h). */
#import "MailMessage.h"
#import "MailUtil.h"
#include <libetpan/libetpan-config.h>
#include <libetpan/mailmime.h>
#include <libetpan/mailimf.h>
#include <libetpan/charconv.h>
#include <libxml/HTMLparser.h>
#include <libxml/tree.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

@implementation MailAttachment
- (id) initWithName: (NSString *)n type: (NSString *)t data: (NSData *)d
{
	if ((self = [super init]) != nil) {
		filename = [n retain];
		mimeType = [t retain];
		data = [d retain];
	}
	return self;
}
- (void) dealloc { [filename release]; [mimeType release]; [data release]; [contentId release]; [super dealloc]; }
- (NSString *) contentId { return contentId; }
- (void) setContentId: (NSString *)c { ASSIGN(contentId, c); }
- (NSString *) filename { return filename; }
- (NSString *) mimeType { return mimeType; }
- (NSData *) data { return data; }
@end

/* ---- HTML to text ---- */

static BOOL
is_block(const char *n)
{
	static const char *blocks[] = { "p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "table", "tr", "ul", "ol",
		"blockquote", "section", "article", "header", "footer", "center", "pre", "address", "dl", "dt", "dd",
		"form", "fieldset", "figure", "main", "nav", "aside", NULL };
	int i;
	for (i = 0; blocks[i]; i++)
		if (strcasecmp(n, blocks[i]) == 0)
			return YES;
	return NO;
}

/* a style run of the text (MailHTMLStyleRuns): S and E its start and end in the text as written so far */
static void
clamp_runs(NSMutableArray *runs, NSUInteger len)
{
	NSEnumerator *e = [runs objectEnumerator];
	NSMutableDictionary *r;
	while ((r = [e nextObject]) != nil) {
		if ([[r objectForKey: @"S"] unsignedIntegerValue] > len) {
			[r setObject: [NSNumber numberWithUnsignedInteger: len] forKey: @"S"];
		}
		if ([r objectForKey: @"E"] && [[r objectForKey: @"E"] unsignedIntegerValue] > len) {
			[r setObject: [NSNumber numberWithUnsignedInteger: len] forKey: @"E"];
		}
	}
}

static void
newline(NSMutableString *out, int want, NSMutableArray *runs)
{
	/* at most `want` line breaks in a row at the end of out */
	NSUInteger len = [out length];
	int have = 0;
	while (have < (int)len && [out characterAtIndex: len - 1 - have] == '\n')
		have++;
	/* trailing spaces before a break are noise */
	while ([out length] > 0 && [out characterAtIndex: [out length] - 1] == ' ' && have == 0)
		[out deleteCharactersInRange: NSMakeRange([out length] - 1, 1)];
	clamp_runs(runs, [out length]);
	if (len == 0)
		return;
	for (; have < want; have++)
		[out appendString: @"\n"];
}

/* the kind of style run an element starts (bold, italic, heading with its level, link with its address, quote), or nil */
static NSString *
style_of(xmlNode *n, NSString **value)
{
	const char *name = (const char *)n->name;
	*value = nil;
	if (strcasecmp(name, "b") == 0 || strcasecmp(name, "strong") == 0 || strcasecmp(name, "th") == 0) {
		return @"bold";
	}
	if (strcasecmp(name, "i") == 0 || strcasecmp(name, "em") == 0) {
		return @"italic";
	}
	if ((name[0] == 'h' || name[0] == 'H') && name[1] >= '1' && name[1] <= '6' && name[2] == 0) {
		*value = [NSString stringWithFormat: @"%c", name[1]];
		return @"heading";
	}
	if (strcasecmp(name, "blockquote") == 0) {
		return @"quote";
	}
	if (strcasecmp(name, "table") == 0) {
		return @"table";	/* its cells in columns, a tab between them */
	}
	if (strcasecmp(name, "a") == 0) {
		xmlChar *href = xmlGetProp(n, (const xmlChar *)"href");
		NSString *u = href ? [NSString stringWithUTF8String: (const char *)href] : nil;
		xmlFree(href);
		u = [u stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
		NSString *lower = [u lowercaseString];
		/* the web and mail addresses only: no scripts, no anchors in the page */
		if ([lower hasPrefix: @"http://"] || [lower hasPrefix: @"https://"] || [lower hasPrefix: @"mailto:"]) {
			*value = u;
			return @"link";
		}
	}
	return nil;
}

/* a list item's mark: its number in an ordered list (from the list's start), else a bullet */
static NSString *
list_marker(xmlNode *li)
{
	xmlNode *list = li->parent;
	if (list == NULL || list->name == NULL || strcasecmp((const char *)list->name, "ol") != 0) {
		return @"\u2022 ";
	}
	long number = 1;
	xmlChar *start = xmlGetProp(list, (const xmlChar *)"start");
	if (start != NULL) {
		number = strtol((const char *)start, NULL, 10);
		xmlFree(start);
	}
	xmlNode *s;
	for (s = list->children; s != NULL && s != li; s = s->next) {
		if (s->type == XML_ELEMENT_NODE && strcasecmp((const char *)s->name, "li") == 0) {
			number++;
		}
	}
	return [NSString stringWithFormat: @"%ld. ", number];
}

static void
html_walk(xmlNode *n, NSMutableString *out, BOOL pre, NSMutableArray *runs)
{
	for (; n != NULL; n = n->next) {
		if (n->type == XML_TEXT_NODE || n->type == XML_CDATA_SECTION_NODE) {
			NSString *t = [NSString stringWithUTF8String: (const char *)(n->content ? n->content : (xmlChar *)"")];
			if (t == nil)
				continue;
			if (pre) {
				[out appendString: t];
				continue;
			}
			/* collapse runs of white space to one space; none at the start of a line */
			NSArray *words = [t componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
			NSEnumerator *e = [words objectEnumerator];
			NSString *w;
			BOOL lead = [t length] > 0 && [[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember: [t characterAtIndex: 0]];
			BOOL first = YES;
			while ((w = [e nextObject]) != nil) {
				if ([w length] == 0)
					continue;
				unichar last = [out length] ? [out characterAtIndex: [out length] - 1] : '\n';
				if ((!first || lead) && last != '\n' && last != ' ')
					[out appendString: @" "];
				[out appendString: [w stringByReplacingOccurrencesOfString: @" " withString: @" "]];
				first = NO;
			}
			if ([t length] > 0 && [[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember: [t characterAtIndex: [t length] - 1]] &&
			    [out length] > 0 && [out characterAtIndex: [out length] - 1] != '\n')
				[out appendString: @" "];
			continue;
		}
		if (n->type != XML_ELEMENT_NODE)
			continue;
		const char *name = (const char *)n->name;
		if (strcasecmp(name, "head") == 0 || strcasecmp(name, "script") == 0 || strcasecmp(name, "style") == 0 ||
		    strcasecmp(name, "title") == 0 || strcasecmp(name, "noscript") == 0)
			continue;
		if (strcasecmp(name, "br") == 0) {
			[out appendString: @"\n"];
			continue;
		}
		if (strcasecmp(name, "hr") == 0) {
			newline(out, 1, runs);
			[out appendString: @"――――――――――――――――\n"];
			continue;
		}
		if (strcasecmp(name, "img") == 0) {
			xmlChar *alt = xmlGetProp(n, (const xmlChar *)"alt");
			if (alt != NULL && *alt) {
				NSString *a = [NSString stringWithUTF8String: (const char *)alt];
				if ([a length] > 0 && [a length] < 80)
					[out appendFormat: @"[%@]", a];
			}
			xmlFree(alt);
			continue;
		}
		BOOL block = is_block(name);
		BOOL para = strcasecmp(name, "p") == 0 || (name[0] == 'h' && name[1] >= '1' && name[1] <= '6' && name[2] == 0) ||
		    strcasecmp(name, "blockquote") == 0;
		if (block)
			newline(out, para ? 2 : 1, runs);
		if (strcasecmp(name, "li") == 0) {
			newline(out, 1, runs);
			[out appendString: list_marker(n)];
		}
		if ((strcasecmp(name, "td") == 0 || strcasecmp(name, "th") == 0) && [out length] > 0 &&
		    [out characterAtIndex: [out length] - 1] != '\n') {
			/* a tab, which the viewer sets where the column starts; a space the cell's text may end with goes */
			while ([out hasSuffix: @" "]) {
				[out deleteCharactersInRange: NSMakeRange([out length] - 1, 1)];
			}
			[out appendString: @"\t"];
		}
		NSString *value = nil, *kind = runs ? style_of(n, &value) : nil;
		NSMutableDictionary *run = nil;
		if (kind != nil) {
			run = [NSMutableDictionary dictionaryWithObjectsAndKeys: kind, @"Kind",
			    [NSNumber numberWithUnsignedInteger: [out length]], @"S", value, @"Value", nil];
			[runs addObject: run];
		}
		html_walk(n->children, out, pre || strcasecmp(name, "pre") == 0, runs);
		[run setObject: [NSNumber numberWithUnsignedInteger: [out length]] forKey: @"E"];
		if (block || strcasecmp(name, "li") == 0)
			newline(out, para ? 2 : 1, runs);
	}
}

/* The HTML as text, and with runs the style runs in it (each Kind, Value and Range in the text returned). The clean-up
 * (no spaces at line starts or ends, at most one blank line in a row) keeps a map of where each character went, so the
 * runs move with the text. */
static NSString *
html_to_text_runs(NSString *html, NSMutableArray *runs)
{
	NSData *d = [html dataUsingEncoding: NSUTF8StringEncoding];
	htmlDocPtr doc = htmlReadMemory([d bytes], (int)[d length], NULL, "UTF-8",
	    HTML_PARSE_RECOVER | HTML_PARSE_NOERROR | HTML_PARSE_NOWARNING | HTML_PARSE_NONET);
	NSMutableString *out = [NSMutableString string];
	if (doc == NULL)
		return html;
	NSMutableArray *raw = runs ? [NSMutableArray array] : nil;
	html_walk(xmlDocGetRootElement(doc), out, NO, raw);
	xmlFreeDoc(doc);
	NSUInteger n = [out length], i;
	NSUInteger *map = malloc((n + 1) * sizeof(NSUInteger));
	if (map == NULL)
		return out;
	NSMutableString *clean = [NSMutableString string];
	NSCharacterSet *ws = [NSCharacterSet whitespaceCharacterSet];
	NSUInteger start = 0;
	int blanks = 0;
	BOOL any = NO;
	while (start <= n) {
		NSUInteger end = start;
		while (end < n && [out characterAtIndex: end] != '\n')
			end++;
		NSUInteger ts = start, te = end;
		while (ts < te && [ws characterIsMember: [out characterAtIndex: ts]])
			ts++;
		while (te > ts && [ws characterIsMember: [out characterAtIndex: te - 1]])
			te--;
		BOOL keep = YES;
		if (te == ts) {
			if (++blanks > 1 || !any)
				keep = NO;
		} else {
			blanks = 0;
		}
		if (keep && any) {
			[clean appendString: @"\n"];
		}
		for (i = start; i < ts; i++)
			map[i] = [clean length];
		if (keep) {
			for (i = ts; i < te; i++)
				map[i] = [clean length] + (i - ts);
			[clean appendString: [out substringWithRange: NSMakeRange(ts, te - ts)]];
			any = YES;
		}
		for (i = te; i <= end && i <= n; i++)
			map[i] = [clean length];
		start = end + 1;
	}
	/* no blank lines at the end */
	while ([clean length] > 0 && [clean characterAtIndex: [clean length] - 1] == '\n')
		[clean deleteCharactersInRange: NSMakeRange([clean length] - 1, 1)];
	NSEnumerator *e = [raw objectEnumerator];
	NSDictionary *r;
	while ((r = [e nextObject]) != nil) {
		NSUInteger s0 = MIN([[r objectForKey: @"S"] unsignedIntegerValue], n);
		NSUInteger e0 = MIN([[r objectForKey: @"E"] unsignedIntegerValue], n);
		NSUInteger s1 = MIN(map[s0], [clean length]), e1 = MIN(map[e0], [clean length]);
		if (e1 > s1) {
			NSMutableDictionary *o = [NSMutableDictionary dictionaryWithObjectsAndKeys: [r objectForKey: @"Kind"], @"Kind",
			    [NSValue valueWithRange: NSMakeRange(s1, e1 - s1)], @"Range", nil];
			if ([r objectForKey: @"Value"])
				[o setObject: [r objectForKey: @"Value"] forKey: @"Value"];
			[runs addObject: o];
		}
	}
	free(map);
	return clean;
}

static NSString *
html_to_text(NSString *html)
{
	return html_to_text_runs(html, nil);
}

NSArray *
MailHTMLStyleRuns(NSString *html, NSString **text)
{
	NSMutableArray *runs = [NSMutableArray array];
	NSString *t = html_to_text_runs(html ? html : @"", runs);
	if (text != NULL)
		*text = t;
	return runs;
}

/* ---- parsing ---- */

static NSData *
decode_part(struct mailmime *m)
{
	struct mailmime_data *d = m->mm_data.mm_single;
	char *out = NULL;
	size_t idx = 0, outlen = 0;
	NSData *r;
	if (d == NULL || d->dt_type != MAILMIME_DATA_TEXT)
		return [NSData data];
	if (!d->dt_encoded)
		return [NSData dataWithBytes: d->dt_data.dt_text.dt_data length: d->dt_data.dt_text.dt_length];
	if (mailmime_part_parse(d->dt_data.dt_text.dt_data, d->dt_data.dt_text.dt_length, &idx, d->dt_encoding, &out, &outlen) != MAILIMF_NO_ERROR)
		return [NSData dataWithBytes: d->dt_data.dt_text.dt_data length: d->dt_data.dt_text.dt_length];
	r = [NSData dataWithBytes: out length: outlen];
	mailmime_decoded_part_free(out);
	return r;
}

static NSString *
text_of(NSData *bytes, const char *charset)
{
	NSString *s = nil;
	char *conv = NULL;
	if (charset != NULL && strcasecmp(charset, "utf-8") != 0 && strcasecmp(charset, "us-ascii") != 0 &&
	    charconv("utf-8", charset, [bytes bytes], [bytes length], &conv) == MAIL_CHARCONV_NO_ERROR && conv != NULL) {
		s = [NSString stringWithUTF8String: conv];
		charconv_buffer_free(conv);
	}
	if (s == nil)
		s = [[[NSString alloc] initWithData: bytes encoding: NSUTF8StringEncoding] autorelease];
	if (s == nil)
		s = [[[NSString alloc] initWithData: bytes encoding: NSWindowsCP1252StringEncoding] autorelease];
	if (s == nil)
		s = [[[NSString alloc] initWithData: bytes encoding: NSISOLatin1StringEncoding] autorelease];
	return [s stringByReplacingOccurrencesOfString: @"\r\n" withString: @"\n"];
}

/* a parameter of a Content-Type ("format", "delsp"), NULL when it has none */
static const char *
content_param(struct mailmime_content *ct, const char *name)
{
	clistiter *it;
	if (ct == NULL || ct->ct_parameters == NULL) {
		return NULL;
	}
	for (it = clist_begin(ct->ct_parameters); it != NULL; it = clist_next(it)) {
		struct mailmime_parameter *p = clist_content(it);
		if (p->pa_name != NULL && strcasecmp(p->pa_name, name) == 0) {
			return p->pa_value;
		}
	}
	return NULL;
}

static NSString *
content_type(struct mailmime_content *ct)
{
	const char *type = "application";
	if (ct == NULL || ct->ct_type == NULL)
		return @"text/plain";
	if (ct->ct_type->tp_type == MAILMIME_TYPE_DISCRETE_TYPE && ct->ct_type->tp_data.tp_discrete_type) {
		switch (ct->ct_type->tp_data.tp_discrete_type->dt_type) {
		case MAILMIME_DISCRETE_TYPE_TEXT: type = "text"; break;
		case MAILMIME_DISCRETE_TYPE_IMAGE: type = "image"; break;
		case MAILMIME_DISCRETE_TYPE_AUDIO: type = "audio"; break;
		case MAILMIME_DISCRETE_TYPE_VIDEO: type = "video"; break;
		case MAILMIME_DISCRETE_TYPE_APPLICATION: type = "application"; break;
		default: type = ct->ct_type->tp_data.tp_discrete_type->dt_extension ? ct->ct_type->tp_data.tp_discrete_type->dt_extension : "application";
		}
	} else if (ct->ct_type->tp_type == MAILMIME_TYPE_COMPOSITE_TYPE && ct->ct_type->tp_data.tp_composite_type) {
		type = ct->ct_type->tp_data.tp_composite_type->ct_type == MAILMIME_COMPOSITE_TYPE_MESSAGE ? "message" : "multipart";
	}
	return [[NSString stringWithFormat: @"%s/%s", type, ct->ct_subtype ? ct->ct_subtype : "octet-stream"] lowercaseString];
}

@implementation MailParsedMessage

- (void) dealloc
{
	[body release]; [attachments release]; [messageId release]; [references release]; [inReplyTo release]; [bcc release]; [replyTo release];
	free(forcedCharset);
	[htmlSource release]; [inlineParts release]; [listUnsubscribe release];
	[super dealloc];
}

- (void) addText: (NSString *)t html: (BOOL)isHTML
{
	if (isHTML) {
		if ([t length]) {	/* the source too, for a web view */
			NSString *src = htmlSource ? [NSString stringWithFormat: @"%@\n%@", htmlSource, t] : t;
			ASSIGN(htmlSource, src);
		}
		t = html_to_text(t);
		html = YES;
	}
	if ([t length] == 0)
		return;
	if (body == nil)
		body = [t retain];
	else {
		NSString *b = [NSString stringWithFormat: @"%@\n\n%@", body, t];
		ASSIGN(body, b);
	}
}

/* in multipart/alternative: the part to show (plain or HTML as preferred, else the last one we can read) */
static struct mailmime *
choose_alternative(struct mailmime *m, BOOL plain)
{
	struct mailmime *best = NULL, *other = NULL;
	clistiter *it;
	for (it = clist_begin(m->mm_data.mm_multipart.mm_mp_list); it != NULL; it = clist_next(it)) {
		struct mailmime *c = clist_content(it);
		NSString *t = content_type(c->mm_content_type);
		BOOL isPlain = [t isEqualToString: @"text/plain"];
		BOOL isHTML = [t isEqualToString: @"text/html"] || [t isEqualToString: @"multipart/related"] ||
		    [t isEqualToString: @"multipart/mixed"];
		if ((plain && isPlain) || (!plain && isHTML))
			best = c;
		else if (isPlain || isHTML)
			other = c;
	}
	return best ? best : other;
}

- (void) walk: (struct mailmime *)m plain: (BOOL)plain
{
	clistiter *it;
	if (m == NULL)
		return;
	switch (m->mm_type) {
	case MAILMIME_MESSAGE:
		if (m->mm_parent == NULL) {
			[self walk: m->mm_data.mm_message.mm_msg_mime plain: plain];
			return;
		}
		/* a forwarded message inside: offered as a file */
		[attachments addObject: [[[MailAttachment alloc] initWithName: @"message.eml" type: @"message/rfc822"
		    data: [NSData dataWithBytes: m->mm_mime_start length: m->mm_length]] autorelease]];
		return;
	case MAILMIME_MULTIPLE: {
		NSString *t = content_type(m->mm_content_type);
		if ([t isEqualToString: @"multipart/alternative"]) {
			/* formatted when one of the alternatives is HTML, whichever is shown */
			if (choose_alternative(m, NO) != choose_alternative(m, YES)) {
				formatted = YES;
			}
			[self walk: choose_alternative(m, plain) plain: plain];
			return;
		}
		for (it = clist_begin(m->mm_data.mm_multipart.mm_mp_list); it != NULL; it = clist_next(it))
			[self walk: clist_content(it) plain: plain];
		return;
	}
	case MAILMIME_SINGLE: {
		struct mailmime_single_fields sf;
		NSString *t = content_type(m->mm_content_type);
		mailmime_single_fields_init(&sf, m->mm_mime_fields, m->mm_content_type);
		const char *fname = sf.fld_disposition_filename ? sf.fld_disposition_filename : sf.fld_content_name;
		BOOL attached = sf.fld_disposition && sf.fld_disposition->dsp_type &&
		    sf.fld_disposition->dsp_type->dsp_type == MAILMIME_DISPOSITION_TYPE_ATTACHMENT;
		BOOL isText = [t isEqualToString: @"text/plain"] || [t isEqualToString: @"text/html"];
		if (isText && !attached && fname == NULL) {
			NSString *text = text_of(decode_part(m), forcedCharset ? forcedCharset : sf.fld_content_charset);
			const char *format = content_param(m->mm_content_type, "format");
			if ([t isEqualToString: @"text/plain"] && format != NULL && strcasecmp(format, "flowed") == 0) {
				const char *delsp = content_param(m->mm_content_type, "delsp");
				text = MailUnflowedText(text, delsp != NULL && strcasecmp(delsp, "yes") == 0);
			}
			[self addText: text html: [t isEqualToString: @"text/html"]];
			return;
		}
		/* inline images of an HTML body (Content-ID, no name): not files, but kept for the web view's cid: URLs */
		if (!attached && sf.fld_id != NULL && [t hasPrefix: @"image/"]) {
			if (inlineParts == nil)
				inlineParts = [[NSMutableDictionary alloc] init];
			[inlineParts setObject: [[[MailAttachment alloc] initWithName: @"" type: t data: decode_part(m)] autorelease]
			    forKey: [NSString stringWithUTF8String: sf.fld_id]];
			return;
		}
		NSString *name = fname ? MailDecodeHeader(fname) : nil;
		if ([name length] == 0)
			name = [t hasPrefix: @"text/"] ? @"Attachment.txt" : @"Attachment";
		name = [name lastPathComponent];	/* never a path */
		[attachments addObject: [[[MailAttachment alloc] initWithName: name type: t data: decode_part(m)] autorelease]];
		return;
	}
	}
}

static NSString *
msgid_string(const char *s)
{
	return s ? [NSString stringWithFormat: @"<%s>", s] : nil;
}

/* "Name <addr>, addr, ..." from a parsed address list (groups flattened) */
static NSString *
format_imf_list(struct mailimf_address_list *l)
{
	NSMutableArray *out = [NSMutableArray array];
	clistiter *it;
	if (l == NULL)
		return @"";
	for (it = clist_begin(l->ad_list); it != NULL; it = clist_next(it)) {
		struct mailimf_address *a = clist_content(it);
		clist *mbs = NULL;
		clistiter *mi;
		if (a->ad_type == MAILIMF_ADDRESS_MAILBOX) {
			mbs = clist_new();
			clist_append(mbs, a->ad_data.ad_mailbox);
		} else if (a->ad_data.ad_group && a->ad_data.ad_group->grp_mb_list)
			mbs = a->ad_data.ad_group->grp_mb_list->mb_list;
		for (mi = mbs ? clist_begin(mbs) : NULL; mi != NULL; mi = clist_next(mi)) {
			struct mailimf_mailbox *mb = clist_content(mi);
			NSString *addr = mb->mb_addr_spec ? [NSString stringWithUTF8String: mb->mb_addr_spec] : @"";
			NSString *name = MailDecodeHeader(mb->mb_display_name);
			[out addObject: [name length] ? [NSString stringWithFormat: @"%@ <%@>", name, addr] : addr];
		}
		if (a->ad_type == MAILIMF_ADDRESS_MAILBOX)
			clist_free(mbs);
	}
	return [out componentsJoinedByString: @", "];
}

+ (MailParsedMessage *) parseData: (NSData *)raw preferPlainText: (BOOL)plain
{
	return [self parseData: raw preferPlainText: plain charset: nil];
}

/* "1 (Highest)", "2", "5 (Lowest)": the number is what counts, 3 and anything else normal */
static int
priority_of_x_priority(NSString *v)
{
	NSString *t = [v stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if ([t length] == 0) {
		return MailPriorityNormal;
	}
	switch ([t characterAtIndex: 0]) {
	case '1':
	case '2':
		return MailPriorityHigh;
	case '4':
	case '5':
		return MailPriorityLow;
	default:
		return MailPriorityNormal;
	}
}

static int
priority_of_importance(NSString *v)
{
	NSString *t = [[v stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
	if ([t isEqualToString: @"high"]) {
		return MailPriorityHigh;
	}
	if ([t isEqualToString: @"low"]) {
		return MailPriorityLow;
	}
	return MailPriorityNormal;
}

+ (MailParsedMessage *) parseData: (NSData *)raw preferPlainText: (BOOL)plain charset: (NSString *)charset
{
	struct mailmime *mime = NULL;
	size_t idx = 0;
	if (raw == nil || mailmime_parse([raw bytes], [raw length], &idx, &mime) != MAILIMF_NO_ERROR || mime == NULL)
		return nil;
	MailParsedMessage *p = [[[MailParsedMessage alloc] init] autorelease];
	p->attachments = [[NSMutableArray alloc] init];
	if ([charset length] > 0) {
		p->forcedCharset = strdup([charset UTF8String]);
	}
	[p walk: mime plain: plain];
	if (p->body == nil)
		p->body = [@"" retain];
	/* Message-ID and References, for replies */
	if (mime->mm_type == MAILMIME_MESSAGE && mime->mm_data.mm_message.mm_fields) {
		clistiter *it;
		for (it = clist_begin(mime->mm_data.mm_message.mm_fields->fld_list); it != NULL; it = clist_next(it)) {
			struct mailimf_field *f = clist_content(it);
			if (f->fld_type == MAILIMF_FIELD_MESSAGE_ID && f->fld_data.fld_message_id)
				ASSIGN(p->messageId, msgid_string(f->fld_data.fld_message_id->mid_value));
			else if (f->fld_type == MAILIMF_FIELD_REFERENCES && f->fld_data.fld_references) {
				NSMutableArray *refs = [NSMutableArray array];
				clistiter *ri;
				for (ri = clist_begin(f->fld_data.fld_references->mid_list); ri != NULL; ri = clist_next(ri))
					[refs addObject: msgid_string(clist_content(ri))];
				ASSIGN(p->references, refs);
			} else if (f->fld_type == MAILIMF_FIELD_IN_REPLY_TO && f->fld_data.fld_in_reply_to &&
			           clist_begin(f->fld_data.fld_in_reply_to->mid_list))
				ASSIGN(p->inReplyTo, msgid_string(clist_content(clist_begin(f->fld_data.fld_in_reply_to->mid_list))));
			else if (f->fld_type == MAILIMF_FIELD_OPTIONAL_FIELD && f->fld_data.fld_optional_field &&
			         f->fld_data.fld_optional_field->fld_name && f->fld_data.fld_optional_field->fld_value) {
				const char *n = f->fld_data.fld_optional_field->fld_name;
				NSString *v = [[[NSString alloc] initWithUTF8String: f->fld_data.fld_optional_field->fld_value] autorelease];
				if (strcasecmp(n, "List-Unsubscribe") == 0)
					ASSIGN(p->listUnsubscribe, v);
				else if (strcasecmp(n, "List-Unsubscribe-Post") == 0)
					p->oneClick = [[v lowercaseString] rangeOfString: @"list-unsubscribe=one-click"].location != NSNotFound;
				else if (strcasecmp(n, "X-Priority") == 0)
					p->priority = priority_of_x_priority(v);
				else if (strcasecmp(n, "Importance") == 0 && p->priority == MailPriorityNormal)
					/* X-Priority, when there is one, says it more exactly: Importance only where it is missing */
					p->priority = priority_of_importance(v);
			}
			else if (f->fld_type == MAILIMF_FIELD_BCC && f->fld_data.fld_bcc)
				ASSIGN(p->bcc, format_imf_list(f->fld_data.fld_bcc->bcc_addr_list));
			else if (f->fld_type == MAILIMF_FIELD_REPLY_TO && f->fld_data.fld_reply_to)
				ASSIGN(p->replyTo, format_imf_list(f->fld_data.fld_reply_to->rt_addr_list));
		}
	}
	mailmime_free(mime);
	return p;
}

- (NSString *) body { return body; }
- (NSString *) htmlSource { return htmlSource; }

/* the <...> entries of List-Unsubscribe */
- (NSArray *) unsubscribeTargets
{
	NSMutableArray *r = [NSMutableArray array];
	NSScanner *sc = [NSScanner scannerWithString: listUnsubscribe ? listUnsubscribe : @""];
	while (![sc isAtEnd]) {
		NSString *u = nil;
		[sc scanUpToString: @"<" intoString: NULL];
		if (![sc scanString: @"<" intoString: NULL] || ![sc scanUpToString: @">" intoString: &u])
			break;
		[sc scanString: @">" intoString: NULL];
		u = [u stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
		if ([u length])
			[r addObject: u];
	}
	return r;
}

- (NSString *) unsubscribeURL
{
	NSEnumerator *e = [[self unsubscribeTargets] objectEnumerator];
	NSString *u;
	while ((u = [e nextObject]) != nil)
		if ([[u lowercaseString] hasPrefix: @"https:"])
			return u;
	return nil;
}

- (NSString *) unsubscribeMailto
{
	NSEnumerator *e = [[self unsubscribeTargets] objectEnumerator];
	NSString *u;
	while ((u = [e nextObject]) != nil)
		if ([[u lowercaseString] hasPrefix: @"mailto:"])
			return u;
	return nil;
}

- (BOOL) unsubscribeOneClick { return oneClick && [self unsubscribeURL] != nil; }
- (NSDictionary *) inlineParts { return inlineParts; }
- (BOOL) bodyWasHTML { return html; }
- (BOOL) isFormatted { return formatted || html; }
- (NSArray *) attachments { return attachments; }
- (NSString *) messageId { return messageId; }
- (NSArray *) references { return references; }
- (NSString *) inReplyTo { return inReplyTo; }
- (NSString *) bcc { return bcc; }
- (NSString *) replyTo { return replyTo; }
- (int) priority { return priority; }

- (NSString *) snippet
{
	NSMutableString *s = [NSMutableString string];
	NSEnumerator *e = [[body componentsSeparatedByString: @"\n"] objectEnumerator];
	NSString *l;
	while ((l = [e nextObject]) != nil && [s length] < 200) {
		l = [l stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
		if ([l length] == 0 || [l hasPrefix: @">"])
			continue;
		/* "On <date>, X wrote:" before a quote ends the new text */
		if ([l hasSuffix: @"wrote:"] && [l hasPrefix: @"On "])
			break;
		if ([s length])
			[s appendString: @" "];
		[s appendString: l];
	}
	return [s length] > 200 ? [s substringToIndex: 200] : s;
}

@end

/* ---- building ---- */

static char *
dup_utf8(NSString *s)
{
	return s ? strdup([s UTF8String]) : NULL;
}

/* "Name <addr>" or "addr" as a mailbox, the name RFC 2047-encoded when needed */
static struct mailimf_mailbox *
make_mailbox(NSString *s)
{
	NSString *addr = MailAddressPart(s);
	NSString *name = nil;
	NSRange lt = [s rangeOfString: @"<" options: NSBackwardsSearch];
	if ([addr rangeOfString: @"@"].location == NSNotFound || [addr rangeOfCharacterFromSet: [NSCharacterSet whitespaceCharacterSet]].location != NSNotFound)
		return NULL;
	if (lt.location != NSNotFound && lt.location > 0) {
		name = [[s substringToIndex: lt.location] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
		if ([name hasPrefix: @"\""] && [name hasSuffix: @"\""] && [name length] >= 2)
			name = [name substringWithRange: NSMakeRange(1, [name length] - 2)];
		if ([name length] == 0)
			name = nil;
	}
	return mailimf_mailbox_new(dup_utf8(MailEncodeHeader(name)), dup_utf8(addr));
}

static struct mailimf_address_list *
make_address_list(NSArray *addrs, BOOL *bad)
{
	struct mailimf_address_list *l;
	NSEnumerator *e = [addrs objectEnumerator];
	NSString *a;
	if ([addrs count] == 0)
		return NULL;
	l = mailimf_address_list_new_empty();
	while ((a = [e nextObject]) != nil) {
		struct mailimf_mailbox *mb = make_mailbox(a);
		if (mb == NULL) {
			*bad = YES;
			continue;
		}
		mailimf_address_list_add(l, mailimf_address_new(MAILIMF_ADDRESS_MAILBOX, mb, NULL));
	}
	return l;
}

/* "<id>" -> "id", which is how libetpan keeps message ids */
static char *
bare_msgid(NSString *s)
{
	s = [s stringByTrimmingCharactersInSet: [NSCharacterSet characterSetWithCharactersInString: @"<> \t"]];
	return [s length] ? dup_utf8(s) : NULL;
}

NSString *
MailMimeTypeForFilename(NSString *name)
{
	static NSDictionary *types;
	if (types == nil)
		types = [[NSDictionary alloc] initWithObjectsAndKeys:
		    @"application/pdf", @"pdf", @"image/png", @"png", @"image/jpeg", @"jpg", @"image/jpeg", @"jpeg",
		    @"image/gif", @"gif", @"image/tiff", @"tiff", @"image/tiff", @"tif", @"image/webp", @"webp",
		    @"image/svg+xml", @"svg", @"text/plain", @"txt", @"text/plain", @"log", @"text/plain", @"md",
		    @"text/html", @"html", @"text/html", @"htm", @"text/csv", @"csv", @"text/calendar", @"ics",
		    @"text/vcard", @"vcf", @"application/zip", @"zip", @"application/gzip", @"gz", @"application/x-tar", @"tar",
		    @"application/json", @"json", @"application/xml", @"xml", @"message/rfc822", @"eml",
		    @"audio/mpeg", @"mp3", @"video/mp4", @"mp4", @"application/msword", @"doc",
		    @"application/vnd.openxmlformats-officedocument.wordprocessingml.document", @"docx",
		    @"application/vnd.ms-excel", @"xls",
		    @"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", @"xlsx",
		    @"application/vnd.openxmlformats-officedocument.presentationml.presentation", @"pptx", nil];
	NSString *t = [types objectForKey: [[name pathExtension] lowercaseString]];
	return t ? t : @"application/octet-stream";
}

NSString *
MailNewMessageID(NSString *fromAddress)
{
	NSString *addr = MailAddressPart(fromAddress ? fromAddress : @"");
	NSRange at = [addr rangeOfString: @"@" options: NSBackwardsSearch];
	NSString *host = at.location != NSNotFound ? [addr substringFromIndex: at.location + 1] : @"mail.local";
	return [NSString stringWithFormat: @"<%@.mail@%@>", [[NSProcessInfo processInfo] globallyUniqueString], host];
}

/* an attachment part: base64, with its file name (RFC 2047-encoded when it is not ASCII, which mail programs read) */
static struct mailmime *
attachment_part(MailAttachment *a)
{
	NSString *type = [[a mimeType] length] ? [a mimeType] : MailMimeTypeForFilename([a filename]);
	struct mailmime_content *ct = mailmime_content_new_with_str([type UTF8String]);
	if (ct == NULL)
		ct = mailmime_content_new_with_str("application/octet-stream");
	NSString *name = MailEncodeHeader([a filename] ? [a filename] : @"Attachment");
	clist_append(ct->ct_parameters, mailmime_param_new_with_data(strdup("name"), dup_utf8(name)));
	struct mailmime_fields *mf = mailmime_fields_new_filename(MAILMIME_DISPOSITION_TYPE_ATTACHMENT, dup_utf8(name),
	    MAILMIME_MECHANISM_BASE64);
	struct mailmime *part = mailmime_new_empty(ct, mf);
	mailmime_set_body_text(part, (char *)[[a data] bytes], [[a data] length]);	/* not copied: a outlives the write */
	return part;
}

/* an inline picture of the HTML: base64, Content-ID, disposition inline */
static struct mailmime *
inline_part(MailAttachment *a)
{
	NSString *type = [[a mimeType] length] ? [a mimeType] : MailMimeTypeForFilename([a filename]);
	struct mailmime_content *ct = mailmime_content_new_with_str([type UTF8String]);
	if (ct == NULL)
		ct = mailmime_content_new_with_str("application/octet-stream");
	NSString *name = MailEncodeHeader([a filename] ? [a filename] : @"image");
	clist_append(ct->ct_parameters, mailmime_param_new_with_data(strdup("name"), dup_utf8(name)));
	struct mailmime_disposition *dsp = mailmime_disposition_new_with_data(MAILMIME_DISPOSITION_TYPE_INLINE, dup_utf8(name),
	    NULL, NULL, NULL, (size_t)-1);
	struct mailmime_fields *mf = mailmime_fields_new_with_data(mailmime_mechanism_new(MAILMIME_MECHANISM_BASE64, NULL),
	    dup_utf8([a contentId]), NULL, dsp, NULL);
	struct mailmime *part = mailmime_new_empty(ct, mf);
	mailmime_set_body_text(part, (char *)[[a data] bytes], [[a data] length]);
	return part;
}

/* the quote depth of a flowed line: the '>' it starts with, no space between them (RFC 3676 4.5) */
static NSUInteger
flowed_depth(NSString *l)
{
	NSUInteger n = 0, len = [l length];
	while (n < len && [l characterAtIndex: n] == '>') {
		n++;
	}
	return n;
}

NSString *
MailFlowedText(NSString *text)
{
	NSArray *lines = [[(text ? text : @"") stringByReplacingOccurrencesOfString: @"\r\n" withString: @"\n"]
	    componentsSeparatedByString: @"\n"];
	NSMutableArray *out = [NSMutableArray arrayWithCapacity: [lines count]];
	NSCharacterSet *space = [NSCharacterSet characterSetWithCharactersInString: @" "];
	NSEnumerator *e = [lines objectEnumerator];
	NSString *l;
	while ((l = [e nextObject]) != nil) {
		/* the signature separator keeps its space: it is the one line that ends in one without flowing */
		if ([l isEqualToString: @"-- "]) {
			[out addObject: l];
			continue;
		}
		NSUInteger depth = flowed_depth(l);
		NSString *prefix = [l substringToIndex: depth];
		NSString *rest = [l substringFromIndex: depth];
		/* a typed line's trailing spaces would read as "this line goes on": a hard break stays hard */
		NSUInteger end = [rest length];
		while (end > 0 && [rest characterAtIndex: end - 1] == ' ') {
			end--;
		}
		rest = [rest substringToIndex: end];
		/* a quote's first space belongs to its marker, as "> " was typed */
		if (depth > 0 && [rest hasPrefix: @" "]) {
			rest = [rest substringFromIndex: 1];
		}
		NSUInteger width = depth + 1;	/* the marker and its space, or a stuffing space */
		NSUInteger limit = width < 60 ? 72 - width : 12;
		do {
			NSString *piece = rest;
			if ([rest length] > limit) {
				/* the last space within the line ends it (and stays, the soft break); a word longer than a
				 * line goes up to its first space whole */
				NSRange r = [rest rangeOfCharacterFromSet: space options: NSBackwardsSearch
				    range: NSMakeRange(0, limit + 1)];
				if (r.location == NSNotFound || r.location == 0) {
					r = [rest rangeOfCharacterFromSet: space options: 0
					    range: NSMakeRange(limit, [rest length] - limit)];
				}
				if (r.location != NSNotFound && r.location > 0 && r.location + 1 < [rest length]) {
					piece = [rest substringToIndex: r.location + 1];
				}
			}
			rest = [rest substringFromIndex: [piece length]];
			/* space-stuffing: a line that starts with a space, '>' or "From " would read as something else; a
			 * quote's space after its marker is that space already */
			NSString *line;
			if (depth > 0) {
				line = [piece length] ? [NSString stringWithFormat: @"%@ %@", prefix, piece] : prefix;
			} else if ([piece hasPrefix: @" "] || [piece hasPrefix: @"From "] || [piece hasPrefix: @">"]) {
				line = [@" " stringByAppendingString: piece];
			} else {
				line = piece;
			}
			[out addObject: line];
		} while ([rest length] > 0);
	}
	return [out componentsJoinedByString: @"\n"];
}

NSString *
MailUnflowedText(NSString *text, BOOL delsp)
{
	NSArray *lines = [[(text ? text : @"") stringByReplacingOccurrencesOfString: @"\r\n" withString: @"\n"]
	    componentsSeparatedByString: @"\n"];
	NSMutableArray *out = [NSMutableArray arrayWithCapacity: [lines count]];
	NSMutableString *para = nil;
	NSUInteger paraDepth = 0;
	NSEnumerator *e = [lines objectEnumerator];
	NSString *l;
	while ((l = [e nextObject]) != nil) {
		NSUInteger depth = flowed_depth(l);
		NSString *rest = [l substringFromIndex: depth];
		if ([rest hasPrefix: @" "]) {
			rest = [rest substringFromIndex: 1];	/* the stuffing space (or the one after the marker) */
		}
		/* a paragraph flows on only at its own depth: a change of depth ends it as if hard */
		if (para != nil && depth != paraDepth) {
			[out addObject: para];
			para = nil;
		}
		BOOL soft = [rest hasSuffix: @" "] && ![rest isEqualToString: @"-- "];
		if (soft && delsp) {
			rest = [rest substringToIndex: [rest length] - 1];
		}
		if (para == nil) {
			para = [NSMutableString string];
			paraDepth = depth;
			if (depth > 0) {
				[para appendString: [[@"" stringByPaddingToLength: depth withString: @">" startingAtIndex: 0]
				    stringByAppendingString: @" "]];
			}
		}
		[para appendString: rest];
		if (!soft) {
			/* "> " with nothing after it is just the marker */
			if (depth > 0 && [rest length] == 0) {
				[para setString: [para stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]];
			}
			[out addObject: para];
			para = nil;
		}
	}
	if (para != nil) {
		[out addObject: para];
	}
	return [out componentsJoinedByString: @"\n"];
}

NSData *
MailQuotedPrintable(NSString *text)
{
	NSData *utf8 = [[(text ? text : @"") stringByReplacingOccurrencesOfString: @"\r\n" withString: @"\n"]
	    dataUsingEncoding: NSUTF8StringEncoding];
	const unsigned char *b = [utf8 bytes];
	NSUInteger n = [utf8 length], i;
	NSMutableData *out = [NSMutableData dataWithCapacity: n + n / 8];
	int col = 0;
	for (i = 0; i < n; i++) {
		unsigned char c = b[i];
		char tok[4];
		int len;
		if (c == '\n') {
			[out appendBytes: "\r\n" length: 2];
			col = 0;
			continue;
		}
		BOOL atEnd = i + 1 == n || b[i + 1] == '\n';
		/* a space or tab is kept as it is except before a line break, where it would be taken for padding */
		if ((c >= 33 && c <= 126 && c != '=') || ((c == ' ' || c == '\t') && !atEnd)) {
			tok[0] = c;
			len = 1;
		} else {
			snprintf(tok, sizeof(tok), "=%02X", c);
			len = 3;
		}
		/* lines of at most 76 characters: a soft break ("=") before the token that would pass them */
		if (col + len > (atEnd ? 76 : 75)) {
			[out appendBytes: "=\r\n" length: 3];
			col = 0;
		}
		[out appendBytes: tok length: len];
		col += len;
	}
	return out;
}

static struct mailmime *
text_part(NSString *mime, NSString *text)
{
	/* encoded here rather than by libetpan, whose encoder writes a space before a line break twice */
	NSData *bytes = MailQuotedPrintable(text);
	struct mailmime_content *ct = mailmime_content_new_with_str([mime UTF8String]);
	clist_append(ct->ct_parameters, mailmime_param_new_with_data(strdup("charset"), strdup("utf-8")));
	struct mailmime *part = mailmime_new_empty(ct, mailmime_fields_new_encoding(MAILMIME_MECHANISM_QUOTED_PRINTABLE));
	/* the bytes must outlive the write: kept by the autorelease pool of the caller */
	part->mm_data.mm_single = mailmime_data_new(MAILMIME_DATA_TEXT, MAILMIME_MECHANISM_QUOTED_PRINTABLE, 1,
	    (char *)[bytes bytes], [bytes length], NULL);
	return part;
}

/* one field of the resent block: mailimf_field_free frees what the union holds for its type */
static void
add_resent(struct mailimf_fields *fields, int type, void *data)
{
	struct mailimf_field *f = calloc(1, sizeof(*f));
	f->fld_type = type;
	switch (type) {
	case MAILIMF_FIELD_RESENT_DATE: f->fld_data.fld_resent_date = data; break;
	case MAILIMF_FIELD_RESENT_FROM: f->fld_data.fld_resent_from = data; break;
	case MAILIMF_FIELD_RESENT_TO: f->fld_data.fld_resent_to = data; break;
	case MAILIMF_FIELD_RESENT_CC: f->fld_data.fld_resent_cc = data; break;
	default: f->fld_data.fld_resent_msg_id = data; break;
	}
	mailimf_fields_add(fields, f);
}

NSData *
MailResentMessage(NSData *raw, NSString *from, NSArray *to, NSArray *cc, NSString *messageId)
{
	BOOL bad = NO;
	struct mailimf_mailbox *fromMb = make_mailbox(from);
	if (raw == nil || fromMb == NULL) {
		if (fromMb != NULL) {
			mailimf_mailbox_free(fromMb);
		}
		return nil;
	}
	struct mailimf_mailbox_list *fromList = mailimf_mailbox_list_new_empty();
	mailimf_mailbox_list_add(fromList, fromMb);
	struct mailimf_address_list *toList = make_address_list(to, &bad);
	struct mailimf_address_list *ccList = make_address_list(cc, &bad);
	char *mid = bare_msgid(messageId ? messageId : MailNewMessageID(from));

	struct mailimf_fields *fields = mailimf_fields_new_empty();
	add_resent(fields, MAILIMF_FIELD_RESENT_DATE, mailimf_orig_date_new(mailimf_get_current_date()));
	add_resent(fields, MAILIMF_FIELD_RESENT_FROM, mailimf_from_new(fromList));
	if (toList != NULL) {
		add_resent(fields, MAILIMF_FIELD_RESENT_TO, mailimf_to_new(toList));
	}
	if (ccList != NULL) {
		add_resent(fields, MAILIMF_FIELD_RESENT_CC, mailimf_cc_new(ccList));
	}
	if (mid != NULL) {
		add_resent(fields, MAILIMF_FIELD_RESENT_MSG_ID, mailimf_message_id_new(mid));
	}
	NSMutableData *out = nil;
	MMAPString *s = mmap_string_new("");
	int col = 0;
	if (!bad && mailimf_fields_write_mem(s, &col, fields) == MAILIMF_NO_ERROR) {
		out = [NSMutableData dataWithBytes: s->str length: s->len];
		[out appendData: raw];
	}
	mmap_string_free(s);
	mailimf_fields_free(fields);
	return out;
}

NSData *
MailMessageWithReplyTo(NSData *raw, NSArray *replyTo)
{
	BOOL bad = NO;
	if (raw == nil || [replyTo count] == 0) {
		return raw;
	}
	struct mailimf_address_list *list = make_address_list(replyTo, &bad);
	if (list == NULL || bad) {
		if (list != NULL) {
			mailimf_address_list_free(list);
		}
		return nil;
	}
	struct mailimf_fields *fields = mailimf_fields_new_empty();
	struct mailimf_field *f = calloc(1, sizeof(*f));
	f->fld_type = MAILIMF_FIELD_REPLY_TO;
	f->fld_data.fld_reply_to = mailimf_reply_to_new(list);
	mailimf_fields_add(fields, f);
	NSMutableData *out = nil;
	MMAPString *s = mmap_string_new("");
	int col = 0;
	if (mailimf_fields_write_mem(s, &col, fields) == MAILIMF_NO_ERROR) {
		out = [NSMutableData dataWithBytes: s->str length: s->len];
		[out appendData: raw];
	}
	mmap_string_free(s);
	mailimf_fields_free(fields);
	return out;
}

int
MailPriorityInHeaders(NSString *headers)
{
	int xp = MailPriorityNormal, imp = MailPriorityNormal;
	NSEnumerator *e = [[headers componentsSeparatedByString: @"\n"] objectEnumerator];
	NSString *line;
	while ((line = [e nextObject]) != nil) {
		NSRange colon = [line rangeOfString: @":"];
		if (colon.location == NSNotFound) {
			continue;
		}
		NSString *name = [[line substringToIndex: colon.location] lowercaseString];
		NSString *value = [line substringFromIndex: NSMaxRange(colon)];
		if ([name isEqualToString: @"x-priority"]) {
			xp = priority_of_x_priority(value);
		} else if ([name isEqualToString: @"importance"]) {
			imp = priority_of_importance(value);
		}
	}
	return xp != MailPriorityNormal ? xp : imp;
}

NSData *
MailMessageWithPriority(NSData *raw, int priority)
{
	if (raw == nil || priority == MailPriorityNormal) {
		return raw;
	}
	/* both spellings, as the readers of the time each looked for one of them */
	const char *h = priority > 0 ? "X-Priority: 2 (High)\r\nImportance: High\r\n" : "X-Priority: 4 (Low)\r\nImportance: Low\r\n";
	NSMutableData *out = [NSMutableData dataWithBytes: h length: strlen(h)];
	[out appendData: raw];
	return out;
}

NSData *
MailMessageWithoutBcc(NSData *raw)
{
	if (raw == nil) {
		return nil;
	}
	const char *b = [raw bytes];
	NSUInteger n = [raw length], i = 0;
	NSMutableData *out = nil;
	BOOL skipping = NO;
	/* the header block only: line by line up to the first empty line, a folded line belonging to the field above */
	while (i < n) {
		NSUInteger end = i;
		while (end < n && b[end] != '\n') {
			end++;
		}
		NSUInteger next = end < n ? end + 1 : n;
		BOOL empty = end == i || (end == i + 1 && b[i] == '\r');
		if (empty) {
			if (out != nil) {
				[out appendBytes: b + i length: n - i];
			}
			break;
		}
		BOOL folded = b[i] == ' ' || b[i] == '\t';
		if (!folded) {
			skipping = next - i > 4 && strncasecmp(b + i, "bcc:", 4) == 0;
		}
		if (skipping && out == nil) {
			out = [NSMutableData dataWithBytes: b length: i];
		} else if (!skipping && out != nil) {
			[out appendBytes: b + i length: next - i];
		}
		i = next;
	}
	return out != nil ? out : raw;
}

/* the parts of m that Remove Attachments takes out, in the order they come: the files the reader lists, not the
 * text, nor the images an HTML body shows */
static void
attached_parts(struct mailmime *m, NSMutableArray *parts)
{
	clistiter *it;
	if (m == NULL) {
		return;
	}
	switch (m->mm_type) {
	case MAILMIME_MESSAGE:
		if (m->mm_parent == NULL) {
			attached_parts(m->mm_data.mm_message.mm_msg_mime, parts);
		} else {
			[parts addObject: [NSValue valueWithPointer: m]];
		}
		return;
	case MAILMIME_MULTIPLE:
		for (it = clist_begin(m->mm_data.mm_multipart.mm_mp_list); it != NULL; it = clist_next(it)) {
			attached_parts(clist_content(it), parts);
		}
		return;
	case MAILMIME_SINGLE: {
		struct mailmime_single_fields sf;
		NSString *t = content_type(m->mm_content_type);
		mailmime_single_fields_init(&sf, m->mm_mime_fields, m->mm_content_type);
		const char *fname = sf.fld_disposition_filename ? sf.fld_disposition_filename : sf.fld_content_name;
		BOOL attached = sf.fld_disposition && sf.fld_disposition->dsp_type &&
		    sf.fld_disposition->dsp_type->dsp_type == MAILMIME_DISPOSITION_TYPE_ATTACHMENT;
		BOOL isText = [t isEqualToString: @"text/plain"] || [t isEqualToString: @"text/html"];
		if ((isText && !attached && fname == NULL) || (!attached && sf.fld_id != NULL && [t hasPrefix: @"image/"])) {
			return;
		}
		/* a file that is the whole message stays: there is no part to put in its place */
		if (m->mm_parent != NULL && m->mm_parent->mm_type == MAILMIME_MULTIPLE) {
			[parts addObject: [NSValue valueWithPointer: m]];
		}
		return;
	}
	}
}

/* the name Remove Attachments gives a part taken out */
static NSString *
attached_name(struct mailmime *m)
{
	if (m->mm_type == MAILMIME_MESSAGE) {
		return @"message.eml";
	}
	struct mailmime_single_fields sf;
	mailmime_single_fields_init(&sf, m->mm_mime_fields, m->mm_content_type);
	const char *fname = sf.fld_disposition_filename ? sf.fld_disposition_filename : sf.fld_content_name;
	NSString *name = fname ? [MailDecodeHeader(fname) lastPathComponent] : nil;
	return [name length] ? name : @"Attachment";
}

NSData *
MailMessageWithoutAttachments(NSData *raw, NSArray **names)
{
	size_t idx = 0;
	struct mailmime *mime = NULL;
	NSMutableArray *parts = [NSMutableArray array], *taken = [NSMutableArray array];
	if (names != NULL) {
		*names = nil;
	}
	if (raw == nil || mailmime_parse([raw bytes], [raw length], &idx, &mime) != MAILIMF_NO_ERROR || mime == NULL) {
		return nil;
	}
	attached_parts(mime, parts);
	NSMutableData *out = nil;
	if ([parts count] > 0) {
		const char *base = [raw bytes];
		size_t at = 0;
		NSEnumerator *e = [parts objectEnumerator];
		NSValue *v;
		out = [NSMutableData data];
		while ((v = [e nextObject]) != nil) {
			struct mailmime *p = [v pointerValue];
			size_t start = (size_t)(p->mm_mime_start - base), end = start + p->mm_length;
			NSString *name = attached_name(p);
			[taken addObject: name];
			[out appendBytes: base + at length: start - at];
			/* the part's headers and body give way to a note in their place, between the same boundaries */
			NSString *note = [NSString stringWithFormat: @"Content-Type: text/plain; charset=utf-8\r\n"
			    "Content-Transfer-Encoding: 8bit\r\n\r\nThe attachment \"%@\" (%@) was removed from this message.",
			    [name stringByReplacingOccurrencesOfString: @"\"" withString: @"'"],
			    MailByteSize(p->mm_type == MAILMIME_MESSAGE ? p->mm_length : [decode_part(p) length])];
			[out appendData: [note dataUsingEncoding: NSUTF8StringEncoding]];
			at = end;
		}
		[out appendBytes: base + at length: [raw length] - at];
	}
	mailmime_free(mime);
	if (names != NULL && out != nil) {
		*names = taken;
	}
	return out;
}

NSData *
MailBuildMessageEx(NSString *from, NSArray *to, NSArray *cc, NSArray *bccHeader, NSString *subject, NSString *body,
    NSString *inReplyTo, NSArray *references, NSArray *attachments, NSString *messageId)
{
	return MailBuildMessageRich(from, to, cc, bccHeader, subject, body, nil, nil, inReplyTo, references, attachments, messageId);
}

NSData *
MailBuildMessageRich(NSString *from, NSArray *to, NSArray *cc, NSArray *bccHeader, NSString *subject, NSString *body,
    NSString *html, NSArray *inlineImages, NSString *inReplyTo, NSArray *references, NSArray *attachments, NSString *messageId)
{
	BOOL bad = NO;
	struct mailimf_mailbox *fromMb = make_mailbox(from);
	if (fromMb == NULL)
		return nil;
	struct mailimf_mailbox_list *fromList = mailimf_mailbox_list_new_empty();
	mailimf_mailbox_list_add(fromList, fromMb);
	struct mailimf_address_list *toList = make_address_list(to, &bad);
	struct mailimf_address_list *ccList = make_address_list(cc, &bad);
	struct mailimf_address_list *bccList = make_address_list(bccHeader, &bad);
	clist *irt = NULL, *refs = NULL;
	char *m;
	if (inReplyTo != nil && (m = bare_msgid(inReplyTo)) != NULL) {
		irt = clist_new();
		clist_append(irt, m);
	}
	if ([references count] > 0) {
		NSEnumerator *e = [references objectEnumerator];
		NSString *r;
		refs = clist_new();
		while ((r = [e nextObject]) != nil)
			if ((m = bare_msgid(r)) != NULL)
				clist_append(refs, m);
	}
	char *mid = messageId ? bare_msgid(messageId) : NULL;
	if (mid == NULL)
		mid = bare_msgid(MailNewMessageID(from));
	struct mailimf_fields *fields = mailimf_fields_new_with_data_all(mailimf_get_current_date(), fromList, NULL, NULL,
	    toList, ccList, bccList, mid, irt, refs,
	    dup_utf8(MailEncodeHeader([subject length] ? subject : @"")));
	mailimf_fields_add(fields, mailimf_field_new_custom(strdup("User-Agent"), strdup("Mail/0.2 (GNUstep)")));

	/* the body: the plain text, or plain text and HTML (with its pictures); files around it */
	/* plain text goes as format=flowed: lines of at most 78 characters that a reader joins again (RFC 3676) */
	struct mailmime *part = text_part(@"text/plain", MailFlowedText(body));
	clist_append(part->mm_content_type->ct_parameters, mailmime_param_new_with_data(strdup("format"), strdup("flowed")));
	if ([html length]) {
		struct mailmime *alt = mailmime_multiple_new("multipart/alternative");
		struct mailmime *hp = text_part(@"text/html", html);
		mailmime_smart_add_part(alt, part);
		if ([inlineImages count]) {
			struct mailmime *rel = mailmime_multiple_new("multipart/related");
			NSEnumerator *ie = [inlineImages objectEnumerator];
			MailAttachment *ia;
			mailmime_smart_add_part(rel, hp);
			while ((ia = [ie nextObject]) != nil)
				mailmime_smart_add_part(rel, inline_part(ia));
			mailmime_smart_add_part(alt, rel);
		} else
			mailmime_smart_add_part(alt, hp);
		part = alt;
	}
	struct mailmime *msg = mailmime_new_message_data(NULL);
	mailmime_set_imf_fields(msg, fields);
	if ([attachments count] == 0)
		mailmime_smart_add_part(msg, part);
	else {
		struct mailmime *mixed = mailmime_multiple_new("multipart/mixed");
		NSEnumerator *e = [attachments objectEnumerator];
		MailAttachment *a;
		mailmime_smart_add_part(mixed, part);
		while ((a = [e nextObject]) != nil)
			mailmime_smart_add_part(mixed, attachment_part(a));
		mailmime_smart_add_part(msg, mixed);
	}

	MMAPString *out = mmap_string_new("");
	int col = 0;
	NSData *r = nil;
	if (mailmime_write_mem(out, &col, msg) == MAILIMF_NO_ERROR)
		r = [NSData dataWithBytes: out->str length: out->len];
	mmap_string_free(out);
	mailmime_free(msg);
	return bad ? nil : r;
}

NSData *
MailBuildMessage(NSString *from, NSArray *to, NSArray *cc, NSString *subject, NSString *body,
    NSString *inReplyTo, NSArray *references)
{
	return MailBuildMessageEx(from, to, cc, nil, subject, body, inReplyTo, references, nil, nil);
}

BOOL
MailHTMLHasRemoteContent(NSString *html)
{
	/* an attribute or CSS value that starts (after any quote) with http:, https: or // -- spaces and case ignored */
	NSString *h = [[[html lowercaseString] componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]]
	    componentsJoinedByString: @""];
	static NSString *keys[] = { @"src=", @"srcset=", @"background=", @"url(", @"@import", @"poster=" };
	NSUInteger n = [h length];
	unsigned i;
	for (i = 0; i < sizeof(keys) / sizeof(keys[0]); i++) {
		NSRange r = NSMakeRange(0, n);
		for (;;) {
			NSRange f = [h rangeOfString: keys[i] options: 0 range: r];
			if (f.location == NSNotFound)
				break;
			NSUInteger at = NSMaxRange(f);
			while (at < n && ([h characterAtIndex: at] == '"' || [h characterAtIndex: at] == '\''))
				at++;
			NSString *rest = [h substringWithRange: NSMakeRange(at, MIN((NSUInteger)8, n - at))];
			if ([rest hasPrefix: @"http:"] || [rest hasPrefix: @"https:"] || [rest hasPrefix: @"//"])
				return YES;
			r = NSMakeRange(at, n - at);
		}
	}
	/* <link rel=stylesheet href=http...> */
	return [h rangeOfString: @"<link"].location != NSNotFound &&
	    ([h rangeOfString: @"href=\"http"].location != NSNotFound || [h rangeOfString: @"href='http"].location != NSNotFound);
}
