/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLEpisodeNotesPanel_h
#define SLEpisodeNotesPanel_h

#import <AppKit/AppKit.h>

@class PodcastEpisode;

/**
 * Episode Info: the notes of the chosen podcast episode with their
 * paragraphs and links, and when it came out, how long it is and how
 * large. It follows the episode list while it is open.
 */
@interface SLEpisodeNotesPanel : NSObject <NSTextViewDelegate>

@property (nonatomic, readonly) NSPanel *panel;

/// Shows the episode (nil shows that none is chosen); SIZE is the
/// downloaded file's, else the one the feed gives, 0 when unknown.
- (void)showEpisode:(PodcastEpisode *)episode showName:(NSString *)showName size:(long long)size;
- (BOOL)isVisible;

@end

#endif /* SLEpisodeNotesPanel_h */
