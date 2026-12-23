/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLViewState_h
#define SLViewState_h

#import <Foundation/Foundation.h>
#import "PlayerPlaybackMachine.h"
#import "SLSongList.h"

/// What the source list has chosen.
typedef NS_ENUM(NSInteger, SLSourceKind) {
    SLSourceMusic,
    SLSourcePodcasts,
    SLSourceRadio,
    SLSourcePlaylist,
    SLSourceSmartPlaylist,
    SLSourceFolder,
    /// The songs still to come, in playing order
    SLSourceComingUp
};

/// How the songs are shown.  The raw values are kept in the defaults.
typedef NS_ENUM(NSInteger, SLViewMode) {
    SLViewModeList,
    SLViewModeGrid,
    SLViewModeFlow,
    /// The list with each album's cover beside its songs
    SLViewModeAlbum
};

/// The raw values are kept in the defaults.
typedef NS_ENUM(NSInteger, SLRepeatMode) {
    SLRepeatOff,
    SLRepeatAll,
    SLRepeatOne
};

/// Which of a source's views is remembered under which name: the music,
/// podcasts and radio by their kind, each playlist (and folder) by its
/// persistent ID.
NSString *SLViewModeKey(SLSourceKind kind, NSString *playlistID);
/// The view remembered under KEY in MODES (name -> raw mode), FALLBACK
/// when none is, or what is there is not a view.
SLViewMode SLStoredViewMode(NSDictionary *modes, NSString *key, SLViewMode fallback);

/// The next repeat mode for a click on the repeat button: off, all, one.
SLRepeatMode SLRepeatModeAfter(SLRepeatMode mode);

/// Everything the window shows depends on.
@interface SLViewInputs : NSObject
@property (nonatomic, assign) PlayerPlaybackState playbackState;
@property (nonatomic, assign) BOOL pausePending;
@property (nonatomic, assign) BOOL buffering;
@property (nonatomic, assign) BOOL hasNext;
@property (nonatomic, assign) BOOL hasPrevious;
/// A podcast episode plays: the buttons skip within it.
@property (nonatomic, assign) BOOL episode;
/// Up Next holds an episode to play after it.
@property (nonatomic, assign) BOOL hasNextEpisode;
@property (nonatomic, copy) NSString *errorText;

@property (nonatomic, copy) NSString *nowPlayingTitle;
@property (nonatomic, copy) NSString *nowPlayingArtist;
@property (nonatomic, copy) NSString *nowPlayingAlbum;
/// A live stream: no length, no seeking.
@property (nonatomic, assign) BOOL live;
@property (nonatomic, assign) NSTimeInterval position;
@property (nonatomic, assign) NSTimeInterval duration;
/// The right-hand time counts down what is left rather than the length.
@property (nonatomic, assign) BOOL showsRemaining;
/// Which of artist and album the second line shows; it changes every
/// few seconds, as there is room for one only.
@property (nonatomic, assign) NSUInteger subtitleTick;

@property (nonatomic, assign) SLSourceKind source;
@property (nonatomic, copy) NSString *sourceName;
@property (nonatomic, assign) SLViewMode viewMode;
@property (nonatomic, assign) BOOL browserWanted;
@property (nonatomic, assign) BOOL artworkWanted;
@property (nonatomic, copy) NSString *searchText;
@property (nonatomic, assign) SLSearchScope searchScope;
/// Rows shown, and the songs of the source before search and browser.
@property (nonatomic, assign) NSUInteger rowCount;
@property (nonatomic, assign) NSUInteger sourceCount;
@property (nonatomic, assign) NSTimeInterval shownSeconds;
@property (nonatomic, assign) long long shownBytes;
@property (nonatomic, assign) BOOL hasSelection;
/// Whether any cover of the grid is chosen: the list below shows its songs.
@property (nonatomic, assign) BOOL coversChosen;

@property (nonatomic, assign) BOOL shuffle;
@property (nonatomic, assign) SLRepeatMode repeatMode;
@end

/// What the window shows for the inputs: a pure function of them, so
/// every case is tested without a window.
@interface SLViewState : NSObject
@property (nonatomic, readonly) BOOL playShowsPause;
@property (nonatomic, readonly) NSString *playTitle;
@property (nonatomic, readonly) BOOL playEnabled;
@property (nonatomic, readonly) BOOL nextEnabled;
@property (nonatomic, readonly) BOOL previousEnabled;
/// The Controls menu's next and previous say what they do: the next and
/// previous song, or while an episode plays the next of Up Next and the
/// episode's own start (its skips have items of their own).
@property (nonatomic, readonly) NSString *nextMenuTitle;
@property (nonatomic, readonly) NSString *previousMenuTitle;
@property (nonatomic, readonly) BOOL nextMenuEnabled;
@property (nonatomic, readonly) BOOL previousMenuEnabled;

/// The status display: two lines, the times and the position bar.
@property (nonatomic, readonly) NSString *displayTitle;
@property (nonatomic, readonly) NSString *displaySubtitle;
@property (nonatomic, readonly) NSString *elapsedText;
@property (nonatomic, readonly) NSString *remainingText;
/// Artist and album on one line, "Harbor - Coast", for the Now Playing
/// window, which has room for both; nil while nothing plays.
@property (nonatomic, readonly) NSString *detailLine;
@property (nonatomic, readonly) BOOL showsPosition;
@property (nonatomic, readonly) BOOL seekEnabled;
@property (nonatomic, readonly) double seekMax;
@property (nonatomic, readonly) double seekValue;

/// nil while the list has rows.
@property (nonatomic, readonly) NSString *emptyMessage;
@property (nonatomic, readonly) BOOL alternatingRows;
/// The song list's message and stripes: below the grid it shows only the
/// chosen albums' songs, so it can be empty while the source is not.
@property (nonatomic, readonly) NSString *listEmptyMessage;
@property (nonatomic, readonly) BOOL listAlternatingRows;
@property (nonatomic, readonly) BOOL showsBrowser;
@property (nonatomic, readonly) BOOL showsFlow;
@property (nonatomic, readonly) BOOL showsGrid;
/// The list grouped by album, the cover beside each group.
@property (nonatomic, readonly) BOOL showsAlbums;
@property (nonatomic, readonly) BOOL showsArtwork;
@property (nonatomic, readonly) BOOL viewModesEnabled;
/// The Album view is offered (not for radio: a station has no songs).
@property (nonatomic, readonly) BOOL albumViewEnabled;
/// The view the source is shown in, after what it offers.
@property (nonatomic, readonly) SLViewMode viewMode;
@property (nonatomic, readonly) BOOL browserEnabled;
@property (nonatomic, readonly) NSString *statusLine;
@property (nonatomic, readonly) NSString *searchPlaceholder;
@property (nonatomic, readonly) BOOL shuffleOn;
@property (nonatomic, readonly) SLRepeatMode repeatMode;
@property (nonatomic, readonly) NSString *repeatToolTip;

+ (instancetype)stateWithInputs:(SLViewInputs *)inputs;
@end

#endif /* SLViewState_h */
