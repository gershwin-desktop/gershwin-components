/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "OPDSFeedParser.h"
#import "OPDSEntry.h"

static NSData *Fixture(NSString *name)
{
  NSString *dir = [[[NSString stringWithUTF8String:__FILE__]
                     stringByDeletingLastPathComponent]
                    stringByAppendingPathComponent:@"Fixtures"];
  return [NSData dataWithContentsOfFile:
            [dir stringByAppendingPathComponent:name]];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- a plain Atom entry: author name nested in <author>, <summary> --- */
  {
    NSString *title = nil;
    NSArray *entries = [OPDSFeedParser entriesInFeedData:Fixture(@"atom-generic.xml")
                                                   title:&title];
    PASS([entries count] == 1, "one entry in the generic feed");
    OPDSEntry *e = [entries firstObject];
    PASS_EQUAL(e.author, @"Ann Writer", "author comes from the nested <name>");
    PASS_EQUAL(e.summary, @"A short tale.", "summary comes from <summary>");
    PASS_EQUAL(title, @"Some Catalog", "feed title is read");
  }

  /* --- the feed's own author is not taken for an entry's --- */
  {
    NSArray *entries = [OPDSFeedParser entriesInFeedData:Fixture(@"gutenberg-list.xml")
                                                   title:NULL];
    PASS([entries count] == 1, "one entry in the list feed");
    OPDSEntry *e = [entries firstObject];
    PASS_EQUAL(e.title, @"Pride and Prejudice", "list entry title");
    PASS(e.author == nil, "the feed's author is not the book's author");
    PASS(e.summary == nil, "a plain text content is not taken as a summary");
    PASS(e.subsectionURL != nil, "the book's own feed is linked");
  }

  /* --- a book's own feed: author and the Summary paragraph --- */
  {
    NSArray *details = [OPDSFeedParser entriesInFeedData:Fixture(@"gutenberg-book.xml")
                                                   title:NULL];
    PASS([details count] == 1, "one entry in the book feed");
    OPDSEntry *d = [details firstObject];
    PASS_EQUAL(d.author, @"Jane Austen", "sorted name is shown first name first");
    PASS([d.summary hasPrefix:@"\"Pride and Prejudice\" by Jane Austen is a novel"],
         "summary is the Summary paragraph without its label");
    PASS([d.summary rangeOfString:@"\n"].location == NSNotFound,
         "summary is one line");
    PASS_EQUAL(d.summary,
               @"\"Pride and Prejudice\" by Jane Austen is a novel published in 1813. "
               @"It follows Elizabeth Bennet.",
               "the automatically generated summary note is left out");
    PASS(d.epubURL != nil, "EPUB link is found");

    OPDSEntry *listed = [OPDSEntry entryWithTitle:@"Pride and Prejudice" author:nil];
    [OPDSFeedParser completeEntry:listed fromDetails:details];
    PASS_EQUAL(listed.author, @"Jane Austen", "list entry gets the author");
    PASS_EQUAL(listed.summary, d.summary, "list entry gets the summary");
  }

  /* --- names are turned only when the order is clear --- */
  {
    PASS_EQUAL([OPDSFeedParser displayNameForAuthor:@"Austen, Jane"], @"Jane Austen",
               "one comma: last, first");
    PASS_EQUAL([OPDSFeedParser displayNameForAuthor:@"Tolstoy, Leo, graf"],
               @"Tolstoy, Leo, graf", "more than one comma: left alone");
    PASS_EQUAL([OPDSFeedParser displayNameForAuthor:@"Homer"], @"Homer",
               "no comma: left alone");
  }

  [arp release];
  return 0;
}
