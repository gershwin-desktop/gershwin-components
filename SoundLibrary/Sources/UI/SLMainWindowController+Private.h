/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLMainWindowController_Private_h
#define SLMainWindowController_Private_h

#import "SLMainWindowController.h"
#import "SLViewState.h"
#import "SLSongList.h"
#import "SLStatusDisplay.h"
#import "SLSongTableView.h"
#import "SLAlbumGridView.h"
#import "ItemFlowView.h"
#import "SLLayout.h"

@class SLLibrary;
@class SLAlbumRowLayout;
@class SLCoverItem;

/// The bottom bar and the mini player: the gray gradient the theme gives
/// toolbars, with a hairline on the side that meets the list.
@interface SLBottomBarView : NSView
@property (nonatomic, assign) BOOL hairlineAtTop;
@end

/// The bar between the covers and the list beneath them, dragged to
/// share the height between the two.
@interface SLPaneDivider : NSView
/// Called while dragging with where the divider should go, in the
/// coordinates of its superview.
@property (nonatomic, copy) void (^moved)(CGFloat y);
@end

/// Album Flow that plays the cover in front on a double click or Return,
/// as the grid does.
@interface SLFlowView : ItemFlowView
@property (nonatomic, copy) void (^played)(NSUInteger index);
/// Escape was pressed (it leaves full screen).
@property (nonatomic, copy) void (^escaped)(void);
@end

@class SLPodcastCenter;

/// The covers of the source in Album Flow on the whole screen, with the
/// song playing and the transport below them.
@interface SLMainWindowController (FullScreen)
- (IBAction)toggleFullScreen:(id)sender;
- (BOOL)canShowFullScreen;
- (void)updateFullScreen:(SLViewState *)s;
- (void)updateFullScreenCaption;
@end

/// The window's toolbar, its items showing the controls above.
@interface SLMainWindowController (Toolbar) <NSToolbarDelegate>
- (NSToolbar *)makeToolbar;
@end
@class PodcastEpisode;
@class Podcast;
@class PodcastQueue;
@class SLEpisodeNotesPanel;
@class RadioStation;
@class SLPlaylist;

/// The pasteboard type of songs dragged within the program: track IDs.
extern NSString *const SLTrackIDsPboardType;
/// Rows of Up Next dragged within it
extern NSString *const SLUpNextRowsPboardType;
/// Playlists dragged in the source list: their persistent IDs.
extern NSString *const SLPlaylistsPboardType;

/// One row of the source list.
@interface SLSourceItem : NSObject
@property (nonatomic, assign) SLSourceKind kind;
@property (nonatomic, assign) BOOL group;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, strong) SLPlaylist *playlist;
@property (nonatomic, strong) NSMutableArray *children;
@end

/// The source list; Delete and Backspace delete the chosen playlist.
@interface SLSourceListView : NSOutlineView
@end

/// The artwork pane; a click on it sends its action, which a plain image
/// view does not do in GNUstep.
@interface SLArtworkView : NSImageView
@end

@interface SLMainWindowController () <SLStatusDisplayDelegate, SLSongTableViewActions,
    NSSplitViewDelegate, NSTextFieldDelegate>

@property (nonatomic, strong) SLLibraryStore *store;
@property (nonatomic, strong) SLPlaybackController *playback;
@property (nonatomic, strong) SLImporter *importer;
@property (nonatomic, readonly) SLLibrary *library;

// Top bar
@property (nonatomic, strong) NSButton *previousButton;
@property (nonatomic, strong) NSButton *playButton;
@property (nonatomic, strong) NSButton *nextButton;
@property (nonatomic, strong) NSSlider *volumeSlider;
@property (nonatomic, strong) SLStatusDisplay *display;
@property (nonatomic, strong) NSSegmentedControl *viewModeControl;
@property (nonatomic, strong) NSSearchField *searchField;

