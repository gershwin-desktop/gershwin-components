/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLEpisodeList_h
#define SLEpisodeList_h

#import <Foundation/Foundation.h>
#import "PodcastLibrary.h"

/// The episodes the list shows of a show chosen: those kept from earlier
/// readings at once (its feed may be slow to answer), else those the feed
/// just gave, else none.
NSArray *SLEpisodesShown(NSArray *kept, NSArray *read);

/// What the list says when it shows no episode: "Loading" while the feed
/// is read and nothing is known of the show, a failed reading only when
/// nothing is known either, else what the filter left out.
NSString *SLEpisodesEmptyMessage(NSArray *known, BOOL reading, NSString *error,
                                 PodcastEpisodeFilter filter);

/// Whose picture shows beside the sources: among podcasts the show
/// chosen, else the song chosen, else what plays (a song, or the show of
/// the episode heard).
id SLArtworkSubject(BOOL podcasts, id chosenShow, id chosenSong, id playingSong, id playingShow);

#endif /* SLEpisodeList_h */
