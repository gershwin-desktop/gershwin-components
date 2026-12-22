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
