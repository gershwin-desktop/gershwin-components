/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PlayerController_h
#define PlayerController_h

#import <AppKit/AppKit.h>
#import "ItemFlowView.h"
#import "RadioManager.h"
#import "YTDLPBackend.h"
#import "PreferencesController.h"
#import "PlayerSession.h"
#import "PlayerViewState.h"
#import "PlayerViews.h"
#import "PlayerToolbar.h"
#import "PlayerMediaRemote.h"
#import "CaptureWindowController.h"

#import "PodcastManager.h"

@class RadioStation;
@class Podcast;
@class PodcastEpisode;
@class Audiobook;
@class AudiobookPlayback;
@class PodcastPlaybackMemory;
@class PodcastQueue;

/**
 * The player window: shows what the PlayerSession (local files and stream
 * URLs) or the RadioManager (Internet radio mode) is doing and forwards the
 * user's commands to them.
 */
@interface PlayerController : NSObject <NSWindowDelegate, ItemFlowViewDataSource,
    CaptureWindowControllerDelegate,
    ItemFlowViewDelegate, RadioManagerDelegate, YTDLPBackendDelegate,
    PlayerSessionDelegate, PlayerContentViewController, PlayerMediaRemoteTarget,
    PodcastManagerDelegate, NSTableViewDataSource, NSTableViewDelegate>
{
    PlayerWindow *mainWindow;
    PlayerContentView *contentView;

    // Cover art carousel and video
    ItemFlowView *flowView;
    // The toolbars of the radio and podcast screens, which hold their
    // search fields and buttons; the local player has none
    PlayerToolbars *toolbars;
    // Set while a toolbar comes or goes, which resizes the window twice
    // before the layout that follows it
    BOOL switchingToolbar;
    NSView *videoView;
    VideoRenderView *videoRenderView;
    NSProgressIndicator *progressIndicator;

    // Track information
    NSTextField *titleLabel;
    NSTextField *artistLabel;
    NSTextField *albumLabel;
    NSTextField *detailsLabel;

    // Position
    NSTextField *currentTimeLabel;
    NSSlider *timeSlider;
    NSTextField *totalTimeLabel;

    // Transport
    NSButton *previousButton;
    NSButton *playButton;
    NSButton *stopButton;
    NSButton *nextButton;
    NSImage *playImage;
    NSImage *pauseImage;

    // Bottom row
    NSTextField *volumeLabel;
    NSSlider *volumeSlider;
    NSButton *muteCheckbox;

    // Full screen
    BOOL isFullscreen;

    // Local playback
    PlayerSession *session;
    NSMutableDictionary *coverImages;     // playlist item -> NSImage
    NSMutableDictionary *streamTitles;    // stream URL -> title from yt-dlp
    NSTimer *positionTimer;
    NSUInteger pendingFlowIndex;
    BOOL suppressFlowSelection;
    // Inputs of the view besides the session: the current item as shown,
    // its details line, and files being dragged over the window
    NSString *currentItemName;
    NSString *currentItemDetails;
    BOOL dragHover;
    BOOL showingVideo;         // the local item's picture replaces the covers
    // The screen whose views are shown now, so -render switches them only
    // when the model says another one
    PlayerViewScreen shownScreen;
    BOOL shownFullscreen;
    BOOL shownVideo;
    BOOL screenShown;

    // Internet radio
    PlayerMode playerMode;
    NSTextField *searchField;
    NSTextField *statusLabel;
    NSTextField *radioTextLabel;
    RadioStation *pendingRadioStation;
    // The station of the last run, selected (and played, if it played at
    // quit) once the stations are there
    RadioStation *restoredRadioStation;
    BOOL resumeRadioPlayback;

    // Podcasts: search/subscriptions carousel (shares flowView above) and,
    // once a show is drilled into, an episode table in its place
    NSSearchField *podcastSearchField;
    NSButton *subscribeButton;
    NSButton *backButton;
    NSScrollView *episodeScrollView;
    NSTableView *episodeTableView;
    NSScrollView *showNotesScrollView;
    NSTextView *showNotesTextView;
    PlayerTimelineView *podcastTimelineView;
    PodcastEpisode *currentPlayingEpisode;
    // The show currentPlayingEpisode belongs to; kept apart from
    // PodcastManager's currentShow because Back returns to the Shows
    // screen (clearing currentShow) without stopping playback
    Podcast *currentPlayingPodcast;
    // Set once at launch from the defaults saved at the last quit; consumed
    // (seeked to, then cleared) the first time any episode starts playing
    NSString *pendingResumeEpisodeIdentifier;
    NSTimeInterval pendingResumePosition;
    BOOL pendingResumeShouldPlay;
    // What is kept of the episode that plays, and Up Next, as SoundLibrary
    // keeps them, in the files both programs share
    PodcastPlaybackMemory *podcastMemory;
    PodcastQueue *podcastQueue;
    // The episode list shows Up Next rather than a show's episodes
    BOOL showingUpNext;

    // Audiobooks: a session of their own, so the music playlist is left
    // as it is; the list of books, and once one is opened its chapters
    // and bookmarks in its place
    PlayerSession *bookSession;
    AudiobookPlayback *bookPlayback; // the book in bookSession
    Audiobook *shownBook;          // the book whose chapters are shown; nil: the list
    NSScrollView *bookScrollView;
    PlayerContextTableView *bookTableView;
    NSScrollView *chapterScrollView;
    PlayerContextTableView *chapterTableView;
    NSScrollView *bookmarkScrollView;
    PlayerContextTableView *bookmarkTableView;
    NSButton *booksBackButton;
    NSButton *addBookmarkButton;
    NSPopUpButton *speedPopUp;
    PlayerTimelineView *bookTimelineView;
    NSTimer *bookSaveTimer;
    NSMutableDictionary *bookCovers;   // identifier -> NSImage
    NSUInteger shownChapterIndex;      // marked in the chapter list
    NSUInteger booksBeingAdded;

    // Streaming sites
    YTDLPBackend *ytdlpBackend;
    PreferencesController *preferencesController;

    // Quit-time fade-out of running sound
    BOOL quittingAfterFade;
    NSTimer *fadeTimer;
    NSDate *fadeStartDate;
    float fadeStartVolume;

    // Remote control for other programs in this session (GSMediaPlayer2,
    // MediaRemote/PROTOCOL.md): Whisper pauses us while its mic is open
    PlayerMediaRemote *mediaRemote;
    GSMediaPlayer2Server *mediaRemoteServer;

    // File > New Movie Recording, nil while its window is closed
    CaptureWindowController *captureController;
}

