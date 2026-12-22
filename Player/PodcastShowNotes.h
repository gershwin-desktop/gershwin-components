/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PodcastShowNotes_h
#define PodcastShowNotes_h

#import <Foundation/Foundation.h>

/// A link in show notes: where it is in the text, and where it goes.
@interface PodcastNoteLink : NSObject
{
@private
    NSRange _range;
    NSString *_URL;
}
@property (nonatomic, assign) NSRange range;
@property (nonatomic, copy) NSString *URL;
@end

/**
 * PodcastShowNotes
 *
 * The notes of an episode as text that is safe to show: feeds write them
 * as HTML (or plain text), which is read here without any renderer.
 * Paragraphs, line breaks and list items stay, scripts, styles and
 * comments go, entities are decoded, and links (written ones and bare
 * web addresses) are kept with their place in the text. Only web and
 * mail addresses become links, so notes cannot run anything.
 */
@interface PodcastShowNotes : NSObject
{
@private
    NSString *_text;
    NSArray *_links;
    NSArray *_boldRanges;
    NSArray *_italicRanges;
}

+ (instancetype)notesWithHTML:(NSString *)html;

@property (nonatomic, readonly, copy) NSString *text;
/// PodcastNoteLink objects in the order they appear.
@property (nonatomic, readonly, copy) NSArray *links;
/// Where the notes are bold (b, strong) and slanted (i, em), as NSValue
/// ranges of the text in order, so emphasis reads as written.
@property (nonatomic, readonly, copy) NSArray *boldRanges;
@property (nonatomic, readonly, copy) NSArray *italicRanges;

@end

#endif /* PodcastShowNotes_h */
