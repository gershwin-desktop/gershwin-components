/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MarkdownConsumer.h"
#import "GSTestPlainTheme.h"

static NSAttributedString *
parse(NSString *markdown)
{
  return [MarkdownConsumer parseData:[markdown dataUsingEncoding:NSUTF8StringEncoding]
                             options:nil
                  documentAttributes:NULL
                               error:NULL
                               class:[NSAttributedString class]];
}

static NSParagraphStyle *
styleOfParagraphContaining(NSAttributedString *text, NSString *needle)
{
  NSUInteger at = [[text string] rangeOfString:needle].location;
  return [text attribute:NSParagraphStyleAttributeName
                 atIndex:at
          effectiveRange:NULL];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* The converter picks its fonts, which needs the backend */
  GSTestUsePlainTheme();
  [NSApplication sharedApplication];

  /* Blank lines end blocks but never become empty paragraphs */
  PASS_EQUAL([parse(@"# Title\n\nBody text.\n") string], @"Title\nBody text.\n",
             "no empty paragraph between a heading and its text");
  PASS_EQUAL([parse(@"A\n\n\n\nB\n") string], @"A\nB\n",
             "several blank lines separate paragraphs like one");
  PASS_EQUAL([parse(@"Intro\n\n* one\n* two\n\nAfter\n") string],
             @"Intro\n• one\n• two\nAfter\n",
             "no empty paragraph before or after a list");
  PASS_EQUAL([parse(@"```\ncode\n```\nNext\n") string], @"code\nNext\n",
             "no empty paragraph after a code block");

  /* Lines of one paragraph form one paragraph */
  PASS_EQUAL([parse(@"one\ntwo\n") string], @"one two\n",
             "lines of a paragraph are joined by a space");
  PASS_EQUAL([parse(@"> a\n> b\n>\n> c\n") string], @"a b\nc\n",
             "lines of a quote are joined, a bare > starts a new paragraph");
  PASS_EQUAL([parse(@"Text\n# Heading\n") string], @"Text\nHeading\n",
             "a heading right after a paragraph starts on its own line");

  /* The spacing comes from the paragraph styles */
  {
    NSAttributedString *text = parse(@"# Title\nBody\n");
    NSRange titleNewline = NSMakeRange([@"Title" length], 1);
    NSParagraphStyle *title = styleOfParagraphContaining(text, @"Title");
    PASS([[text attribute:NSParagraphStyleAttributeName
                  atIndex:titleNewline.location
           effectiveRange:NULL] isEqual:title],
         "a heading ends in its own paragraph style");
    PASS([title paragraphSpacingBefore] > 0
         && [title paragraphSpacingBefore] + [styleOfParagraphContaining(parse(@"Body\n"), @"Body") paragraphSpacing]
            > [title paragraphSpacing],
         "a heading sits closer to its section than to the text above");
  }
  {
    NSAttributedString *text = parse(@"* one\n* two\n\nAfter\n");
    CGFloat itemSpacing = [styleOfParagraphContaining(text, @"one") paragraphSpacing];
    CGFloat lastSpacing = [styleOfParagraphContaining(text, @"two") paragraphSpacing];
    CGFloat bodySpacing = [styleOfParagraphContaining(text, @"After") paragraphSpacing];
    PASS(itemSpacing < bodySpacing, "list items sit closer together than paragraphs");
    PASS(lastSpacing == bodySpacing,
         "the last list item is spaced from what follows like a paragraph");
  }

  {
    NSAttributedString *text = parse(@"```\nfirst\nlast\n```\nAfter\n");
    PASS([styleOfParagraphContaining(text, @"first") paragraphSpacing] == 0,
         "lines of a code block follow each other without gaps");
    PASS([styleOfParagraphContaining(text, @"last") paragraphSpacing]
         == [styleOfParagraphContaining(text, @"After") paragraphSpacing],
         "a code block is spaced from what follows like a paragraph");
  }

  [arp release];
  return 0;
}