// Sources
@property (nonatomic, strong) NSSplitView *splitView;
@property (nonatomic, strong) NSView *sourcePane;
@property (nonatomic, strong) NSOutlineView *sourceList;
@property (nonatomic, strong) NSScrollView *sourceScroll;
@property (nonatomic, strong) NSImageView *artworkView;
@property (nonatomic, strong) NSMutableArray *sourceGroups;
@property (nonatomic, strong) SLSourceItem *selectedSource;
/// The persistent IDs of the folders shown open.
@property (nonatomic, strong) NSMutableSet *openFolders;

// Songs
@property (nonatomic, strong) NSView *contentPane;
@property (nonatomic, strong) NSView *browserPane;
@property (nonatomic, strong) NSArray *browserTables;   // genre, artist, album
@property (nonatomic, strong) NSArray *browserValues;   // NSArray per column
@property (nonatomic, strong) ItemFlowView *flowView;
@property (nonatomic, strong) NSTextField *flowCaption;
@property (nonatomic, strong) NSScrollView *songScroll;
@property (nonatomic, strong) SLSongTableView *songTable;
@property (nonatomic, strong) NSScrollView *gridScroll;
@property (nonatomic, strong) SLAlbumGridView *gridView;
@property (nonatomic, strong) NSScrollView *stationScroll;
@property (nonatomic, strong) SLSongTableView *stationTable;
@property (nonatomic, strong) NSScrollView *showScroll;
@property (nonatomic, strong) NSScrollView *episodeScroll;
@property (nonatomic, strong) SLSongTableView *showTable;
@property (nonatomic, strong) SLSongTableView *episodeTable;
@property (nonatomic, strong) SLPaneDivider *paneDivider;
/// What sits above the divider ("Flow", "Grid", "Shows") -> the share of
/// the height it had last.
@property (nonatomic, strong) NSMutableDictionary *paneFractions;
@property (nonatomic, strong) SLPodcastCenter *podcastCenter;
@property (nonatomic, strong) NSTimer *podcastTimer;
/// The search text the list was last filtered with.
@property (nonatomic, copy) NSString *appliedSearch;
@property (nonatomic, strong) NSWindow *miniWindow;
@property (nonatomic, strong) SLStatusDisplay *miniDisplay;
@property (nonatomic, strong) NSButton *miniPrevious;
@property (nonatomic, strong) NSButton *miniPlay;
@property (nonatomic, strong) NSButton *miniNext;
@property (nonatomic, strong) NSSlider *miniVolume;
@property (nonatomic, strong) NSWindow *nowWindow;
@property (nonatomic, strong) NSImageView *nowArtwork;
@property (nonatomic, strong) NSTextField *nowTitle;
@property (nonatomic, strong) NSTextField *nowDetail;
@property (nonatomic, strong) NSTextField *nowTime;
@property (nonatomic, strong) NSButton *nowPrevious;
@property (nonatomic, strong) NSButton *nowPlay;
@property (nonatomic, strong) NSButton *nowNext;
// Full screen (+FullScreen)
@property (nonatomic, assign) BOOL fullScreen;
@property (nonatomic, strong) NSView *fullScreenStage;
@property (nonatomic, strong) NSTextField *fullScreenCaption;
@property (nonatomic, strong) SLStatusDisplay *fullScreenDisplay;
@property (nonatomic, strong) NSButton *fullScreenPrevious;
@property (nonatomic, strong) NSButton *fullScreenPlay;
@property (nonatomic, strong) NSButton *fullScreenNext;
@property (nonatomic, strong) NSButton *fullScreenExit;
@property (nonatomic, assign) SLViewMode viewModeBeforeFullScreen;
@property (nonatomic, assign) NSRect frameBeforeFullScreen;
@property (nonatomic, assign) BOOL toolbarShownBeforeFullScreen;
@property (nonatomic, assign) BOOL windowManagerFullScreen;

// Bottom bar
@property (nonatomic, strong) NSView *bottomBar;
@property (nonatomic, strong) NSButton *addPlaylistButton;
@property (nonatomic, strong) NSButton *shuffleButton;
@property (nonatomic, strong) NSButton *repeatButton;
@property (nonatomic, strong) NSButton *artworkButton;
@property (nonatomic, strong) NSButton *browserButton;
@property (nonatomic, strong) NSButton *fullScreenButton;
@property (nonatomic, strong) NSButton *subscribeButton;
/// Which episodes the podcast pane lists: all, unplayed, downloaded
@property (nonatomic, strong) NSPopUpButton *episodeFilterPopUp;
@property (nonatomic, strong) NSTextField *statusLabel;

