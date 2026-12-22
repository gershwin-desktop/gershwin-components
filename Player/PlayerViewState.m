/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PlayerViewState.h"

PlayerViewInputs PlayerViewInputsMake(PlayerMode mode)
{
    PlayerViewInputs inputs;
    memset(&inputs, 0, sizeof(inputs));
    inputs.mode = mode;
    return inputs;
}

PlayerMode PlayerModeAfterRequest(PlayerMode current, PlayerModeRequest request)
{
    switch (request) {
    case PlayerModeRequestLocalItems:
        return PlayerModeLocal;
    case PlayerModeRequestStation:
        return PlayerModeRadio;
    case PlayerModeRequestShow:
        return PlayerModePodcast;
    case PlayerModeRequestToggleRadio:
        return current == PlayerModeRadio ? PlayerModeLocal : PlayerModeRadio;
    case PlayerModeRequestTogglePodcasts:
        return current == PlayerModePodcast ? PlayerModeLocal : PlayerModePodcast;
    case PlayerModeRequestBook:
        return PlayerModeAudiobook;
    case PlayerModeRequestToggleAudiobooks:
        return current == PlayerModeAudiobook ? PlayerModeLocal : PlayerModeAudiobook;
    }
    return current;
}

static PlayerViewScreen screenOf(PlayerViewInputs in)
{
    switch (in.mode) {
    case PlayerModeRadio:
        return PlayerViewScreenRadio;
    case PlayerModePodcast:
        return in.browsingShows ? PlayerViewScreenPodcastShows : PlayerViewScreenPodcastEpisodes;
    case PlayerModeAudiobook:
        return in.browsingBooks ? PlayerViewScreenAudiobooks : PlayerViewScreenAudiobookChapters;
    case PlayerModeLocal:
        break;
    }
    return PlayerViewScreenLocal;
}

static PlayerViewVisibility visibilityOf(PlayerViewScreen screen, PlayerViewInputs in)
{
    PlayerViewVisibility v;
    memset(&v, 0, sizeof(v));
    v.transport = YES;
    // Only local playback has pictures of its own
    BOOL video = screen == PlayerViewScreenLocal && in.showsVideo;
    if (in.fullscreen) {
        v.video = video;
        v.carousel = !video;
        return v;
    }
    v.volume = YES;
    switch (screen) {
    case PlayerViewScreenLocal:
        v.video = video;
        v.carousel = !video;
        v.trackInfo = YES;
        v.positionSlider = YES;
        break;
    case PlayerViewScreenRadio:
        v.carousel = YES;
        v.radioSearch = YES;
        v.radioText = YES;
        v.status = YES;
        v.toolbar = YES;
        break;
    case PlayerViewScreenPodcastShows:
        v.carousel = YES;
        v.podcastSearch = YES;
        v.status = YES;
        v.toolbar = YES;
        break;
    case PlayerViewScreenPodcastEpisodes:
        v.episodes = YES;
        v.timeline = YES;
        v.status = YES;
        v.toolbar = YES;
        break;
    case PlayerViewScreenAudiobooks:
        v.audiobooks = YES;
        v.status = YES;
        break;
    case PlayerViewScreenAudiobookChapters:
        v.bookDetail = YES;
        v.timeline = YES;
        v.status = YES;
        break;
    }
    return v;
}

NSString *PlayerFormatTime(NSTimeInterval seconds)
{
    if (seconds < 0 || isnan(seconds) || isinf(seconds)) {
        seconds = 0;
    }
    long total = lround(seconds);
    if (total >= 3600) {
        return [NSString stringWithFormat:@"%ld:%02ld:%02ld",
                total / 3600, (total % 3600) / 60, total % 60];
    }
    return [NSString stringWithFormat:@"%ld:%02ld", total / 60, total % 60];
}

static NSString *titleOfMode(PlayerMode mode)
{
    switch (mode) {
    case PlayerModeRadio: return NSLocalizedString(@"Player - Internet Radio", @"");
    case PlayerModePodcast: return NSLocalizedString(@"Player - Podcasts", @"");
    case PlayerModeAudiobook: return NSLocalizedString(@"Player - Audiobooks", @"");
    case PlayerModeLocal: break;
    }
    return NSLocalizedString(@"Player", nil);
}

static NSString *titleWithName(PlayerMode mode, NSString *name, NSString *suffix)
{
    if (!name) {
        return titleOfMode(mode);
    }
    return suffix ? [NSString stringWithFormat:NSLocalizedString(@"Player - %@ - %@", nil), name, suffix]
                  : [NSString stringWithFormat:NSLocalizedString(@"Player - %@", nil), name];
}

