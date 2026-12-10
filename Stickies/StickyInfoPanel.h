/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class StickyNoteController;

/* A small floating panel with the facts about one note: when it was made
 * and changed, its color and its length. It stays open beside the notes
 * and follows the note that is in front, without taking the keyboard
 * from it. */
@interface StickyInfoPanel : NSObject
{
    NSPanel *panel;
    NSTextField *createdValue;
    NSTextField *modifiedValue;
    NSTextField *colorValue;
    NSTextField *lengthValue;
    NSDateFormatter *formatter;
    StickyNoteController *note;   /* not retained; the note says when it goes */
}

+ (StickyInfoPanel *)sharedPanel;

/* Shows the panel for the note. */
- (void)showForNote:(StickyNoteController *)aNote;

/* Called by a note that became key or changed: the panel follows it while
 * the panel is open. */
- (void)noteDidChange:(StickyNoteController *)aNote;

/* Called by a note that closes, so the panel does not keep pointing at it. */
- (void)noteWillClose:(StickyNoteController *)aNote;

@end