// What the list shows
@property (nonatomic, copy) NSArray *sourceTracks;     // before search and browser
@property (nonatomic, copy) NSArray *displayedTracks;  // the songs, in the order shown
/// The list's rows: the songs, or in the Album view the songs of each
/// album and NSNull where an album is padded to its cover's height.
@property (nonatomic, copy) NSArray *songRows;
/// The Album view's rows by album, nil in the other views.
@property (nonatomic, strong) SLAlbumRowLayout *albumLayout;
@property (nonatomic, copy) NSArray *albums;           // of the rows, for flow and grid
/// What the grid and Album Flow show for the source (SLCoverItem).
@property (nonatomic, copy) NSArray *coverItems;
@property (nonatomic, copy) NSString *sortKey;
@property (nonatomic, assign) BOOL sortAscending;
@property (nonatomic, assign) SLViewMode viewMode;
/// Source name -> the view it was last seen in (see SLViewModeKey).
@property (nonatomic, strong) NSMutableDictionary *viewModes;
- (void)restoreViewModeOfSource;
- (void)setViewModeTo:(SLViewMode)mode;
@property (nonatomic, assign) BOOL browserWanted;
@property (nonatomic, assign) BOOL artworkWanted;
@property (nonatomic, assign) BOOL showsRemaining;
@property (nonatomic, assign) NSUInteger subtitleTick;
@property (nonatomic, assign) BOOL suppressFlowSelection;
@property (nonatomic, strong) SLViewState *viewState;
@property (nonatomic, copy) NSString *importStatus;
@property (nonatomic, assign) BOOL refilteringBrowser;
@property (nonatomic, strong) NSIndexSet *draggedRows;
/// The Podcast column, shown in the episode list in Up Next only
@property (nonatomic, strong) NSTableColumn *upNextShowColumn;
@property (nonatomic, strong) NSArray *podcastShows;     // what the show list lists
@property (nonatomic, strong) NSArray *podcastEpisodes;  // of the show chosen
/// The episode list's rows: the episodes of the show chosen, or in the
/// Album view those of every podcast and NSNull where one is padded.
@property (nonatomic, copy) NSArray *episodeRows;
/// The Album view's episodes by podcast, nil in the other views.
@property (nonatomic, strong) SLAlbumRowLayout *podcastLayout;
/// Up Next: the episodes to play after the one that plays
@property (nonatomic, strong) PodcastQueue *podcastQueue;
/// The episode that plays (or played last) and its show
@property (nonatomic, strong) PodcastEpisode *playingEpisode;
@property (nonatomic, strong) Podcast *playingShow;
/// The place in the episode last noted, and when the places were written
@property (nonatomic, assign) NSTimeInterval podcastNotedPosition;
@property (nonatomic, strong) NSDate *podcastPositionsSaved;
/// Episode Info, made when first asked for
@property (nonatomic, strong) SLEpisodeNotesPanel *episodeNotesPanel;
@property (nonatomic, assign) BOOL stationsRequested;
@property (nonatomic, assign) SLSearchScope searchScope;
@property (nonatomic, assign) BOOL browserShowsComposer;
@property (nonatomic, assign) BOOL showingDuplicates;
@property (nonatomic, strong) NSButton *showAllButton;

// Shared, in SLMainWindowController.m
- (void)updateView;
/// The picture beside the sources, for what is chosen or plays
- (void)updateArtwork;
- (void)layoutContent;
- (NSButton *)barButtonWithGlyph:(NSString *)glyph action:(SEL)action toolTip:(NSString *)tip;
- (NSButton *)transportButton:(NSString *)glyph diameter:(CGFloat)d action:(SEL)action
                      toolTip:(NSString *)tip;
