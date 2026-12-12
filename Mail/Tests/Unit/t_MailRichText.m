/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_MailRichText.m - the HTML part written from the compose window's rich
 * text: paragraphs, and their alignment from Format > Alignment. Needs DISPLAY
 * set to a private Xvfb (fonts are looked up). */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MailRichText.h"

static NSAttributedString *
aligned(NSString *s, NSTextAlignment a)
{
	NSMutableParagraphStyle *ps = [[[NSMutableParagraphStyle alloc] init] autorelease];
	[ps setAlignment: a];
	return [[[NSAttributedString alloc] initWithString: s attributes: [NSDictionary dictionaryWithObjectsAndKeys:
	    ps, NSParagraphStyleAttributeName, [NSFont systemFontOfSize: 13], NSFontAttributeName, nil]] autorelease];
}

static BOOL
has(NSString *html, NSString *part)
{
	return [html rangeOfString: part].location != NSNotFound;
}

int
main(void)
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	[NSApplication sharedApplication];
	NSFont *body = [NSFont systemFontOfSize: 13];

	NSMutableAttributedString *t = [[[NSMutableAttributedString alloc] init] autorelease];
	[t appendAttributedString: aligned(@"Dear Bob,\n", NSLeftTextAlignment)];
	[t appendAttributedString: aligned(@"Invitation\n", NSCenterTextAlignment)];
	[t appendAttributedString: aligned(@"Alice\n", NSRightTextAlignment)];
	[t appendAttributedString: aligned(@"A long paragraph.", NSJustifiedTextAlignment)];
	NSString *plain = nil;
	NSString *html = MailHTMLFromRichText(t, nil, &plain);
	PASS(has(html, @"<div>Dear Bob,</div>"), "a left paragraph has no style");
	PASS(has(html, @"<div style=\"text-align:center\">Invitation</div>"), "a centered paragraph");
	PASS(has(html, @"<div style=\"text-align:right\">Alice</div>"), "a paragraph to the right");
	PASS(has(html, @"<div style=\"text-align:justify\">A long paragraph.</div>"), "a justified paragraph");
	PASS_EQUAL(plain, [t string], "the plain part is the text");
	PASS(MailRichTextHasFormatting(t, body), "alignment needs the HTML part");
	PASS(!MailRichTextHasFormatting(aligned(@"Hello", NSLeftTextAlignment), body),
	    "left aligned text alone is plain text");
	PASS(!MailRichTextHasFormatting(aligned(@"Hello", NSNaturalTextAlignment), body), "and so is the usual alignment");

	/* a quotation coloured while it is written: the colour is the blockquote's, not one of the writer's */
	NSMutableAttributedString *q = [[[NSMutableAttributedString alloc] initWithString: @"> Quoted line\nMine\n"
	    attributes: [NSDictionary dictionaryWithObject: body forKey: NSFontAttributeName]] autorelease];
	[q addAttributes: [NSDictionary dictionaryWithObjectsAndKeys: [NSColor blueColor], NSForegroundColorAttributeName,
	    [NSNumber numberWithBool: YES], MailQuoteColorAttributeName, nil] range: NSMakeRange(0, 14)];
	PASS(!MailRichTextHasFormatting(q, body), "a coloured quotation alone sends plain text");
	[q addAttribute: NSFontAttributeName value: [[NSFontManager sharedFontManager] convertFont: body toHaveTrait: NSBoldFontMask]
	    range: NSMakeRange(14, 4)];
	NSString *qh = MailHTMLFromRichText(q, nil, NULL);
	PASS([qh rangeOfString: @"<blockquote"].location != NSNotFound && [qh rangeOfString: @"color:"].location == NSNotFound,
	    "in HTML it is a blockquote without a colour of its own");

	[pool release];
	return 0;
}
