/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PodcastNotesText.h"
#import "PodcastShowNotes.h"

NSAttributedString *PodcastNotesAttributedString(NSString *html, NSDictionary *attributes)
{
    PodcastShowNotes *notes = [PodcastShowNotes notesWithHTML:html];
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc]
        initWithString:[notes text] ?: @"" attributes:attributes];
    // Emphasis in the font given, made bold or slanted
    NSFont *font = [attributes objectForKey:NSFontAttributeName] ?: [NSFont systemFontOfSize:0];
    NSFontManager *fonts = [NSFontManager sharedFontManager];
    NSArray *traits[2] = { [notes boldRanges], [notes italicRanges] };
    NSFontTraitMask masks[2] = { NSBoldFontMask, NSItalicFontMask };
    for (int kind = 0; kind < 2; kind++) {
        for (NSValue *v in traits[kind]) {
            NSRange r = [v rangeValue];
            if (NSMaxRange(r) > [text length]) {
                continue;
            }
            // Bold within slanted (or the reverse) keeps both
            NSUInteger at = r.location;
            while (at < NSMaxRange(r)) {
                NSRange run;
                NSFont *f = [text attribute:NSFontAttributeName atIndex:at longestEffectiveRange:&run inRange:r] ?: font;
                NSFont *changed = [fonts convertFont:f toHaveTrait:masks[kind]];
                [text addAttribute:NSFontAttributeName value:changed ?: f range:run];
                at = NSMaxRange(run);
            }
        }
    }
    for (PodcastNoteLink *link in [notes links]) {
        NSURL *url = [NSURL URLWithString:[link URL]];
        if (url == nil || NSMaxRange([link range]) > [text length]) {
            continue;
        }
        NSDictionary *linkLook = [NSDictionary dictionaryWithObjectsAndKeys:
            url, NSLinkAttributeName,
            [NSColor blueColor], NSForegroundColorAttributeName,
            [NSNumber numberWithInteger:NSUnderlineStyleSingle], NSUnderlineStyleAttributeName, nil];
        [text addAttributes:linkLook range:[link range]];
    }
    return [text autorelease];
}
