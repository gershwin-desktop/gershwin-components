/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLViewState.h"
#import "SLFormat.h"
#include <math.h>

NSString *SLViewModeKey(SLSourceKind kind, NSString *playlistID)
{
    switch (kind) {
    case SLSourceMusic:
        return @"Music";
    case SLSourcePodcasts:
        return @"Podcasts";
    case SLSourceRadio:
        return @"Radio";
    case SLSourceComingUp:
        return @"Coming Up";
    case SLSourcePlaylist:
    case SLSourceSmartPlaylist:
    case SLSourceFolder:
        break;
    }
    return [@"Playlist " stringByAppendingString:playlistID ?: @""];
}

static BOOL isViewMode(NSInteger mode)
{
    return mode == SLViewModeList || mode == SLViewModeGrid || mode == SLViewModeFlow
        || mode == SLViewModeAlbum;
}

SLViewMode SLStoredViewMode(NSDictionary *modes, NSString *key, SLViewMode fallback)
{
    id value = key ? modes[key] : nil;
    if ([value respondsToSelector:@selector(integerValue)] && isViewMode([value integerValue])) {
        return (SLViewMode)[value integerValue];
    }
    return fallback;
}

SLRepeatMode SLRepeatModeAfter(SLRepeatMode mode)
{
    switch (mode) {
    case SLRepeatOff:
        return SLRepeatAll;
    case SLRepeatAll:
        return SLRepeatOne;
    case SLRepeatOne:
        return SLRepeatOff;
    }
    return SLRepeatOff;
}

@implementation SLViewInputs
@end

@implementation SLViewState

+ (instancetype)stateWithInputs:(SLViewInputs *)in
{
    SLViewState *s = [[self alloc] init];
    [s computeFrom:in];
    return s;
}