static NSString *windowTitle(PlayerPlaybackState state, PlayerViewInputs in)
{
    // What the user is doing right now says more than what plays
    if (in.dragHover) {
        if (in.mode == PlayerModeAudiobook) {
            return NSLocalizedString(@"Player - Add Audiobook", @"");
        }
        return NSLocalizedString(@"Player - Add to Playlist", @"");
    }
    if (in.resolving) {
        return NSLocalizedString(@"Player - Finding media...", @"");
    }
    switch (state) {
    case PlayerPlaybackEmpty:
        return titleOfMode(in.mode);
    case PlayerPlaybackOpening:
        return titleWithName(in.mode, in.itemName, NSLocalizedString(@"Loading...", @""));
    case PlayerPlaybackPlaying:
        return titleWithName(in.mode, in.itemName, in.buffering ? NSLocalizedString(@"Buffering...", @"") : nil);
    case PlayerPlaybackPaused:
        return titleWithName(in.mode, in.itemName, NSLocalizedString(@"Paused", @""));
    case PlayerPlaybackStopped:
        break;
    }
    if (in.lastError && in.itemName) {
        return [NSString stringWithFormat:NSLocalizedString(@"Player - %@ (Cannot Be Played)", @""), in.itemName];
    }
    return titleWithName(in.mode, in.itemName, nil);
}

// A live stream cannot pause and go on where it was: the button stops it.
// Radio stations are live; a podcast episode is unless it has a length.
static BOOL stopsInsteadOfPausing(PlayerPlaybackState state, PlayerViewInputs in)
{
    if (in.mode == PlayerModeRadio) {
        return state == PlayerPlaybackOpening || state == PlayerPlaybackPlaying;
    }
    if (in.mode == PlayerModePodcast) {
        return state == PlayerPlaybackPlaying && in.duration <= 0;
    }
    return NO;
}

PlayerViewState PlayerViewStateMake(PlayerPlaybackState state, PlayerViewInputs in)
{
    PlayerViewState view;
    memset(&view, 0, sizeof(view));
    BOOL empty = state == PlayerPlaybackEmpty;
    BOOL open = state == PlayerPlaybackPlaying || state == PlayerPlaybackPaused;

    BOOL active = open || state == PlayerPlaybackOpening;

    // The button pauses what plays and what is about to play, unless a
    // pause pressed while opening is pending already
    view.playShowsStop = stopsInsteadOfPausing(state, in);
    view.playShowsPause = !view.playShowsStop && (state == PlayerPlaybackPlaying
        || (state == PlayerPlaybackOpening && !in.pendingPause));
    if (view.playShowsStop) {
        view.playTitle = NSLocalizedString(@"Stop", @"");
    } else if (view.playShowsPause) {
        view.playTitle = NSLocalizedString(@"Pause", @"");
    } else if (in.browsingShows && !active) {
        view.playTitle = NSLocalizedString(@"Open", @"");   // opens the chosen show; makes no sound
    } else {
        view.playTitle = NSLocalizedString(@"Play", @"");
    }
    view.playToolTip = (state == PlayerPlaybackOpening && view.playShowsPause)
        ? NSLocalizedString(@"Stop Loading", @"") : view.playTitle;
    // Radio and podcasts always have something to choose from once loaded
    view.playEnabled = in.mode == PlayerModeLocal ? !empty : (active || in.hasItems);
    view.stopEnabled = !empty && state != PlayerPlaybackStopped;
    BOOL choosable = in.mode == PlayerModeLocal ? !empty : YES;
    view.nextEnabled = choosable && in.hasNext;
    view.previousEnabled = choosable && in.hasPrevious;

    // Only something open has a position; a live stream has no end.  A
    // book has both whatever its files do: its place and its length are
    // kept, and a stopped book can be moved on its timeline.
    BOOL book = in.mode == PlayerModeAudiobook && in.duration > 0;
    BOOL placed = open || book;
    NSTimeInterval position = placed ? in.position : 0;
    view.sliderEnabled = placed && in.duration > 0;
    view.sliderMax = MAX(placed ? in.duration : 0, 1.0);
    view.sliderValue = MIN(position, view.sliderMax);
    view.currentTime = PlayerFormatTime(position);
    if (book) {
        view.totalTime = PlayerFormatTime(in.duration);
    } else {
        switch (state) {
        case PlayerPlaybackEmpty:
            view.totalTime = PlayerFormatTime(0);
            break;
        case PlayerPlaybackStopped:
            view.totalTime = @"--";
            break;
        case PlayerPlaybackOpening:
            // A file or a live stream: not known until it is open
            view.totalTime = @"--:--";
            break;
        case PlayerPlaybackPlaying:
        case PlayerPlaybackPaused:
            view.totalTime = in.duration > 0 ? PlayerFormatTime(in.duration) : NSLocalizedString(@"Live", @"");
            break;
        }
    }

    view.screen = screenOf(in);
    view.visible = visibilityOf(view.screen, in);
    view.windowTitle = windowTitle(state, in);
    // An error matters where it left the player: stopped after a failure,
    // or paused because the audio output went away
    if (state == PlayerPlaybackStopped || state == PlayerPlaybackPaused) {
        view.errorText = [in.lastError localizedDescription];
    }
    view.spinning = in.resolving || state == PlayerPlaybackOpening
        || (state == PlayerPlaybackPlaying && in.buffering);
    return view;
}
