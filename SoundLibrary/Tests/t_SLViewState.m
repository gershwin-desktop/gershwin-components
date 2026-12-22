/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLViewState.m - what the window shows for a state: the transport
 * buttons, the status display, the empty list's message and its rows,
 * the views of each source, and the repeat button.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SLViewState.h"

static SLViewInputs *inputs(void)
{
  SLViewInputs *in = [[SLViewInputs new] autorelease];
  in.playbackState = PlayerPlaybackEmpty;
  in.source = SLSourceMusic;
  in.viewMode = SLViewModeList;
  return in;
}

static SLViewInputs *playing(void)
{
  SLViewInputs *in = inputs();
  in.playbackState = PlayerPlaybackPlaying;
  in.nowPlayingTitle = @"Tide";
  in.nowPlayingArtist = @"Harbor";
  in.nowPlayingAlbum = @"Coast";
  in.position = 65;
  in.duration = 200;
  in.hasNext = YES;
  in.rowCount = 10;
  in.sourceCount = 10;
  return in;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("idle")
    SLViewState *s = [SLViewState stateWithInputs: inputs()];
    PASS(!s.playShowsPause && !s.playEnabled && !s.nextEnabled && !s.previousEnabled,
         "an empty library has nothing to play");
    PASS_EQUAL(s.displayTitle, @"SoundLibrary", "the display names the program");
    PASS(s.displaySubtitle == nil && !s.showsPosition, "and shows no position");
    PASS(s.detailLine == nil, "no artist or album line");
    SLViewInputs *in = inputs();
    in.rowCount = 3;
    in.sourceCount = 3;
    PASS([SLViewState stateWithInputs: in].playEnabled, "with songs listed, play starts them");
  END_SET("idle")

  START_SET("playing")
    SLViewState *s = [SLViewState stateWithInputs: playing()];
    PASS(s.playShowsPause && [s.playTitle isEqual: @"Pause"], "play turns into pause");
    PASS(s.nextEnabled && s.previousEnabled, "next and previous work");
    PASS_EQUAL(s.displayTitle, @"Tide", "the song on the first line");
    PASS_EQUAL(s.displaySubtitle, @"Harbor", "the artist on the second");
    SLViewInputs *in = playing();
    in.subtitleTick = 1;
    PASS_EQUAL([SLViewState stateWithInputs: in].displaySubtitle, @"Coast",
               "then the album, in turn");
    PASS_EQUAL(s.detailLine, @"Harbor - Coast", "artist and album on one line for Now Playing");
    in.subtitleTick = 0;
    in.nowPlayingAlbum = nil;
    PASS_EQUAL([SLViewState stateWithInputs: in].detailLine, @"Harbor", "only what is known");
    in.nowPlayingArtist = nil;
    PASS_EQUAL([SLViewState stateWithInputs: in].detailLine, @"", "empty, but not nil, while playing");
    in = playing();
    in.subtitleTick = 1;
    PASS_EQUAL(s.elapsedText, @"1:05", "the time played");
    PASS_EQUAL(s.remainingText, @"3:20", "and the length");
    in.showsRemaining = YES;
    PASS_EQUAL([SLViewState stateWithInputs: in].remainingText, @"-2:15",
               "or the time left, when clicked");
    PASS(s.showsPosition && s.seekEnabled && s.seekMax == 200 && s.seekValue == 65,
         "the position bar can seek");
    in = playing();
    in.playbackState = PlayerPlaybackPaused;
    s = [SLViewState stateWithInputs: in];
    PASS(!s.playShowsPause && s.seekEnabled, "paused: play again, still seekable");
    in.playbackState = PlayerPlaybackOpening;
    s = [SLViewState stateWithInputs: in];
    PASS(s.playShowsPause && !s.seekEnabled && [s.displaySubtitle isEqual: @"Opening..."],
         "opening: no seeking yet");
    in.pausePending = YES;
    PASS(![SLViewState stateWithInputs: in].playShowsPause, "unless pause was pressed meanwhile");
    in = playing();
    in.live = YES;
    in.duration = 0;
    s = [SLViewState stateWithInputs: in];
    PASS(!s.seekEnabled && [s.remainingText isEqual: @"Live"], "a live stream has no length");
    in = playing();
    in.buffering = YES;
    PASS_EQUAL([SLViewState stateWithInputs: in].displaySubtitle, @"Buffering...", "buffering");
    in = playing();
    in.playbackState = PlayerPlaybackStopped;
    in.errorText = @"The file cannot be read";
    s = [SLViewState stateWithInputs: in];
    PASS_EQUAL(s.displaySubtitle, @"The file cannot be read", "a failure is shown in the display");
    in.position = 500;
    in.errorText = nil;
    in.playbackState = PlayerPlaybackPlaying;
    PASS([SLViewState stateWithInputs: in].seekValue == 200, "the position never passes the end");
  END_SET("playing")

  START_SET("the empty list")
    SLViewInputs *in = inputs();
    SLViewState *s = [SLViewState stateWithInputs: in];
    PASS([s.emptyMessage hasPrefix: @"Your music library is empty."], "an empty library says how to fill it");
    PASS(!s.alternatingRows, "and has no row stripes under the message");
    in.source = SLSourcePlaylist;
    PASS([[SLViewState stateWithInputs: in].emptyMessage hasPrefix: @"This playlist is empty."],
         "an empty playlist says songs can be dragged there");
    in.source = SLSourceSmartPlaylist;
    PASS([[SLViewState stateWithInputs: in].emptyMessage rangeOfString: @"rules"].location != NSNotFound,
         "an empty smart playlist names its rules");
    in.source = SLSourceMusic;
    in.sourceCount = 5;
    in.searchText = @"zzz";
    PASS_EQUAL([SLViewState stateWithInputs: in].emptyMessage, @"No items match \"zzz\".",
               "a search without results says so");
    in.rowCount = 2;
    s = [SLViewState stateWithInputs: in];
    PASS(s.emptyMessage == nil && s.alternatingRows, "rows: stripes, no message");
    PASS(s.listEmptyMessage == nil && s.listAlternatingRows, "the list as well");

    in.viewMode = SLViewModeGrid;
    s = [SLViewState stateWithInputs: in];
    PASS(s.emptyMessage == nil, "the grid has covers");
    PASS_EQUAL(s.listEmptyMessage, @"Choose an album to see its songs.",
               "while no cover is chosen, the list below says what it is for");
    PASS(!s.listAlternatingRows, "without stripes");
    in.coversChosen = YES;
    s = [SLViewState stateWithInputs: in];
    PASS(s.listEmptyMessage == nil && s.listAlternatingRows, "a chosen album's songs: a list as usual");
    in.coversChosen = NO;
    in.source = SLSourcePodcasts;
    PASS([SLViewState stateWithInputs: in].listEmptyMessage == nil, "podcasts list their episodes elsewhere");
    in.source = SLSourceMusic;
    in.viewMode = SLViewModeFlow;
    PASS([SLViewState stateWithInputs: in].listEmptyMessage == nil, "below Album Flow every song is listed");
    in.viewMode = SLViewModeGrid;
    in.rowCount = 0;
    s = [SLViewState stateWithInputs: in];
    PASS_EQUAL(s.listEmptyMessage, s.emptyMessage, "no covers at all: the source's own message");
  END_SET("the empty list")

  START_SET("views and status")
    SLViewInputs *in = playing();
    in.viewMode = SLViewModeFlow;
    in.browserWanted = YES;
    in.shownSeconds = 3.2 * 86400;
    in.shownBytes = (long long)(5.6 * 1024 * 1024 * 1024);
    SLViewState *s = [SLViewState stateWithInputs: in];
    PASS(s.showsFlow && !s.showsGrid && s.showsBrowser, "Album Flow over the list, with the browser");
    PASS_EQUAL(s.statusLine, @"10 songs, 3.2 days, 5.6 GB", "the status line");
    PASS_EQUAL(s.searchPlaceholder, @"Search", "searching everything");
    in.searchScope = SLSearchComposers;
    PASS_EQUAL([SLViewState stateWithInputs: in].searchPlaceholder, @"Search Composers",
               "the scope is named in the field");
    in.viewMode = SLViewModeGrid;
    PASS([SLViewState stateWithInputs: in].showsGrid, "the album grid");
    in.viewMode = SLViewModeAlbum;
    s = [SLViewState stateWithInputs: in];
    PASS(s.showsAlbums && !s.showsGrid && !s.showsFlow, "the list grouped by album");
    PASS(s.viewMode == SLViewModeAlbum && s.albumViewEnabled, "as chosen");
    in.source = SLSourcePodcasts;
    s = [SLViewState stateWithInputs: in];
    PASS(s.showsAlbums && s.viewModesEnabled && !s.showsBrowser && !s.browserEnabled,
         "podcasts by their episodes too, without a browser");
    in.viewMode = SLViewModeFlow;
    PASS([SLViewState stateWithInputs: in].showsFlow, "and in Album Flow");
    in.rowCount = 2;
    in.shownBytes = (long long)(1.5 * 1024 * 1024);
    PASS_EQUAL([SLViewState stateWithInputs: in].statusLine, @"2 podcasts, 1.5 MB downloaded",
               "podcasts and the space their downloads take");
    in.rowCount = 1;
    in.shownBytes = 0;
    PASS_EQUAL([SLViewState stateWithInputs: in].statusLine, @"1 podcast", "nothing downloaded");
    in.source = SLSourceComingUp;
    in.viewMode = SLViewModeGrid;
    s = [SLViewState stateWithInputs: in];
    PASS(s.showsGrid && s.browserEnabled, "what is coming up, as covers");
    in.rowCount = 0;
    in.sourceCount = 0;
    in.searchText = @"";
    PASS([[SLViewState stateWithInputs: in].emptyMessage hasPrefix: @"Nothing is coming up."],
         "nothing coming up says so");
    in.rowCount = 10;
    in.sourceCount = 10;
    in.source = SLSourceRadio;
    s = [SLViewState stateWithInputs: in];
    PASS(s.showsGrid && !s.showsBrowser && s.viewModesEnabled && !s.albumViewEnabled,
         "radio as a grid of station icons, without a browser or the Album view");
    in.viewMode = SLViewModeAlbum;
    s = [SLViewState stateWithInputs: in];
    PASS(!s.showsAlbums && !s.showsGrid && !s.showsFlow && s.viewMode == SLViewModeList,
         "a station has no songs to group: the list instead");
    in.viewMode = SLViewModeFlow;
    PASS([SLViewState stateWithInputs: in].showsFlow, "and the icons in Album Flow");
    PASS_EQUAL(s.statusLine, @"10 stations", "of stations");
    PASS_EQUAL(s.searchPlaceholder, @"Search Stations", "searched as such");
  END_SET("views and status")

  START_SET("repeat")
    PASS(SLRepeatModeAfter(SLRepeatOff) == SLRepeatAll && SLRepeatModeAfter(SLRepeatAll) == SLRepeatOne
         && SLRepeatModeAfter(SLRepeatOne) == SLRepeatOff, "off, all, one, off");
    SLViewInputs *in = inputs();
    in.repeatMode = SLRepeatOne;
    in.shuffle = YES;
    SLViewState *s = [SLViewState stateWithInputs: in];
    PASS(s.repeatMode == SLRepeatOne && s.shuffleOn, "the buttons show the modes");
    PASS_EQUAL(s.repeatToolTip, @"Repeat the current song", "and say what they do");
  END_SET("repeat")

  START_SET("the Controls menu's next and previous")
    SLViewState *s = [SLViewState stateWithInputs: playing()];
    PASS_EQUAL(s.nextMenuTitle, @"Next Song", "songs go on to the next song");
    PASS_EQUAL(s.previousMenuTitle, @"Previous Song", "and back");
    PASS(s.nextMenuEnabled && s.previousMenuEnabled, "as the buttons do");
    SLViewInputs *in = playing();
    in.episode = YES;
    in.hasNextEpisode = NO;
    s = [SLViewState stateWithInputs: in];
    PASS_EQUAL(s.nextMenuTitle, @"Next Episode", "an episode goes on to the next episode");
    PASS(!s.nextMenuEnabled, "only when Up Next has one");
    PASS_EQUAL(s.previousMenuTitle, @"Play from Start", "and back to its own start");
    PASS(s.previousMenuEnabled, "which it always can");
    in.hasNextEpisode = YES;
    PASS([SLViewState stateWithInputs: in].nextMenuEnabled, "with Up Next it can");
    in.playbackState = PlayerPlaybackStopped;
    in.episode = NO;
    s = [SLViewState stateWithInputs: in];
    PASS_EQUAL(s.nextMenuTitle, @"Next Song", "stopped, the songs again");
  END_SET("the Controls menu's next and previous")

  START_SET("the view of each source")
    PASS_EQUAL(SLViewModeKey(SLSourceMusic, nil), @"Music", "the music by its kind");
    PASS_EQUAL(SLViewModeKey(SLSourcePodcasts, @"X"), @"Podcasts", "podcasts too, whatever the ID");
    PASS_EQUAL(SLViewModeKey(SLSourceComingUp, nil), @"Coming Up", "and what is coming up");
    PASS_EQUAL(SLViewModeKey(SLSourcePlaylist, @"A1B2"), @"Playlist A1B2", "a playlist by its ID");
    PASS_EQUAL(SLViewModeKey(SLSourceSmartPlaylist, @"C3"), @"Playlist C3", "smart ones alike");
    PASS_EQUAL(SLViewModeKey(SLSourceFolder, @"D4"), @"Playlist D4", "and folders");
    NSDictionary *modes = [NSDictionary dictionaryWithObjectsAndKeys:
      [NSNumber numberWithInteger: SLViewModeGrid], @"Music",
      [NSNumber numberWithInteger: 42], @"Radio",
      @"nonsense", @"Playlist A1B2", nil];
    PASS(SLStoredViewMode(modes, @"Music", SLViewModeList) == SLViewModeGrid, "the remembered view");
    PASS(SLStoredViewMode(modes, @"Podcasts", SLViewModeFlow) == SLViewModeFlow,
         "the fallback for a source not seen yet");
    PASS(SLStoredViewMode(modes, @"Radio", SLViewModeList) == SLViewModeList, "not a view: the fallback");
    PASS(SLStoredViewMode(modes, @"Playlist A1B2", SLViewModeList) == SLViewModeList, "nor is a string");
    PASS(SLStoredViewMode(nil, nil, SLViewModeGrid) == SLViewModeGrid, "nothing remembered at all");
    modes = [NSDictionary dictionaryWithObject: [NSNumber numberWithInteger: SLViewModeAlbum]
                                        forKey: @"Music"];
    PASS(SLStoredViewMode(modes, @"Music", SLViewModeList) == SLViewModeAlbum, "the Album view too");
  END_SET("the view of each source")

  [arp release];
  return 0;
}