- (void)volumeChanged:(id)sender;
- (NSScrollView *)scrollViewWithTable:(NSTableView *)table;
/// The divider was dragged to Y: the covers above it take that height.
- (void)paneDividerMovedTo:(CGFloat)y;

@end

/// The source list (SLMainWindowController+Sources.m)
// No protocols named: GNUstep declares every outline view method required
@interface SLMainWindowController (Sources)
- (void)buildSourceList;
- (void)reloadSources;
- (void)selectSourceItem:(SLSourceItem *)item;
- (SLSourceItem *)itemForPlaylist:(SLPlaylist *)playlist;
- (SLPlaylist *)selectedPlaylist;
- (NSMenu *)sourceListMenu;
/// Plays the chosen playlist from its first song.
- (IBAction)playSelectedPlaylist:(id)sender;
@end

/// The song list, the browser, Album Flow and the grid
/// (SLMainWindowController+Songs.m)
@interface SLMainWindowController (Songs) <NSTableViewDataSource, NSTableViewDelegate,
    SLAlbumGridViewDelegate, ItemFlowViewDataSource, ItemFlowViewDelegate>
- (void)buildSongViews;
- (void)reloadSongs;
- (void)refilter;
- (void)loadColumnSettings;
- (void)saveColumnSettings;
- (NSArray *)tracksForRows:(NSIndexSet *)rows;
- (void)playSelectionOrList;
- (void)selectTrackInList:(SLTrack *)track;
- (void)selectTracksInList:(NSArray *)tracks;
/// Whether the list shows only the songs of the covers chosen in the grid.
- (BOOL)listsChosenCovers;
/// Whether the covers are albums of songs, not podcasts or stations.
- (BOOL)coversAreSongs;
- (void)listSongsOfChosenCovers;
- (void)playCoverAtIndex:(NSUInteger)index;
- (void)syncFlowToSelection;
/// Whether the list is grouped by album beside the covers.
- (BOOL)groupsByAlbum;
/// Adds or removes the column the covers are drawn in.
- (void)showAlbumColumn:(BOOL)show;
- (void)showGroupColumn:(BOOL)show inTable:(SLSongTableView *)table title:(NSString *)title;
/// How many rows the picture of a group of the Album view spans.
- (NSUInteger)albumRowsNeededWithCover:(BOOL)cover;
/// Draws a group's picture and, without one, its names in the group
/// column of the Album view.
- (void)drawGroupImage:(NSImage *)image placeholder:(BOOL)placeholder title:(NSString *)title
              subtitle:(NSString *)subtitle inRect:(NSRect)rect;
/// The grid and Album Flow again from the cover items.
- (void)reloadCovers;
/// The picture of a cover item: the album's, the podcast's, the station's.
- (NSImage *)imageOfCoverItem:(SLCoverItem *)item;
/// The cover of the item that stands for OBJECT in the grid and the flow.
- (void)showCoverOfObject:(id)object;
/// Album Flow again from the albums, pictures included.
- (void)reloadFlow;
/// The browser's columns from left to right (SLBrowserColumn numbers).
- (NSArray *)browserColumnOrder;
- (void)updateFlowCaption;
- (BOOL)canReorderPlaylist;
- (void)writeTracks:(NSArray *)tracks toPasteboard:(NSPasteboard *)pboard;
- (NSArray *)tracksFromPasteboard:(NSPasteboard *)pboard;
@end