@property (nonatomic, readonly) NSWindow *mainWindow;

// Player commands (menu items and buttons)
- (IBAction)openFile:(id)sender;
- (IBAction)openURL:(id)sender;
- (IBAction)openPreferences:(id)sender;
- (IBAction)playPause:(id)sender;
- (IBAction)stop:(id)sender;
- (IBAction)nextTrack:(id)sender;
- (IBAction)previousTrack:(id)sender;
- (IBAction)seekToTime:(id)sender;
- (IBAction)increaseVolume:(id)sender;
- (IBAction)decreaseVolume:(id)sender;
- (IBAction)volumeChanged:(id)sender;
- (IBAction)toggleMute:(id)sender;
- (IBAction)toggleRepeat:(id)sender;
- (IBAction)toggleShuffle:(id)sender;
- (IBAction)toggleFullscreen:(id)sender;
/// Replaces the playlist with these files (folders are searched) and plays.
- (BOOL)openPaths:(NSArray *)paths;

@end

/// Internet radio mode, in PlayerController+Radio.m
@interface PlayerController (Radio)
- (IBAction)toggleRadioMode:(id)sender;
- (void)createRadioViews;
/// Radio mode as it was left: the last search and station, playing again
/// when `resume` and it played when the app quit.
- (void)setUpRadioModeResuming:(BOOL)resume;
- (void)tearDownRadioMode;
- (void)layoutRadioMode;
- (void)radioPlayPause;
- (void)radioStop;
- (void)radioNextStation;
- (void)radioPreviousStation;
- (void)radioSelectStationAtIndex:(NSUInteger)index;
- (void)rebuildRadioStationMenu;
- (BOOL)validateRadioMenuItem:(NSMenuItem *)item;
@end

