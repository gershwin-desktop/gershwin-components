/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLEpisodeList.h"

NSArray *SLEpisodesShown(NSArray *kept, NSArray *read)
{
    return kept ?: read ?: @[];
}

NSString *SLEpisodesEmptyMessage(NSArray *known, BOOL reading, NSString *error,
                                 PodcastEpisodeFilter filter)
{
    if (known == nil) {
        if (reading) {
            return NSLocalizedString(@"Loading Episodes...", nil);
        }
        if (error) {
            return [NSString stringWithFormat:NSLocalizedString(@"The episodes could not be loaded: %@", nil), error];
        }
    }
    switch (filter) {
    case PodcastEpisodesUnplayed:
        return NSLocalizedString(@"Every episode of this podcast was played.", nil);
    case PodcastEpisodesDownloaded:
        return NSLocalizedString(@"No episode of this podcast is downloaded.", nil);
    default:
        return NSLocalizedString(@"This podcast has no episodes.", nil);
    }
}

id SLArtworkSubject(BOOL podcasts, id chosenShow, id chosenSong, id playingSong, id playingShow)
{
    if (podcasts) {
        return chosenShow ?: playingShow;
    }
    return chosenSong ?: playingSong ?: playingShow;
}
