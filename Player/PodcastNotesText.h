/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PodcastNotesText_h
#define PodcastNotesText_h

#import <AppKit/AppKit.h>

/// Show notes as Player and SoundLibrary show them: the HTML read by
/// PodcastShowNotes, in the look ATTRIBUTES give, each web and mail
/// address a link (blue and underlined).
NSAttributedString *PodcastNotesAttributedString(NSString *html, NSDictionary *attributes);

#endif /* PodcastNotesText_h */
