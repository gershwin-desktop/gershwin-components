/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PodcastNotesText.m - the show notes text Player and SoundLibrary
 * both show: the notes read by PodcastShowNotes, the given look, and a
 * link on every web or mail address, emphasis in bold and slanted
 * faces; no scripts. Needs DISPLAY (fonts). */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "PodcastNotesText.h"

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  // Fonts come from the backend, which the application starts
  [NSApplication sharedApplication];

  START_SET("notes text")
    NSDictionary *look = [NSDictionary dictionaryWithObject: [NSColor blackColor]
                                                     forKey: NSForegroundColorAttributeName];
    NSAttributedString *s = PodcastNotesAttributedString(
      @"<p>Hello <a href=\"https://example.com/page\">our site</a></p><script>alert('no')</script>"
      @"<p>Mail <a href=\"javascript:x()\">this</a></p>", look);
    PASS_EQUAL([s string], @"Hello our site\n\nMail this", "the text, without the script");
    NSRange r;
    id link = [s attribute: NSLinkAttributeName atIndex: 7 effectiveRange: &r];
    PASS_EQUAL([link description], @"https://example.com/page", "the link");
    PASS(r.location == 6 && r.length == 8, "on its words");
    PASS([s attribute: NSLinkAttributeName atIndex: 21 effectiveRange: NULL] == nil, "no unsafe link");
    PASS([[s attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL]
            isEqual: [NSColor blackColor]], "the look given");
    PASS([PodcastNotesAttributedString(nil, look) length] == 0, "no notes");
    NSFont *plain = [NSFont systemFontOfSize: 12];
    look = [NSDictionary dictionaryWithObject: plain forKey: NSFontAttributeName];
    s = PodcastNotesAttributedString(@"Some <b>bold</b> words", look);
    NSFont *f = [s attribute: NSFontAttributeName atIndex: 6 effectiveRange: NULL];
    PASS(([[NSFontManager sharedFontManager] traitsOfFont: f] & NSBoldFontMask) != 0, "bold notes are bold");
    PASS([f pointSize] == 12, "in the size given");
    f = [s attribute: NSFontAttributeName atIndex: 0 effectiveRange: NULL];
    PASS(([[NSFontManager sharedFontManager] traitsOfFont: f] & NSBoldFontMask) == 0, "the rest is not");
  END_SET("notes text")

  [arp release];
  return 0;
}
