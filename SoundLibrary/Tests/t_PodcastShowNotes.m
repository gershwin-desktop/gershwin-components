/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PodcastShowNotes.m - show notes as safe text: paragraphs, breaks and
 * list items kept, scripts, styles and comments dropped, entities read,
 * links kept with their place, and only web and mail links allowed. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PodcastShowNotes.h"

static NSString *linked(PodcastShowNotes *n, NSUInteger i)
{
  PodcastNoteLink *l = [[n links] objectAtIndex: i];
  return [[n text] substringWithRange: [l range]];
}

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("text")
    PodcastShowNotes *n = [PodcastShowNotes notesWithHTML:
      @"<p>Hello   <b>world</b>.</p>\n<p>Second\n line<br>third</p>"];
    PASS_EQUAL([n text], @"Hello world.\n\nSecond line\nthird", "paragraphs and breaks kept, spaces folded");
    n = [PodcastShowNotes notesWithHTML: @"<ul><li>One</li><li>Two</li></ul><p>After</p>"];
    PASS_EQUAL([n text], @"\u2022 One\n\u2022 Two\n\nAfter", "list items get bullets");
    n = [PodcastShowNotes notesWithHTML:
      @"Before<script>alert('<p>x</p>')</script><style>p{color:red}</style><!-- <p>hidden</p> -->After"];
    PASS_EQUAL([n text], @"BeforeAfter", "scripts, styles and comments go");
    n = [PodcastShowNotes notesWithHTML: @"Tom &amp; Jerry &lt;3 &quot;hi&quot; &#233;t&#xE9; &unknown; caf&eacute;"];
    PASS_EQUAL([n text], @"Tom & Jerry <3 \"hi\" \u00e9t\u00e9 &unknown; caf\u00e9", "entities decoded");
    n = [PodcastShowNotes notesWithHTML: @"Plain notes.\nSecond line.\n\n\n\nNew paragraph."];
    PASS_EQUAL([n text], @"Plain notes.\nSecond line.\n\nNew paragraph.", "plain text keeps its lines");
    n = [PodcastShowNotes notesWithHTML: @"  <div><p></p><p>  Only  </p></div>  "];
    PASS_EQUAL([n text], @"Only", "no empty lines at either end");
    PASS_EQUAL([[PodcastShowNotes notesWithHTML: nil] text], @"", "no notes");
    n = [PodcastShowNotes notesWithHTML: @"a < b and c > d"];
    PASS_EQUAL([n text], @"a < b and c > d", "a lone angle bracket is text");
  END_SET("text")

  START_SET("links")
    PodcastShowNotes *n = [PodcastShowNotes notesWithHTML:
      @"<p>See <a href=\"https://example.com/a?x=1&amp;y=2\">our site</a> and <a href='mailto:hi@example.com'>mail</a>.</p>"];
    PASS_EQUAL([n text], @"See our site and mail.", "the text of links");
    PASS([[n links] count] == 2, "two links");
    PASS_EQUAL(linked(n, 0), @"our site", "the first link's place");
    PASS_EQUAL([[[n links] objectAtIndex: 0] URL], @"https://example.com/a?x=1&y=2", "its address, entities read");
    PASS_EQUAL([[[n links] objectAtIndex: 1] URL], @"mailto:hi@example.com", "mail links");
    n = [PodcastShowNotes notesWithHTML: @"<a href=\"javascript:alert(1)\">click</a> <a href=\"file:///etc/passwd\">here</a>"];
    PASS_EQUAL([n text], @"click here", "other links stay text");
    PASS([[n links] count] == 0, "and are no links");
    n = [PodcastShowNotes notesWithHTML: @"<a href=\"https://example.com/x\"></a>"];
    PASS_EQUAL([n text], @"https://example.com/x", "a link without text shows its address");
    PASS([[n links] count] == 1 && [linked(n, 0) isEqual: @"https://example.com/x"], "and links it");
    n = [PodcastShowNotes notesWithHTML: @"Visit https://example.com/page. Or (http://example.org/b)!"];
    PASS([[n links] count] == 2, "bare addresses become links");
    PASS_EQUAL(linked(n, 0), @"https://example.com/page", "without the period after it");
    PASS_EQUAL(linked(n, 1), @"http://example.org/b", "nor the parenthesis");
    n = [PodcastShowNotes notesWithHTML: @"<p>A</p><p><a href=\"https://example.com/\">https://example.com/</a></p>"];
    PASS([[n links] count] == 1, "a written link is not found twice");
    PASS_EQUAL(linked(n, 0), @"https://example.com/", "its place after a paragraph");
  END_SET("links")

  START_SET("emphasis")
    PodcastShowNotes *n = [PodcastShowNotes notesWithHTML:
      @"<p>This has <b>bold notes</b>, <strong>strong ones</strong> and <em>a stress</em> <i>or two </i>.</p>"];
    PASS_EQUAL([n text], @"This has bold notes, strong ones and a stress or two .", "the text of emphasis");
    NSArray *bold = [n boldRanges];
    PASS([bold count] == 2, "two bold places");
    PASS_EQUAL([[n text] substringWithRange: [[bold objectAtIndex: 0] rangeValue]], @"bold notes", "b is bold");
    PASS_EQUAL([[n text] substringWithRange: [[bold objectAtIndex: 1] rangeValue]], @"strong ones", "strong is bold");
    NSArray *italic = [n italicRanges];
    PASS([italic count] == 2, "two slanted places");
    PASS_EQUAL([[n text] substringWithRange: [[italic objectAtIndex: 0] rangeValue]], @"a stress", "em slants");
    PASS_EQUAL([[n text] substringWithRange: [[italic objectAtIndex: 1] rangeValue]], @"or two", "i slants, without the space after");
    n = [PodcastShowNotes notesWithHTML: @"<b>never closed"];
    PASS([[n boldRanges] count] == 1
         && [[[n text] substringWithRange: [[[n boldRanges] objectAtIndex: 0] rangeValue]] isEqual: @"never closed"],
         "an emphasis not closed lasts to the end");
    n = [PodcastShowNotes notesWithHTML: @"a</b> <b></b>b"];
    PASS([[n boldRanges] count] == 0, "stray and empty emphasis is none");
  END_SET("emphasis")

  [arp release];
  return 0;
}