/// Radio and podcasts (SLMainWindowController+Streams.m)
@interface SLMainWindowController (Streams)
- (void)buildStreamViews;
- (void)reloadStreams;
- (void)searchStreams:(NSString *)text;
- (NSInteger)streamRowCount;
- (BOOL)isStreamTable:(NSTableView *)table;
- (NSInteger)numberOfRowsInStreamTable:(NSTableView *)table;
- (id)streamTable:(NSTableView *)table valueForColumn:(NSTableColumn *)column row:(NSInteger)row;
- (void)streamTableSelectionDidChange:(NSTableView *)table;
- (void)streamTableDoubleClicked:(NSTableView *)table;
/// The Controls menu's Next and Previous: songs as the buttons, while an
/// episode plays the next of Up Next and the episode's start
- (IBAction)nextFromMenu:(id)sender;
- (IBAction)previousFromMenu:(id)sender;
/// Dragging rows of Up Next to put it in order
- (BOOL)tableView:(NSTableView *)table writeUpNextRows:(NSIndexSet *)rows toPasteboard:(NSPasteboard *)pboard;
- (NSDragOperation)tableView:(NSTableView *)table validateUpNextDrop:(id<NSDraggingInfo>)info row:(NSInteger)row;
- (BOOL)tableView:(NSTableView *)table acceptUpNextDrop:(id<NSDraggingInfo>)info row:(NSInteger)row;
- (IBAction)subscribeToPodcast:(id)sender;
/// Asks for the address of a feed and subscribes to it once it reads as one.
- (IBAction)subscribeToPodcastFeed:(id)sender;
/// Subscriptions from and to OPML files, as other podcast programs keep them
- (IBAction)importPodcasts:(id)sender;
/// Removes every downloaded episode of the chosen show
- (IBAction)removePodcastDownloads:(id)sender;
/// Whether the podcast list shows search results, not the subscriptions
- (BOOL)searchingPodcasts;
- (IBAction)exportPodcasts:(id)sender;
- (IBAction)updatePodcasts:(id)sender;
- (IBAction)refreshPodcast:(id)sender;
- (IBAction)refreshAllPodcasts:(id)sender;
- (IBAction)unsubscribeFromPodcast:(id)sender;
- (IBAction)podcastSettings:(id)sender;
- (IBAction)playEpisodeNext:(id)sender;
- (IBAction)playEpisodeLater:(id)sender;
- (IBAction)removeFromUpNext:(id)sender;
/// Get Info in the podcast pane: the notes of the chosen episode
- (void)showEpisodeInfo;
/// Notes the place in the episode that plays, as playback goes on
- (void)notePodcastProgress;
- (BOOL)validateListeningItem:(NSMenuItem *)item;
- (BOOL)validatePodcastItem:(NSMenuItem *)item;
- (void)streamTable:(NSTableView *)table willDisplayCell:(id)cell column:(NSTableColumn *)column row:(NSInteger)row;
- (IBAction)downloadEpisode:(id)sender;
- (IBAction)deleteEpisodeDownload:(id)sender;
- (IBAction)markEpisodePlayed:(id)sender;
- (IBAction)markEpisodeUnplayed:(id)sender;
- (IBAction)markAllEpisodesPlayed:(id)sender;
- (IBAction)episodeFilterChosen:(id)sender;
- (IBAction)setEpisodeFilterFromMenu:(id)sender;
/// The episode selected in the podcast pane, nil if none.
- (PodcastEpisode *)chosenEpisode;
/// Every episode chosen in the podcast pane.
- (NSArray *)chosenEpisodes;
/// The cover items of the podcasts listed.
- (NSArray *)podcastCoverItems;
/// The podcast's picture, the generic one while it has none.
- (NSImage *)imageOfPodcast:(Podcast *)show;
/// Chooses the podcast in the show list, which loads its episodes.
- (void)choosePodcastAtIndex:(NSUInteger)index;
/// The icon of a station, Player's stand-in while it has none.
- (NSImage *)iconOfStation:(RadioStation *)station;
/// Fetches the icons of the stations shown, and only those.
- (void)prefetchIconsOfStationsInRange:(NSRange)range;
/// Chooses the station in the station list.
- (void)chooseStationAtIndex:(NSUInteger)index;
- (void)playStationAtIndex:(NSUInteger)index;
/// Plays the newest episode of a podcast, if its feed was read.
- (void)playNewestEpisodeOfPodcast:(Podcast *)show;
/// The episode list's rows again, grouped by podcast in the Album view.
- (void)reloadEpisodeRows;
/// Whether an item of the episode menu applies to the episode clicked.
- (BOOL)validateEpisodeItem:(NSMenuItem *)item;
@end

#endif /* SLMainWindowController_Private_h */