/// Podcast search/subscribe/stream mode, in PlayerController+Podcast.m
@interface PlayerController (Podcast)
- (IBAction)toggleBrowsePodcasts:(id)sender;
- (void)createPodcastViews;
/// Podcast mode as it was left: the last search and show, resuming the
/// episode and position saved at quit when `resume` and it was playing.
- (void)setUpPodcastModeResuming:(BOOL)resume;
- (void)tearDownPodcastMode;
- (void)layoutPodcastMode;
- (void)podcastPlayPause;
- (void)podcastStop;
- (void)podcastNextEpisode;
- (void)podcastPreviousEpisode;
- (void)rebuildPodcastSubscriptionMenu;
- (BOOL)validatePodcastMenuItem:(NSMenuItem *)item;
/// Search results while the podcast search field has a query, else the
/// subscriptions - whichever the Shows screen (the flowView) is showing.
- (NSArray *)podcastShowsList;
/// Browsing (arrow keys) rested on this show; drills into its episodes
/// shortly, unless the selection moves on first.
- (void)podcastBrowseToShowAtIndex:(NSUInteger)index;
- (void)podcastDidStartPlayingEpisode;
- (void)podcastDidStop;
- (void)podcastDidFailWithError:(NSString *)errorMessage;
/// Called from -applicationShouldTerminate: before playback stops, so
/// the next launch can resume it.
- (void)savePodcastPlaybackStateForQuit;
/// Keeps the place of the episode that plays and marks it played once
/// heard; from the position timer.
- (void)notePodcastProgress;
/// The episode list is on screen: a show's episodes or Up Next.
- (BOOL)podcastShowsEpisodeList;
/// The Podcasts menu's commands SoundLibrary has too
- (BOOL)isPodcastMenuItem:(NSMenuItem *)item;
@end

/// Audiobooks, in PlayerController+Audiobook.m
@interface PlayerController (Audiobook)
- (IBAction)toggleBrowseAudiobooks:(id)sender;
- (IBAction)addAudiobook:(id)sender;
- (IBAction)removeAudiobook:(id)sender;
- (IBAction)previousChapter:(id)sender;
- (IBAction)nextChapter:(id)sender;
- (IBAction)addBookmark:(id)sender;
- (IBAction)increaseSpeed:(id)sender;
- (IBAction)decreaseSpeed:(id)sender;
- (IBAction)setPlaybackSpeed:(id)sender;
- (void)createAudiobookViews;
/// The books, and the book of the last run chosen again (playing when
/// `resume` and it played at quit).
- (void)setUpAudiobookModeResuming:(BOOL)resume;
- (void)tearDownAudiobookMode;
- (void)layoutAudiobookMode;
- (void)audiobookPlayPause;
- (void)audiobookStop;
- (void)audiobookSkipBy:(NSTimeInterval)seconds;
- (PlayerViewInputs)audiobookViewInputs;
- (void)showAudiobookPosition:(PlayerViewState)view;
/// Adds the files and folders as books (a drop on the books screen).
- (void)addAudiobookPaths:(NSArray *)paths;
- (void)rebuildAudiobookMenu;
/// The Audiobooks menu's items, File > Add Audiobook... and the books
- (BOOL)isAudiobookMenuItem:(NSMenuItem *)item;
- (BOOL)validateAudiobookMenuItem:(NSMenuItem *)item;
/// The book session's messages, from PlayerController's session delegate
- (void)audiobookSessionDidChangeState;
- (void)audiobookSessionDidChangeTrack;
/// Keeps where the book is, before the app quits.
- (void)saveAudiobookStateForQuit;
- (NSInteger)audiobookNumberOfRowsInTableView:(NSTableView *)tableView;
- (id)audiobookTableView:(NSTableView *)tableView objectValueForTableColumn:(NSTableColumn *)column
                     row:(NSInteger)row;
- (void)audiobookTableView:(NSTableView *)tableView willDisplayCell:(id)cell
            forTableColumn:(NSTableColumn *)column row:(NSInteger)row;
@end

#endif /* PlayerController_h */
