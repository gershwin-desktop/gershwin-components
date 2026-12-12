/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_MailMessage.m - reading messages as they come from the server: the
 * text of a plain message, of a quoted-printable one, of one in another
 * character set, and the plain part of an alternative; a message file
 * renamed under its reader when its flags change.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MailMessage.h"
#import "MailUtil.h"

static NSString *
body_of(NSString *raw)
{
	NSData *d = [[raw stringByReplacingOccurrencesOfString: @"\n" withString: @"\r\n"] dataUsingEncoding: NSUTF8StringEncoding];
	MailParsedMessage *p = [MailParsedMessage parseData: d preferPlainText: YES];
	return p ? [p body] : nil;
}

int
main(void)
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	NSString *b;

	START_SET("plain text");
	b = body_of(@"From: Carol <carol@example.net>\nSubject: Report\nMIME-Version: 1.0\n"
	    "Content-Type: text/plain; charset=utf-8\n\nHello,\n\nthe draft is attached.\n");
	PASS(b != nil, "a plain message is read");
	PASS([b rangeOfString: @"the draft is attached."].location != NSNotFound, "its text is the body: %s", [b UTF8String]);
	b = body_of(@"From: a@example.org\nSubject: No type\n\nJust text.\n");
	PASS([b rangeOfString: @"Just text."].location != NSNotFound, "a message without MIME headers has its text: %s", [b UTF8String]);
	END_SET("plain text");

	START_SET("encodings");
	b = body_of(@"From: a@example.org\nMIME-Version: 1.0\nContent-Type: text/plain; charset=utf-8\n"
	    "Content-Transfer-Encoding: quoted-printable\n\nCaf=C3=A9 au lait\n");
	PASS([b rangeOfString: @"Café au lait"].location != NSNotFound, "quoted-printable is decoded: %s", [b UTF8String]);
	b = body_of(@"From: a@example.org\nMIME-Version: 1.0\nContent-Type: text/plain; charset=iso-8859-1\n"
	    "Content-Transfer-Encoding: quoted-printable\n\nGr=FC=DFe\n");
	PASS([b rangeOfString: @"Grüße"].location != NSNotFound, "Latin-1 is converted: %s", [b UTF8String]);
	b = body_of(@"From: a@example.org\nMIME-Version: 1.0\nContent-Type: text/plain; charset=utf-8\n"
	    "Content-Transfer-Encoding: base64\n\nSGVsbG8gd29ybGQ=\n");
	PASS([b rangeOfString: @"Hello world"].location != NSNotFound, "base64 is decoded: %s", [b UTF8String]);
	END_SET("encodings");

	START_SET("alternative");
	b = body_of(@"From: a@example.org\nMIME-Version: 1.0\nContent-Type: multipart/alternative; boundary=\"b1\"\n\n"
	    "--b1\nContent-Type: text/plain; charset=utf-8\n\nPlain words\n"
	    "--b1\nContent-Type: text/html; charset=utf-8\n\n<p>HTML <b>words</b></p>\n--b1--\n");
	PASS([b rangeOfString: @"Plain words"].location != NSNotFound, "the plain part is shown: %s", [b UTF8String]);
	b = body_of(@"From: a@example.org\nMIME-Version: 1.0\nContent-Type: text/html; charset=utf-8\n\n"
	    "<html><body><p>First</p><p>Second &amp; last</p></body></html>\n");
	PASS([b rangeOfString: @"Second & last"].location != NSNotFound, "HTML alone is shown as text: %s", [b UTF8String]);
	END_SET("alternative");

	START_SET("byte search");
	const char *resp = "HTTP/1.1 200 OK\r\nA: b\r\n\r\n{}";
	PASS(MailFindBytes(resp, strlen(resp), "\r\n\r\n", 4) == resp + 21, "the end of the headers is found");
	PASS(MailFindBytes(resp, 10, "\r\n\r\n", 4) == NULL, "not past the length given");
	PASS(MailFindBytes("ab", 2, "abc", 3) == NULL, "a needle longer than the bytes is not found");
	END_SET("byte search");

	START_SET("renamed file");
	NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
	    [NSString stringWithFormat: @"t_MailMessage-%d", (int)getpid()]];
	NSFileManager *fm = [NSFileManager defaultManager];
	[fm createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];
	NSString *unread = [dir stringByAppendingPathComponent: @"100_7.mail:2,"];
	NSString *read = [dir stringByAppendingPathComponent: @"100_7.mail:2,S"];
	[[@"Subject: x\r\n\r\nbody\r\n" dataUsingEncoding: NSUTF8StringEncoding] writeToFile: unread atomically: YES];
	PASS([MailReadMessageFile(unread) length] > 0, "a message file is read");
	[fm moveItemAtPath: unread toPath: read error: NULL];
	PASS([MailReadMessageFile(unread) length] > 0, "it is still read after marking it read renamed it");
	[[@"other" dataUsingEncoding: NSUTF8StringEncoding] writeToFile: [dir stringByAppendingPathComponent: @"100_70.mail:2,"] atomically: YES];
	[fm removeItemAtPath: read error: NULL];
	PASS(MailReadMessageFile(unread) == nil, "a gone message is not mistaken for one whose name begins the same");
	[fm removeItemAtPath: dir error: NULL];
	END_SET("renamed file");

	START_SET("redirect");
	NSData *orig = [@"From: Ivy <ivy@example.org>\r\nSubject: Tickets\r\n\r\nHello\r\n" dataUsingEncoding: NSUTF8StringEncoding];
	NSData *resent = MailResentMessage(orig, @"Alice Example <alice@example.org>",
	    [NSArray arrayWithObject: @"Bob <bob@example.org>"], nil, @"<r1@example.org>");
	NSString *text = [[[NSString alloc] initWithData: resent encoding: NSUTF8StringEncoding] autorelease];
	PASS([text hasPrefix: @"Resent-Date: "], "the resent block comes first, with its date");
	PASS([text rangeOfString: @"\r\nResent-From: Alice Example <alice@example.org>\r\n"].location != NSNotFound,
	    "who redirected it");
	PASS([text rangeOfString: @"\r\nResent-To: Bob <bob@example.org>\r\n"].location != NSNotFound, "to whom");
	PASS([text rangeOfString: @"Resent-Cc"].location == NSNotFound, "no Cc when there is none");
	PASS([text rangeOfString: @"\r\nResent-Message-ID: <r1@example.org>\r\n"].location != NSNotFound, "its own id");
	PASS([text hasSuffix: @"\r\nFrom: Ivy <ivy@example.org>\r\nSubject: Tickets\r\n\r\nHello\r\n"],
	    "the message after it as it came");
	PASS(MailResentMessage(orig, @"Alice", [NSArray arrayWithObject: @"bob@example.org"], nil, nil) == nil,
	    "no message without a sender address");
	PASS(MailResentMessage(orig, @"alice@example.org", [NSArray arrayWithObject: @"not an address"], nil, nil) == nil,
	    "nor with a recipient that cannot be read");
	END_SET("redirect");

	START_SET("reply-to");
	NSData *plain = MailBuildMessage(@"Alice Example <alice@example.org>", [NSArray arrayWithObject: @"bob@example.org"], nil,
	    @"Party", @"Come along", nil, nil);
	NSData *withReply = MailMessageWithReplyTo(plain, [NSArray arrayWithObject: @"Help Desk <help@example.org>"]);
	NSString *rt = [[[NSString alloc] initWithData: withReply encoding: NSUTF8StringEncoding] autorelease];
	PASS([rt hasPrefix: @"Reply-To: Help Desk <help@example.org>\r\n"], "the Reply-To header is written");
	MailParsedMessage *rp = [MailParsedMessage parseData: withReply preferPlainText: YES];
	PASS_EQUAL([rp replyTo], @"Help Desk <help@example.org>", "and read back, as a draft keeps it");
	PASS_EQUAL([rp body], @"Come along", "the text is untouched");
	PASS([[MailParsedMessage parseData: plain preferPlainText: YES] replyTo] == nil, "no Reply-To when none was written");
	PASS(MailMessageWithReplyTo(plain, [NSArray array]) == plain, "an empty Reply-To leaves the message as it is");
	PASS(MailMessageWithReplyTo(plain, [NSArray arrayWithObject: @"not an address"]) == nil,
	    "an address that cannot be read is refused");
	END_SET("reply-to");

	START_SET("priority");
	NSData *plain = MailBuildMessage(@"ann@example.org", [NSArray arrayWithObject: @"bob@example.org"], nil, @"Hi", @"Hello",
	    nil, nil);
	PASS([[MailParsedMessage parseData: plain preferPlainText: YES] priority] == MailPriorityNormal,
	    "a message that says nothing is normal");
	NSData *high = MailMessageWithPriority(plain, MailPriorityHigh);
	NSString *ht = [[[NSString alloc] initWithData: high encoding: NSUTF8StringEncoding] autorelease];
	PASS([ht hasPrefix: @"X-Priority: 2 (High)\r\nImportance: High\r\n"], "high priority is written both ways");
	PASS([[MailParsedMessage parseData: high preferPlainText: YES] priority] == MailPriorityHigh, "and read back");
	NSData *low = MailMessageWithPriority(plain, MailPriorityLow);
	PASS([[MailParsedMessage parseData: low preferPlainText: YES] priority] == MailPriorityLow, "low priority is read back");
	PASS(MailMessageWithPriority(plain, MailPriorityNormal) == plain, "normal leaves the message as it is");
	NSData *x1 = [@"X-Priority: 1 (Highest)\r\nSubject: Hi\r\n\r\nHello\r\n" dataUsingEncoding: NSUTF8StringEncoding];
	PASS([[MailParsedMessage parseData: x1 preferPlainText: YES] priority] == MailPriorityHigh, "X-Priority 1 is high");
	NSData *x5 = [@"X-Priority: 5\r\nSubject: Hi\r\n\r\nHello\r\n" dataUsingEncoding: NSUTF8StringEncoding];
	PASS([[MailParsedMessage parseData: x5 preferPlainText: YES] priority] == MailPriorityLow, "X-Priority 5 is low");
	NSData *imp = [@"Importance: low\r\nSubject: Hi\r\n\r\nHello\r\n" dataUsingEncoding: NSUTF8StringEncoding];
	PASS([[MailParsedMessage parseData: imp preferPlainText: YES] priority] == MailPriorityLow, "Importance alone is read");
	NSData *both = [@"X-Priority: 3\r\nImportance: high\r\nSubject: Hi\r\n\r\nHello\r\n" dataUsingEncoding: NSUTF8StringEncoding];
	PASS([[MailParsedMessage parseData: both preferPlainText: YES] priority] == MailPriorityHigh,
	    "Importance counts when X-Priority says normal");
	PASS(MailPriorityInHeaders(@"References: <a@b>\r\nX-Priority: 1 (Highest)\r\n\r\n") == MailPriorityHigh,
	    "the list's priority is read from the fetched header lines");
	PASS(MailPriorityInHeaders(@"IMPORTANCE: Low\r\n") == MailPriorityLow, "in any case");
	PASS(MailPriorityInHeaders(@"References: <a@b>\r\n") == MailPriorityNormal, "none is normal");
	END_SET("priority");

	START_SET("format");
	NSData *pt = [@"Content-Type: text/plain\r\n\r\nHello\r\n" dataUsingEncoding: NSUTF8StringEncoding];
	PASS(![[MailParsedMessage parseData: pt preferPlainText: YES] isFormatted], "plain text is not formatted");
	NSData *alt = [@"Content-Type: multipart/alternative; boundary=b\r\n\r\n--b\r\nContent-Type: text/plain\r\n\r\nHi\r\n"
	    @"--b\r\nContent-Type: text/html\r\n\r\n<b>Hi</b>\r\n--b--\r\n" dataUsingEncoding: NSUTF8StringEncoding];
	PASS([[MailParsedMessage parseData: alt preferPlainText: YES] isFormatted],
	    "plain beside HTML is formatted, though the plain text is shown");
	NSData *ht = [@"Content-Type: text/html\r\n\r\n<p>Hi</p>\r\n" dataUsingEncoding: NSUTF8StringEncoding];
	PASS([[MailParsedMessage parseData: ht preferPlainText: YES] isFormatted], "HTML alone is formatted");
	END_SET("format");

	START_SET("remove attachments");
	NSData *pdf = [@"%PDF-1.4 not really a document" dataUsingEncoding: NSUTF8StringEncoding];
	NSArray *files = [NSArray arrayWithObjects:
	    [[[MailAttachment alloc] initWithName: @"notes.pdf" type: @"application/pdf" data: pdf] autorelease],
	    [[[MailAttachment alloc] initWithName: @"list.txt" type: @"text/plain"
	        data: [@"eggs" dataUsingEncoding: NSUTF8StringEncoding]] autorelease], nil];
	NSData *with = MailBuildMessageEx(@"ann@example.org", [NSArray arrayWithObject: @"bob@example.org"], nil, nil,
	    @"Papers", @"Here they are", nil, nil, files, @"<papers@example.org>");
	PASS([[[MailParsedMessage parseData: with preferPlainText: YES] attachments] count] == 2, "the message has two files");
	NSArray *gone = nil;
	NSData *without = MailMessageWithoutAttachments(with, &gone);
	MailParsedMessage *wp = [MailParsedMessage parseData: without preferPlainText: YES];
	PASS_EQUAL(gone, ([NSArray arrayWithObjects: @"notes.pdf", @"list.txt", nil]), "both files are named as taken out");
	PASS([[wp attachments] count] == 0, "none is left");
	PASS([[wp body] hasPrefix: @"Here they are"], "the text stays");
	PASS([[wp body] rangeOfString: @"The attachment \"notes.pdf\" (30 bytes) was removed from this message."].location
	    != NSNotFound, "a note says which file was there");
	NSString *wtext = [[[NSString alloc] initWithData: without encoding: NSUTF8StringEncoding] autorelease];
	PASS([wtext rangeOfString: @"Subject: Papers\r\n"].location != NSNotFound, "the headers stay");
	PASS_EQUAL([wp messageId], @"<papers@example.org>", "and so does the Message-ID, which its color goes by");
	PASS([without length] < [with length], "the message is smaller");
	NSData *text = MailBuildMessage(@"ann@example.org", [NSArray arrayWithObject: @"bob@example.org"], nil, @"Hi", @"Hello", nil, nil);
	PASS(MailMessageWithoutAttachments(text, &gone) == nil && gone == nil, "a message without files is left alone");
	const char lone[] = "Content-Type: application/pdf; name=a.pdf\r\nContent-Disposition: attachment; filename=a.pdf\r\n\r\nxx\r\n";
	PASS(MailMessageWithoutAttachments([NSData dataWithBytes: lone length: strlen(lone)], NULL) == nil,
	    "a message that is only a file keeps it");
	END_SET("remove attachments");

	START_SET("text encoding");
	/* KOI8-R bytes of a Russian greeting, the message saying Latin 1 */
	const char koi[] = "Content-Type: text/plain; charset=iso-8859-1\r\n\r\n\xf0\xd2\xc9\xd7\xc5\xd4\r\n";
	NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
	NSData *mislabeled = [NSData dataWithBytes: koi length: strlen(koi)];
	NSString *greeting = [NSString stringWithUTF8String: "\xd0\x9f\xd1\x80\xd0\xb8\xd0\xb2\xd0\xb5\xd1\x82"];
	PASS(![[[[MailParsedMessage parseData: mislabeled preferPlainText: YES] body] stringByTrimmingCharactersInSet: ws]
	    isEqualToString: greeting],
	    "read as it says, the text is wrong");
	PASS_EQUAL([[[MailParsedMessage parseData: mislabeled preferPlainText: YES charset: @"koi8-r"] body]
	    stringByTrimmingCharactersInSet: ws], greeting,
	    "read in the encoding chosen, it is right");
	const char utf[] = "Content-Type: text/plain; charset=iso-8859-1\r\n\r\ncaf\xc3\xa9\r\n";
	NSData *utf8 = [NSData dataWithBytes: utf length: strlen(utf)];
	PASS_EQUAL([[[MailParsedMessage parseData: utf8 preferPlainText: YES charset: @"utf-8"] body] stringByTrimmingCharactersInSet: ws],
	    [NSString stringWithUTF8String: "caf\xc3\xa9"], "UTF-8 chosen for a message that says Latin 1");
	PASS_EQUAL([[MailParsedMessage parseData: utf8 preferPlainText: YES charset: nil] body],
	    [[MailParsedMessage parseData: utf8 preferPlainText: YES] body], "no encoding chosen reads it as it says");
	END_SET("text encoding");

	START_SET("HTML emphasis");
	NSString *page = @"<html><body><h1>Weekly</h1>\n<p>The <b>new release</b> is out, with <i>faster builds</i> and a\n"
	    @"<a href=\"https://example.com/r\">new mail app</a>.</p>\n<blockquote>Be simple.</blockquote>\n"
	    @"<p><a href=\"javascript:x()\">Script</a> <a href=\"#top\">Top</a></p></body></html>";
	NSString *shown = nil;
	NSArray *runs = MailHTMLStyleRuns(page, &shown);
	NSString *htmlMail = [NSString stringWithFormat: @"Content-Type: text/html; charset=utf-8\r\n\r\n%@\r\n", page];
	PASS_EQUAL(shown, [[MailParsedMessage parseData: [htmlMail dataUsingEncoding: NSUTF8StringEncoding] preferPlainText: YES] body],
	    "the runs are on the text the body shows");
	NSMutableDictionary *found = [NSMutableDictionary dictionary];
	NSEnumerator *re = [runs objectEnumerator];
	NSDictionary *run;
	while ((run = [re nextObject]) != nil) {
		NSString *what = [shown substringWithRange: [[run objectForKey: @"Range"] rangeValue]];
		[found setObject: what forKey: [NSString stringWithFormat: @"%@ %@", [run objectForKey: @"Kind"],
		    [run objectForKey: @"Value"] ? [run objectForKey: @"Value"] : @""]];
	}
	PASS_EQUAL([found objectForKey: @"heading 1"], @"Weekly", "a heading with its level");
	PASS_EQUAL([found objectForKey: @"bold "], @"new release", "bold words");
	PASS_EQUAL([found objectForKey: @"italic "], @"faster builds", "italic words");
	PASS_EQUAL([found objectForKey: @"link https://example.com/r"], @"new mail app", "a link on its words");
	PASS_EQUAL([found objectForKey: @"quote "], @"Be simple.", "a quotation");
	PASS([runs count] == 5, "no links for scripts or places in the page");
	NSString *cells = nil;
	NSArray *truns = MailHTMLStyleRuns(@"<p>Order</p><table><tr><td>Keyboard </td><td>1</td><td>$89.00</td></tr>"
	    @"<tr><td>Lamp</td><td></td><td>$34.50</td></tr></table>", &cells);
	PASS_EQUAL(cells, @"Order\n\nKeyboard\t1\t$89.00\nLamp\t\t$34.50", "a table's cells with a tab between them, a row a line");
	PASS([truns count] == 1 && [[[truns objectAtIndex: 0] objectForKey: @"Kind"] isEqualToString: @"table"] &&
	    [cells substringWithRange: [[[truns objectAtIndex: 0] objectForKey: @"Range"] rangeValue]] != nil &&
	    [[cells substringWithRange: [[[truns objectAtIndex: 0] objectForKey: @"Range"] rangeValue]] hasPrefix: @"Keyboard"],
	    "and a run for the table, which the viewer lines up in columns");
	NSString *lists = nil;
	MailHTMLStyleRuns(@"<ol><li>Open</li><li>Read</li></ol><ol start=\"7\"><li>Seven</li></ol><ul><li>Dot</li></ul>", &lists);
	PASS_EQUAL(lists, @"1. Open\n2. Read\n7. Seven\n\u2022 Dot", "ordered lists are numbered from their start, others get bullets");
	END_SET("HTML emphasis");

	START_SET("file names");
	PASS_EQUAL(MailFileNameForSubject(@"Re: Q3/Q4 report"), @"Re- Q3-Q4 report", "no slashes or colons in the name");
	PASS_EQUAL(MailFileNameForSubject(@"..hidden"), @"hidden", "never a hidden file");
	PASS_EQUAL(MailFileNameForSubject(@"  \t "), @"Message", "an empty subject is a message");
	PASS_EQUAL(MailFileNameForSubject(nil), @"Message", "and so is none");
	PASS([MailFileNameForSubject([@"" stringByPaddingToLength: 300 withString: @"a" startingAtIndex: 0]) length] == 100,
	    "a long subject is cut short");
	END_SET("file names");

	START_SET("bcc");
	NSData *full = MailBuildMessageEx(@"Alice <alice@example.org>", [NSArray arrayWithObject: @"bob@example.org"], nil,
	    [NSArray arrayWithObjects: @"Carol <carol@example.net>", @"dana@example.org", nil], @"Hi", @"Bcc: not a header\n",
	    nil, nil, nil, nil);
	PASS([[[MailParsedMessage parseData: full preferPlainText: YES] bcc] rangeOfString: @"carol@example.net"].location
	    != NSNotFound, "the message kept for Sent has its Bcc");
	NSData *sent = MailMessageWithoutBcc(full);
	NSString *st = [[[NSString alloc] initWithData: sent encoding: NSUTF8StringEncoding] autorelease];
	NSRange blank = [st rangeOfString: @"\r\n\r\n"];
	PASS(blank.location != NSNotFound && [[st substringToIndex: blank.location] rangeOfString: @"Bcc:"
	    options: NSCaseInsensitiveSearch].location == NSNotFound, "the recipients get no Bcc header");
	PASS([[MailParsedMessage parseData: sent preferPlainText: YES] bcc] == nil, "and none is read from it");
	PASS([st rangeOfString: @"Bcc: not a header"].location != NSNotFound, "the body is left as it is");
	PASS([st rangeOfString: @"Subject: Hi\r\n"].location != NSNotFound && [st rangeOfString: @"To: bob@example.org"].location
	    != NSNotFound, "the other headers stay");
	NSData *folded = [@"From: a@b\r\nBCC: one@example.org,\r\n two@example.org\r\nSubject: S\r\n\r\nBody\r\n"
	    dataUsingEncoding: NSUTF8StringEncoding];
	PASS([[[[NSString alloc] initWithData: MailMessageWithoutBcc(folded) encoding: NSUTF8StringEncoding] autorelease]
	    isEqualToString: @"From: a@b\r\nSubject: S\r\n\r\nBody\r\n"], "a folded Bcc goes whole, in any case");
	NSData *none = [@"From: a@b\r\n\r\nBcc: x@y\r\n" dataUsingEncoding: NSUTF8StringEncoding];
	PASS(MailMessageWithoutBcc(none) == none, "a message without Bcc is left as it is");
	END_SET("bcc");

	START_SET("format=flowed");
	NSString *para = @"This paragraph is long enough that it has to be wrapped into several lines when the message goes out, as nobody types line breaks.";
	NSString *fl = MailFlowedText(para);
	NSArray *fls = [fl componentsSeparatedByString: @"\n"];
	BOOL short72 = YES, softAll = YES;
	NSUInteger i;
	for (i = 0; i < [fls count]; i++) {
		NSString *x = [fls objectAtIndex: i];
		if ([x length] > 72) {
			short72 = NO;
		}
		if (i + 1 < [fls count] && ![x hasSuffix: @" "]) {
			softAll = NO;
		}
	}
	PASS([fls count] > 1 && short72, "a long paragraph is wrapped at 72 characters");
	PASS(softAll && ![[fls lastObject] hasSuffix: @" "], "every break in it is soft, its end is hard");
	PASS([MailUnflowedText(fl, NO) isEqualToString: para], "and it reads as the paragraph again");
	PASS([MailFlowedText(@"one   \ntwo") isEqualToString: @"one\ntwo"], "a typed line break stays hard");
	PASS([MailFlowedText(@"From here\n leading") isEqualToString: @" From here\n  leading"],
	    "lines starting with From or a space are space-stuffed");
	PASS([MailUnflowedText(@" From here\n  leading", NO) isEqualToString: @"From here\n leading"], "and unstuffed when read");
	PASS([MailFlowedText(@"-- \nJane") isEqualToString: @"-- \nJane"], "the signature separator keeps its space");
	PASS([MailUnflowedText(@"-- \nJane", NO) isEqualToString: @"-- \nJane"], "and does not flow into the signature");
	NSString *q = [@"> " stringByAppendingString: para];
	NSArray *qs = [MailFlowedText(q) componentsSeparatedByString: @"\n"];
	BOOL allQuoted = YES;
	for (i = 0; i < [qs count]; i++) {
		if (![[qs objectAtIndex: i] hasPrefix: @"> "] || [[qs objectAtIndex: i] length] > 72) {
			allQuoted = NO;
		}
	}
	PASS([qs count] > 1 && allQuoted, "a long quoted line is wrapped with the quote on every piece");
	PASS([MailUnflowedText(MailFlowedText(q), NO) isEqualToString: q], "and reads as one quoted line");
	PASS([MailUnflowedText(MailFlowedText(@">> deep\n> less\n>\nmine"), NO) isEqualToString: @">> deep\n> less\n>\nmine"],
	    "quote depths and an empty quote line survive");
	PASS([MailUnflowedText(@"> one \nnot quoted", NO) isEqualToString: @"> one \nnot quoted"],
	    "a change of quote depth ends a paragraph");
	PASS([MailUnflowedText(@"Gr\u00fc \n\u00dfe", YES) isEqualToString: @"Gr\u00fc\u00dfe"], "DelSp=yes drops the space of a soft break");
	NSString *word = [@"" stringByPaddingToLength: 100 withString: @"x" startingAtIndex: 0];
	PASS([MailFlowedText(word) isEqualToString: word], "a word longer than a line is left whole");
	NSData *m = MailBuildMessage(@"jane@example.net", [NSArray arrayWithObject: @"bob@example.org"], nil, @"Flow", para, nil, nil);
	NSString *ms = [[[NSString alloc] initWithData: m encoding: NSUTF8StringEncoding] autorelease];
	PASS([ms rangeOfString: @"format=\"flowed\"" options: NSCaseInsensitiveSearch].location != NSNotFound,
	    "outgoing plain text says it is flowed");
	PASS([[[MailParsedMessage parseData: m preferPlainText: YES] body] hasPrefix: para], "and reads back unwrapped");
	NSString *qp = [[[NSString alloc] initWithData: MailQuotedPrintable(@"a \nb=c \u00e9\t\n") encoding: NSASCIIStringEncoding] autorelease];
	PASS([qp isEqualToString: @"a=20\r\nb=3Dc =C3=A9=09\r\n"], "quoted-printable marks a space before a break once");
	NSString *longLine = [@"" stringByPaddingToLength: 200 withString: @"y" startingAtIndex: 0];
	NSArray *qpl = [[[[NSString alloc] initWithData: MailQuotedPrintable(longLine) encoding: NSASCIIStringEncoding] autorelease]
	    componentsSeparatedByString: @"\r\n"];
	BOOL qpShort = YES;
	for (i = 0; i < [qpl count]; i++) {
		if ([[qpl objectAtIndex: i] length] > 76) {
			qpShort = NO;
		}
	}
	PASS([qpl count] == 3 && qpShort, "and keeps its lines to 76 characters");
	END_SET("format=flowed");

	[pool release];
	return 0;
}
