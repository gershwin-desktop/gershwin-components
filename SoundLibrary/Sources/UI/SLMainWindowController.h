/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLMainWindowController_h
#define SLMainWindowController_h

#import <AppKit/AppKit.h>

@class SLViewState;
@class SLLibraryStore;
@class SLPlaybackController;
@class SLImporter;
@class SLTrack;

/**
 * The library window: sources on the left, the top bar with the transport
 * and the status display, the column browser, Album Flow or the album
 * grid, the song list and the status line.  What it shows is worked out
 * by SLViewState; this class builds the views and wires them.
 */
@interface SLMainWindowController : NSObject <NSWindowDelegate>

@property (nonatomic, readonly) NSWindow *window;

- (instancetype)initWithStore:(SLLibraryStore *)store
                     playback:(SLPlaybackController *)playback
                     importer:(SLImporter *)importer;
- (void)showWindow;

/// The songs chosen in the list (or the album chosen in the grid).
- (NSArray *)selectedTracks;
/// Brings everything the window shows up to date with the playback.
- (void)playbackDidChange;
/// The library changed: lists, browser and status line again.
- (void)libraryDidChange;
/// Songs were marked as missing or found: the marks are drawn again.
- (void)missingFilesDidChange;
- (void)importProgress:(NSUInteger)done of:(NSUInteger)total;
/// Long work in the background, shown in the status line; nil when over.
- (void)showActivity:(NSString *)activity;
/// Shows a message in the status line for a few seconds.
- (void)showNotice:(NSString *)notice;
- (void)stationsDidChange;
/// The icon of the station at INDEX arrived: drawn where it is shown.
- (void)iconOfStationDidLoad:(NSUInteger)index;

/// Menu and button actions the application delegate forwards
- (IBAction)playPause:(id)sender;
- (IBAction)nextTrack:(id)sender;
- (IBAction)previousTrack:(id)sender;
- (IBAction)stopPlayback:(id)sender;
- (IBAction)toggleShuffle:(id)sender;
- (IBAction)cycleRepeat:(id)sender;
- (IBAction)setRepeatOff:(id)sender;
- (IBAction)setRepeatAll:(id)sender;
- (IBAction)setRepeatOne:(id)sender;
- (IBAction)increaseVolume:(id)sender;
- (IBAction)decreaseVolume:(id)sender;
- (IBAction)newPlaylist:(id)sender;
- (IBAction)newPlaylistFromSelection:(id)sender;
- (IBAction)newPlaylistFolder:(id)sender;
- (IBAction)newSmartPlaylist:(id)sender;
- (IBAction)editSmartPlaylist:(id)sender;
- (IBAction)renamePlaylist:(id)sender;
- (IBAction)exportPlaylist:(id)sender;
- (IBAction)printSongList:(id)sender;
- (IBAction)deletePlaylist:(id)sender;
- (IBAction)getInfo:(id)sender;
- (IBAction)delete:(id)sender;
- (IBAction)selectAll:(id)sender;
- (IBAction)showAsList:(id)sender;
- (IBAction)showAsAlbums:(id)sender;
- (IBAction)showAsGrid:(id)sender;
- (IBAction)showAsFlow:(id)sender;
- (IBAction)toggleBrowser:(id)sender;
- (IBAction)toggleArtwork:(id)sender;
- (IBAction)toggleBrowserComposer:(id)sender;
- (IBAction)toggleDuplicates:(id)sender;
- (IBAction)setSearchScopeFromMenu:(id)sender;
- (IBAction)goToCurrentSong:(id)sender;
- (IBAction)focusSearch:(id)sender;
- (IBAction)setRatingFromMenu:(id)sender;

@end

@interface SLMainWindowController (MiniPlayer)
/// Shows what the main window shows of playback, if the mini player is built.
- (void)updateMiniPlayer:(SLViewState *)state;
/// Swaps the main window for a small one with the controls and display.
- (IBAction)toggleMiniPlayer:(id)sender;
/// Shows the mini player when it was open at the last quit.
- (void)restoreMiniPlayer;
@end

@interface SLMainWindowController (NowPlaying)
/// Shows the song that plays in the Now Playing window, if it is open.
- (void)updateNowPlaying:(SLViewState *)state;
/// Opens the window with the large artwork of the song that plays.
- (IBAction)showNowPlaying:(id)sender;
@end

/// Podcasts (SLMainWindowController+Streams.m)
@interface SLMainWindowController (Podcasts)
/// The podcast episode that played ran out: Up Next goes on.
- (void)podcastEpisodeDidEnd;
/// Keeps the place in the episode that plays before the program ends.
- (void)notePodcastPositionBeforeQuitting;
/// The chapters of the episode that plays, to jump to.
- (void)fillChaptersMenu:(NSMenu *)menu;
/// The speeds the Speed menu offers, in hundredths.
+ (NSArray *)episodeSpeedTags;
- (IBAction)skipBack:(id)sender;
- (IBAction)skipForward:(id)sender;
- (IBAction)previousChapter:(id)sender;
- (IBAction)nextChapter:(id)sender;
- (IBAction)setEpisodeSpeedFromMenu:(id)sender;
@end

#endif /* SLMainWindowController_h */