- (void)computeFrom:(SLViewInputs *)in
{
    PlayerPlaybackState state = in.playbackState;
    BOOL playing = state == PlayerPlaybackPlaying
        || (state == PlayerPlaybackOpening && !in.pausePending);
    BOOL active = state == PlayerPlaybackPlaying || state == PlayerPlaybackPaused
        || state == PlayerPlaybackOpening;
    _playShowsPause = playing;
    _playTitle = playing ? NSLocalizedString(@"Pause", nil) : NSLocalizedString(@"Play", nil);
    // Play also starts the chosen song, or the list from the top
    _playEnabled = active || state == PlayerPlaybackStopped || in.rowCount > 0;
    _nextEnabled = active && in.hasNext;
    _previousEnabled = active || (state == PlayerPlaybackStopped && in.hasPrevious);
    BOOL episode = active && in.episode;
    _nextMenuTitle = episode ? NSLocalizedString(@"Next Episode", nil) : NSLocalizedString(@"Next Song", nil);
    _previousMenuTitle = episode ? NSLocalizedString(@"Play from Start", nil) : NSLocalizedString(@"Previous Song", nil);
    _nextMenuEnabled = episode ? in.hasNextEpisode : _nextEnabled;
    _previousMenuEnabled = _previousEnabled;

    if (active || (state == PlayerPlaybackStopped && [in.nowPlayingTitle length] > 0
                   && in.errorText)) {
        _displayTitle = [in.nowPlayingTitle length] > 0 ? in.nowPlayingTitle : NSLocalizedString(@"Untitled", nil);
        NSMutableArray *lines = [NSMutableArray array];
        if ([in.nowPlayingArtist length] > 0) {
            [lines addObject:in.nowPlayingArtist];
        }
        if ([in.nowPlayingAlbum length] > 0) {
            [lines addObject:in.nowPlayingAlbum];
        }
        _detailLine = [lines count] > 0 ? [lines componentsJoinedByString:@" - "] : @"";
        if (in.errorText) {
            _displaySubtitle = in.errorText;
        } else if (state == PlayerPlaybackOpening) {
            _displaySubtitle = in.live ? NSLocalizedString(@"Connecting...", nil) : NSLocalizedString(@"Opening...", nil);
        } else if (in.buffering) {
            _displaySubtitle = NSLocalizedString(@"Buffering...", nil);
        } else if ([lines count] > 0) {
            _displaySubtitle = lines[in.subtitleTick % [lines count]];
        }
        _showsPosition = state != PlayerPlaybackOpening && !in.errorText;
    } else {
        // Idle, the display names the program, as a radio shows its brand
        _displayTitle = @"SoundLibrary";
        _displaySubtitle = nil;
        _showsPosition = NO;
    }

    NSTimeInterval position = MAX(0, in.position);
    if (in.live || in.duration <= 0) {
        _elapsedText = SLFormatTime(position);
        _remainingText = in.live ? NSLocalizedString(@"Live", nil) : @"";
        _seekEnabled = NO;
        _seekMax = 1;
        _seekValue = 0;
    } else {
        position = MIN(position, in.duration);
        _elapsedText = SLFormatTime(position);
        _remainingText = in.showsRemaining
            ? [@"-" stringByAppendingString:SLFormatTime(ceil(in.duration - position))]
            : SLFormatTime(in.duration);
        _seekEnabled = active && state != PlayerPlaybackOpening;
        _seekMax = in.duration;
        _seekValue = position;
    }

    BOOL songs = in.source != SLSourceRadio && in.source != SLSourcePodcasts;
    // Every source has covers: albums, podcasts, station icons; a station
    // has no songs to list beside its icon
    _viewModesEnabled = YES;
    _albumViewEnabled = in.source != SLSourceRadio;
    _browserEnabled = songs;
    _showsBrowser = songs && in.browserWanted;
    SLViewMode mode = in.viewMode;
    if (!_viewModesEnabled || (mode == SLViewModeAlbum && !_albumViewEnabled)) {
        mode = SLViewModeList;
    }
    _viewMode = mode;
    _showsFlow = mode == SLViewModeFlow;
    _showsGrid = mode == SLViewModeGrid;
    _showsAlbums = mode == SLViewModeAlbum;
    _showsArtwork = in.artworkWanted;

    if (in.rowCount > 0) {
        _emptyMessage = nil;
    } else if ([in.searchText length] > 0 && in.sourceCount > 0) {
        _emptyMessage = [NSString stringWithFormat:NSLocalizedString(@"No items match \"%@\".", nil), in.searchText];
    } else if (in.sourceCount > 0) {
        _emptyMessage = NSLocalizedString(@"No songs match the browser's choice.", nil);
    } else {
        switch (in.source) {
        case SLSourceMusic:
            _emptyMessage = NSLocalizedString(@"Your music library is empty.\nDrag music files or folders here, or choose File > Add to Library.", nil);
            break;
        case SLSourcePodcasts:
            _emptyMessage = NSLocalizedString(@"No podcasts.\nChoose File > Subscribe to Podcast, or search above.", nil);
            break;
        case SLSourceRadio:
            _emptyMessage = NSLocalizedString(@"No stations.\nSearch for stations above.", nil);
            break;
        case SLSourcePlaylist:
            _emptyMessage = NSLocalizedString(@"This playlist is empty.\nDrag songs here to add them.", nil);
            break;
        case SLSourceSmartPlaylist:
            _emptyMessage = NSLocalizedString(@"No songs match the rules of this smart playlist.", nil);
            break;
        case SLSourceFolder:
            _emptyMessage = NSLocalizedString(@"The playlists in this folder have no songs.\nDrag playlists onto the folder to put them in it.", nil);
            break;
        case SLSourceComingUp:
            _emptyMessage = NSLocalizedString(@"Nothing is coming up.\nPlay a song, or choose Play Next or Add to Coming Up for songs to follow it.", nil);
            break;
        }
    }
    // Stripes under a message would read as rows that are not there
    _alternatingRows = in.rowCount > 0;
    _listEmptyMessage = _emptyMessage;
    if (_showsGrid && songs && in.rowCount > 0 && !in.coversChosen) {
        _listEmptyMessage = NSLocalizedString(@"Choose an album to see its songs.", nil);
    }
    _listAlternatingRows = _listEmptyMessage == nil;

    if (in.source == SLSourceRadio) {
        _statusLine = in.rowCount == 0 ? @""
            : [NSString stringWithFormat:in.rowCount == 1 ? NSLocalizedString(@"%@ station", nil) : NSLocalizedString(@"%@ stations", nil),
                                         SLFormatInteger((long long)in.rowCount)];
        _searchPlaceholder = NSLocalizedString(@"Search Stations", nil);
    } else if (in.source == SLSourcePodcasts) {
        NSString *shows = [NSString stringWithFormat:in.rowCount == 1 ? NSLocalizedString(@"%@ podcast", nil) : NSLocalizedString(@"%@ podcasts", nil),
                                                     SLFormatInteger((long long)in.rowCount)];
        _statusLine = in.rowCount == 0 ? @""
            : in.shownBytes > 0 ? [NSString stringWithFormat:NSLocalizedString(@"%@, %@ downloaded", nil), shows, SLFormatSize(in.shownBytes)]
            : shows;
        _searchPlaceholder = NSLocalizedString(@"Search Podcasts", nil);
    } else {
        _statusLine = SLFormatStatusLine(in.rowCount, in.shownSeconds, in.shownBytes);
        NSArray *scopes = @[NSLocalizedString(@"Search", nil), NSLocalizedString(@"Search Artists", nil), NSLocalizedString(@"Search Albums", nil), NSLocalizedString(@"Search Composers", nil),
                            NSLocalizedString(@"Search Songs", nil)];
        NSUInteger scope = (NSUInteger)in.searchScope;
        _searchPlaceholder = scope < [scopes count] ? scopes[scope] : NSLocalizedString(@"Search", nil);
    }

    _shuffleOn = in.shuffle;
    _repeatMode = in.repeatMode;
    switch (in.repeatMode) {
    case SLRepeatOff:
        _repeatToolTip = NSLocalizedString(@"Repeat is off", nil);
        break;
    case SLRepeatAll:
        _repeatToolTip = NSLocalizedString(@"Repeat all", nil);
        break;
    case SLRepeatOne:
        _repeatToolTip = NSLocalizedString(@"Repeat the current song", nil);
        break;
    }
}

@end
