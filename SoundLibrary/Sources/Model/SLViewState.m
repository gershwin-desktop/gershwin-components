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
    _playTitle = playing ? @"Pause" : @"Play";
    // Play also starts the chosen song, or the list from the top
    _playEnabled = active || state == PlayerPlaybackStopped || in.rowCount > 0;
    _nextEnabled = active && in.hasNext;
    _previousEnabled = active || (state == PlayerPlaybackStopped && in.hasPrevious);

    if (active || (state == PlayerPlaybackStopped && [in.nowPlayingTitle length] > 0
                   && in.errorText)) {
        _displayTitle = [in.nowPlayingTitle length] > 0 ? in.nowPlayingTitle : @"Untitled";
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
            _displaySubtitle = in.live ? @"Connecting..." : @"Opening...";
        } else if (in.buffering) {
            _displaySubtitle = @"Buffering...";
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
        _remainingText = in.live ? @"Live" : @"";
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
        _emptyMessage = [NSString stringWithFormat:@"No items match \"%@\".", in.searchText];
    } else if (in.sourceCount > 0) {
        _emptyMessage = @"No songs match the browser's choice.";
    } else {
        switch (in.source) {
        case SLSourceMusic:
            _emptyMessage = @"Your music library is empty.\n"
                            @"Drag music files or folders here, or choose File > Add to Library.";
            break;
        case SLSourcePodcasts:
            _emptyMessage = @"No podcasts.\nChoose File > Subscribe to Podcast, or search above.";
            break;
        case SLSourceRadio:
            _emptyMessage = @"No stations.\nSearch for stations above.";
            break;
        case SLSourcePlaylist:
            _emptyMessage = @"This playlist is empty.\nDrag songs here to add them.";
            break;
        case SLSourceSmartPlaylist:
            _emptyMessage = @"No songs match the rules of this smart playlist.";
            break;
        case SLSourceFolder:
            _emptyMessage = @"The playlists in this folder have no songs.\nDrag playlists onto the folder to put them in it.";
            break;
        case SLSourceComingUp:
            _emptyMessage = @"Nothing is coming up.\n"
                            @"Play a song, or choose Play Next or Add to Coming Up for songs to follow it.";
            break;
        }
    }
    // Stripes under a message would read as rows that are not there
    _alternatingRows = in.rowCount > 0;
    _listEmptyMessage = _emptyMessage;
    if (_showsGrid && songs && in.rowCount > 0 && !in.coversChosen) {
        _listEmptyMessage = @"Choose an album to see its songs.";
    }
    _listAlternatingRows = _listEmptyMessage == nil;

    if (in.source == SLSourceRadio) {
        _statusLine = in.rowCount == 0 ? @""
            : [NSString stringWithFormat:@"%@ %@", SLFormatInteger((long long)in.rowCount),
                                         in.rowCount == 1 ? @"station" : @"stations"];
        _searchPlaceholder = @"Search Stations";
    } else if (in.source == SLSourcePodcasts) {
        _statusLine = in.rowCount == 0 ? @""
            : [NSString stringWithFormat:@"%@ %@", SLFormatInteger((long long)in.rowCount),
                                         in.rowCount == 1 ? @"item" : @"items"];
        _searchPlaceholder = @"Search Podcasts";
    } else {
        _statusLine = SLFormatStatusLine(in.rowCount, in.shownSeconds, in.shownBytes);
        NSArray *scopes = @[@"Search", @"Search Artists", @"Search Albums", @"Search Composers",
                            @"Search Songs"];
        NSUInteger scope = (NSUInteger)in.searchScope;
        _searchPlaceholder = scope < [scopes count] ? scopes[scope] : @"Search";
    }

    _shuffleOn = in.shuffle;
    _repeatMode = in.repeatMode;
    switch (in.repeatMode) {
    case SLRepeatOff:
        _repeatToolTip = @"Repeat is off";
        break;
    case SLRepeatAll:
        _repeatToolTip = @"Repeat all";
        break;
    case SLRepeatOne:
        _repeatToolTip = @"Repeat the current song";
        break;
    }
}

@end
