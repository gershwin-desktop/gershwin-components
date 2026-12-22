/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLMainWindowController+Private.h"
#import "SLPrompt.h"
#import "SLPlaybackController.h"
#import "SLFormat.h"
#import "RadioManager.h"
#import "RadioStation.h"
#import "PodcastManager.h"
#import "Podcast.h"
#import "PodcastEpisode.h"
#import "PodcastFeedParser.h"
#import "PodcastLibrary.h"
#import "SLPodcastSettingsPanel.h"
#import "PodcastQueue.h"
#import "SLEpisodeNotesPanel.h"
#import "PodcastOPML.h"
#import "PodcastListening.h"
#import "PodcastChapter.h"
#import "PlayerResumeStore.h"
#import "SLEpisodeList.h"
#import "PodcastSharedFile.h"

/// How often, in seconds of listening, the place in an episode is noted
static const NSTimeInterval kNotePositionEvery = 10;
/// How often the noted places are written while an episode plays
static const NSTimeInterval kSavePositionsEvery = 30;
/// The speeds offered, in hundredths
static const NSInteger kSpeeds[] = {50, 75, 100, 125, 150, 175, 200, 250, 300};

/// The fourth choice of the episode filter: Up Next, in its own order
static const NSInteger kShowUpNext = 3;
#import "SLPodcastCenter.h"
#import "SLLibraryStore.h"
#import "SLPodcastDownloads.h"
#import "PlayerAsync.h"
#import "SLCovers.h"

@interface SLMainWindowController (StreamsDelegate) <PodcastManagerDelegate, SLPodcastCenterDelegate>
@end

@implementation SLMainWindowController (Streams)

- (SLSongTableView *)streamTableWithColumns:(NSArray *)columns
{
    SLSongTableView *t = [[SLSongTableView alloc] initWithFrame:NSMakeRect(0, 0, 600, 300)];
    for (NSArray *spec in columns) {
        NSTableColumn *c = [[NSTableColumn alloc] initWithIdentifier:spec[0]];
        [[c headerCell] setStringValue:spec[1]];
        [c setWidth:[spec[2] doubleValue]];
        [c setEditable:NO];
        [[c dataCell] setFont:METRICS_FONT_SYSTEM_REGULAR_11];
        [t addTableColumn:c];
    }
    [t setColumnAutoresizingStyle:NSTableViewLastColumnOnlyAutoresizingStyle];
    [t setRowHeight:METRICS_SMALL_ROW_HEIGHT];
    [t setActions:self];
    [t setDataSource:self];
    [t setDelegate:self];
    [t setTarget:self];
    [t setDoubleAction:@selector(streamDoubleClicked:)];
    return t;
}

- (void)buildStreamViews
{
    self.stationTable = [self streamTableWithColumns:@[@[@"icon", @"", @22], @[@"name", NSLocalizedString(@"Station", nil), @260],
                                                       @[@"subtext", NSLocalizedString(@"Description", nil), @400]]];
    NSImageCell *iconCell = [[NSImageCell alloc] initImageCell:nil];
    [iconCell setImageScaling:NSImageScaleProportionallyDown];
    [[self.stationTable tableColumnWithIdentifier:@"icon"] setDataCell:iconCell];
    self.stationScroll = [self scrollViewWithTable:self.stationTable];
    [self.contentPane addSubview:self.stationScroll];

    self.showTable = [self streamTableWithColumns:@[@[@"name", NSLocalizedString(@"Podcast", nil), @300],
                                                    @[@"artist", NSLocalizedString(@"Author", nil), @200],
                                                    @[@"unplayed", NSLocalizedString(@"Unplayed", nil), @70],
                                                    @[@"space", NSLocalizedString(@"Downloads", nil), @80],
                                                    @[@"state", @"", @160]]];
    self.episodeTable = [self streamTableWithColumns:@[@[@"played", @"", @34],
                                                       @[@"title", NSLocalizedString(@"Episode", nil), @340],
                                                       @[@"date", NSLocalizedString(@"Released", nil), @110],
                                                       @[@"length", NSLocalizedString(@"Time", nil), @70],
                                                       @[@"get", @"", @90]]];
    [self.episodeTable setAction:@selector(episodeClicked:)];
    // Up Next is put in order by dragging its rows
    [self.episodeTable registerForDraggedTypes:@[SLUpNextRowsPboardType]];
    [self.episodeTable setDraggingSourceOperationMask:NSDragOperationMove forLocal:YES];
    [self.episodeTable setVerticalMotionCanBeginDrag:YES];
    NSTableColumn *showColumn = [[NSTableColumn alloc] initWithIdentifier:@"show"];
    [[showColumn headerCell] setStringValue:NSLocalizedString(@"Podcast", nil)];
    [showColumn setWidth:180];
    [showColumn setEditable:NO];
    [[showColumn dataCell] setFont:METRICS_FONT_SYSTEM_REGULAR_11];
    self.upNextShowColumn = showColumn;
    NSMenu *episodeMenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Episode", nil)];
    [episodeMenu addItemWithTitle:NSLocalizedString(@"Play Next", nil) action:@selector(playEpisodeNext:) keyEquivalent:@""];
    [episodeMenu addItemWithTitle:NSLocalizedString(@"Play Later", nil) action:@selector(playEpisodeLater:) keyEquivalent:@""];
    [episodeMenu addItemWithTitle:NSLocalizedString(@"Remove from Up Next", nil) action:@selector(removeFromUpNext:) keyEquivalent:@""];
    [episodeMenu addItem:[NSMenuItem separatorItem]];
    [episodeMenu addItemWithTitle:NSLocalizedString(@"Episode Info", nil) action:@selector(getInfo:) keyEquivalent:@""];
    [episodeMenu addItem:[NSMenuItem separatorItem]];
    [episodeMenu addItemWithTitle:NSLocalizedString(@"Download Episode", nil) action:@selector(downloadEpisode:) keyEquivalent:@""];
    [episodeMenu addItemWithTitle:NSLocalizedString(@"Remove Download", nil) action:@selector(deleteEpisodeDownload:) keyEquivalent:@""];
    [episodeMenu addItem:[NSMenuItem separatorItem]];
    [episodeMenu addItemWithTitle:NSLocalizedString(@"Mark as Played", nil) action:@selector(markEpisodePlayed:) keyEquivalent:@""];
    [episodeMenu addItemWithTitle:NSLocalizedString(@"Mark as Unplayed", nil) action:@selector(markEpisodeUnplayed:) keyEquivalent:@""];
    [episodeMenu addItemWithTitle:NSLocalizedString(@"Mark All as Played", nil) action:@selector(markAllEpisodesPlayed:) keyEquivalent:@""];
    for (NSMenuItem *item in [episodeMenu itemArray]) {
        [item setTarget:self];
    }
    [self.episodeTable setMenu:episodeMenu];
    NSMenu *showMenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Podcast", nil)];
    [showMenu addItemWithTitle:NSLocalizedString(@"Refresh Podcast", nil) action:@selector(refreshPodcast:) keyEquivalent:@""];
    [showMenu addItemWithTitle:NSLocalizedString(@"Refresh All Podcasts", nil) action:@selector(refreshAllPodcasts:) keyEquivalent:@""];
    [showMenu addItemWithTitle:NSLocalizedString(@"Podcast Settings...", nil) action:@selector(podcastSettings:) keyEquivalent:@""];
    [showMenu addItem:[NSMenuItem separatorItem]];
    [showMenu addItemWithTitle:NSLocalizedString(@"Mark All as Played", nil) action:@selector(markAllEpisodesPlayed:) keyEquivalent:@""];
    [showMenu addItemWithTitle:NSLocalizedString(@"Remove Downloads", nil) action:@selector(removePodcastDownloads:) keyEquivalent:@""];
    [showMenu addItem:[NSMenuItem separatorItem]];
    [showMenu addItemWithTitle:NSLocalizedString(@"Unsubscribe", nil) action:@selector(unsubscribeFromPodcast:) keyEquivalent:@""];
    for (NSMenuItem *item in [showMenu itemArray]) {
        [item setTarget:self];
    }
    [self.showTable setMenu:showMenu];
    // The podcasts above the divider, the episodes of the one chosen below
    self.showScroll = [self scrollViewWithTable:self.showTable];
    self.episodeScroll = [self scrollViewWithTable:self.episodeTable];
    [self.contentPane addSubview:self.showScroll];
    [self.contentPane addSubview:self.episodeScroll];
    self.episodeRows = @[];

    [[PodcastManager sharedManager] setDelegate:self];
    self.podcastShows = [[PodcastManager sharedManager] subscriptions];
    self.podcastEpisodes = @[];

    // What Player shows too: the shows' episodes, Up Next and pictures in
    // the podcast folder both programs share; the downloads are this one's
    NSString *mine = [self.store directory];
    NSString *list = [mine stringByAppendingPathComponent:@"Podcasts.plist"];
    NSString *library = PodcastStorageFileAdopting(@"Podcast Library.plist",
                                                   [mine stringByAppendingPathComponent:@"Podcast Library.plist"]);
    NSString *folder = [[self.store musicFolderPath] stringByAppendingPathComponent:@"Podcasts"];
    self.podcastCenter = [[SLPodcastCenter alloc] initWithListFile:list libraryFile:library folder:folder];
    [self.podcastCenter setDelegate:self];
    self.podcastQueue = [[PodcastQueue alloc] initWithFile:
        PodcastStorageFileAdopting(@"Up Next.plist", [mine stringByAppendingPathComponent:@"Podcast Up Next.plist"])];
    [self.podcastCenter setArtworkFolder:
        PodcastStorageFileAdopting(@"Artwork", [mine stringByAppendingPathComponent:@"Podcast Artwork"])];
    // Subscribed, played or queued in Player meanwhile
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(sharedPodcastFilesDidChange:)
                                                 name:PodcastManagerFilesDidChangeNotification object:nil];
    [NSTimer scheduledTimerWithTimeInterval:3.0 target:self selector:@selector(lookAtUpNext:)
                                   userInfo:nil repeats:YES];
    // Soon after launch, then whenever the schedule says a show is due:
    // a timer finer than the shortest interval, so no show waits long
    [self.podcastCenter performSelector:@selector(refreshAtLaunch) withObject:nil afterDelay:5.0];
    self.podcastTimer = [NSTimer scheduledTimerWithTimeInterval:600 target:self.podcastCenter
                                                       selector:@selector(refreshDue)
                                                       userInfo:nil repeats:YES];
}

- (IBAction)updatePodcasts:(id)sender
{
    [self refreshAllPodcasts:sender];
}

- (IBAction)refreshAllPodcasts:(id)sender
{
    [self.podcastCenter refreshAll];
}

/// The podcast chosen in the list of podcasts, nil if none
- (Podcast *)chosenShow
{
    NSInteger row = [self.showTable selectedRow];
    if (self.selectedSource.kind != SLSourcePodcasts || row < 0 || (NSUInteger)row >= [self.podcastShows count]) {
        return nil;
    }
    return self.podcastShows[row];
}

/// The podcast of the chosen episode, else the one chosen in the list
- (Podcast *)showForCommand
{
    if ([self.window firstResponder] == self.episodeTable && [self chosenEpisode]) {
        Podcast *show = [self showOfEpisodeAtRow:[self.episodeTable selectedRow]];
        if (show) {
            return show;
        }
    }
    return [self chosenShow] ?: [[PodcastManager sharedManager] currentShow];
}

- (IBAction)refreshPodcast:(id)sender
{
    Podcast *show = [self showForCommand];
    if (show && [[PodcastManager sharedManager] isSubscribed:show]) {
        [self.podcastCenter refreshShow:show];
    }
}

- (IBAction)podcastSettings:(id)sender
{
    Podcast *show = [self showForCommand];
    if (show == nil || ![[PodcastManager sharedManager] isSubscribed:show]) {
        return;
    }
    PodcastShowSettings *settings = [[self.podcastCenter settingsOfShow:show] copy];
    if (SLEditPodcastSettings(self.window, [show name] ?: [show feedURL], settings)) {
        [self.podcastCenter setSettings:settings ofShow:show];
    }
}

- (IBAction)unsubscribeFromPodcast:(id)sender
{
    Podcast *show = [self showForCommand];
    if (show && [[PodcastManager sharedManager] isSubscribed:show]) {
        [self unsubscribeFromShow:show];
    }
}

/// Unsubscribes, asking whether the downloaded episodes go too
- (void)unsubscribeFromShow:(Podcast *)show
{
    BOOL remove = NO;
    if ([self.podcastCenter downloadSizeOfShow:show] > 0) {
        NSInteger answer = NSRunAlertPanel(
            [NSString stringWithFormat:NSLocalizedString(@"Remove the downloaded episodes of \"%@\" too?", nil), show.name ?: show.feedURL],
            NSLocalizedString(@"They take %@. Kept, they stay in the Podcasts folder of your music.", nil),
            NSLocalizedString(@"Remove Downloads", nil), NSLocalizedString(@"Keep Downloads", nil), nil,
            SLFormatSize([self.podcastCenter downloadSizeOfShow:show]));
        remove = answer == NSAlertDefaultReturn;
    }
    [[PodcastManager sharedManager] unsubscribeFromPodcast:show];
    [self.podcastCenter forgetShow:show removingDownloads:remove];
    [self reloadStreams];
    [self updateView];
}

- (BOOL)validatePodcastItem:(NSMenuItem *)item
{
    SEL action = [item action];
    PodcastManager *podcasts = [PodcastManager sharedManager];
    if (action == @selector(refreshAllPodcasts:) || action == @selector(updatePodcasts:)) {
        return [[podcasts subscriptions] count] > 0;
    }
    if (action == @selector(setEpisodeFilterFromMenu:)) {
        NSInteger chosen = [self showingUpNext] ? kShowUpNext : (NSInteger)[self episodeFilter];
        [item setState:[item tag] == chosen ? NSOnState : NSOffState];
        return self.selectedSource.kind == SLSourcePodcasts;
    }
    Podcast *show = [self showForCommand];
    if (action == @selector(markAllEpisodesPlayed:)) {
        return show && [self.podcastCenter unplayedCountOfShow:show] > 0;
    }
    if (action == @selector(refreshPodcast:)) {
        return show && [podcasts isSubscribed:show] && ![self.podcastCenter isRefreshingShow:show];
    }
    if (action == @selector(removePodcastDownloads:)) {
        return show && [self.podcastCenter downloadSizeOfShow:show] > 0;
    }
    return show && [podcasts isSubscribed:show];
}

- (PodcastEpisode *)episodeAtRow:(NSInteger)row
{
    id e = row >= 0 && (NSUInteger)row < [self.episodeRows count] ? self.episodeRows[row] : nil;
    return e == [NSNull null] ? nil : e;
}

/// The podcast of an episode row: in the Album view the group's, else
/// the one chosen
- (Podcast *)showOfEpisodeAtRow:(NSInteger)row
{
    if ([self showingUpNext]) {
        NSArray *items = [self.podcastQueue items];
        return row >= 0 && (NSUInteger)row < [items count] ? [self showOfQueueItem:items[row]] : nil;
    }
    SLAlbumRowLayout *layout = self.podcastLayout;
    NSUInteger group = layout && row >= 0 ? [layout groupOfRow:(NSUInteger)row] : NSNotFound;
    if (group != NSNotFound) {
        return [layout.groups[group] object];
    }
    return [[PodcastManager sharedManager] currentShow];
}

// The table's clicked row outlives the click (a right click does not
// renew it), while a right click does select its row
- (PodcastEpisode *)chosenEpisode
{
    return [self episodeAtRow:[self.episodeTable selectedRow]];
}

- (void)episodeClicked:(id)sender
{
    NSInteger column = [self.episodeTable clickedColumn];
    if (column < 0 || ![[[self.episodeTable tableColumns][column] identifier] isEqual:@"get"]) {
        return;
    }
    NSInteger row = [self.episodeTable clickedRow];
    PodcastEpisode *e = [self episodeAtRow:row];
    if (e == nil || [self.podcastCenter fileOfEpisode:e]) {
        return;
    }
    if ([self.podcastCenter progressOfEpisode:e] >= 0) {
        [self.podcastCenter cancelDownloadOfEpisode:e];
    } else {
        [self.podcastCenter downloadEpisode:e ofShow:[self showOfEpisodeAtRow:row]];
    }
}

- (IBAction)downloadEpisode:(id)sender
{
    PodcastEpisode *e = [self chosenEpisode];
    if (e) {
        [self.podcastCenter downloadEpisode:e ofShow:[self showOfEpisodeAtRow:[self.episodeTable selectedRow]]];
    }
}

- (IBAction)deleteEpisodeDownload:(id)sender
{
    PodcastEpisode *e = [self chosenEpisode];
    if (e) {
        [self.podcastCenter deleteDownloadOfEpisode:e];
    }
}

/// Every episode chosen in the episode list
- (NSArray *)chosenEpisodes
{
    NSMutableArray *episodes = [NSMutableArray array];
    [[self.episodeTable selectedRowIndexes] enumerateIndexesUsingBlock:^(NSUInteger row, BOOL *stop) {
        PodcastEpisode *e = [self episodeAtRow:(NSInteger)row];
        if (e) {
            [episodes addObject:e];
        }
    }];
    return episodes;
}

- (IBAction)markEpisodePlayed:(id)sender
{
    [self.podcastCenter markEpisodes:[self chosenEpisodes] played:YES];
}

- (IBAction)markEpisodeUnplayed:(id)sender
{
    [self.podcastCenter markEpisodes:[self chosenEpisodes] played:NO];
}

- (IBAction)markAllEpisodesPlayed:(id)sender
{
    Podcast *show = [self showForCommand];
    NSArray *episodes = show ? [self.podcastCenter episodesOfShow:show] : nil;
    if ([episodes count] > 0) {
        [self.podcastCenter markEpisodes:episodes played:YES];
    }
}

- (BOOL)tableView:(NSTableView *)table writeUpNextRows:(NSIndexSet *)rows toPasteboard:(NSPasteboard *)pboard
{
    if (![self showingUpNext] || [rows count] == 0) {
        return NO;
    }
    [pboard declareTypes:@[SLUpNextRowsPboardType] owner:nil];
    [pboard setPropertyList:@[] forType:SLUpNextRowsPboardType];
    self.draggedRows = rows;
    return YES;
}

- (NSDragOperation)tableView:(NSTableView *)table validateUpNextDrop:(id<NSDraggingInfo>)info row:(NSInteger)row
{
    if (![self showingUpNext] || [info draggingSource] != table || self.draggedRows == nil) {
        return NSDragOperationNone;
    }
    // Below the last row the table proposes no row: the end of the list
    if (row < 0) {
        row = (NSInteger)[[self.podcastQueue items] count];
    }
    [table setDropRow:row dropOperation:NSTableViewDropAbove];
    return NSDragOperationMove;
}

- (BOOL)tableView:(NSTableView *)table acceptUpNextDrop:(id<NSDraggingInfo>)info row:(NSInteger)row
{
    if (![self showingUpNext] || self.draggedRows == nil) {
        return NO;
    }
    if (row < 0) {
        row = (NSInteger)[[self.podcastQueue items] count];
    }
    NSIndexSet *moved = self.draggedRows;
    NSUInteger above = [moved countOfIndexesInRange:NSMakeRange(0, (NSUInteger)row)];
    [self.podcastQueue moveItemsAtIndexes:moved toRow:(NSUInteger)row];
    [self.podcastQueue save];
    self.draggedRows = nil;
    [self reloadEpisodeRows];
    // The rows moved stay chosen where they landed
    NSUInteger at = MIN((NSUInteger)row - above, [[self.podcastQueue items] count] - [moved count]);
    [table selectRowIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(at, [moved count])] byExtendingSelection:NO];
    return YES;
}

- (void)lookAtUpNext:(NSTimer *)timer
{
    if ([self.podcastQueue reloadIfChanged] && [self showingUpNext]) {
        [self reloadEpisodeRows];
    }
}

- (void)sharedPodcastFilesDidChange:(NSNotification *)note
{
    [self.podcastCenter playedEpisodesDidChange];
    [self.showTable reloadData];
    [self reloadEpisodeRows];
    [self updateView];
}

- (BOOL)showingUpNext
{
    return [[NSUserDefaults standardUserDefaults] integerForKey:@"SoundLibraryPodcastFilter"] == kShowUpNext;
}

/// The show a queued episode belongs to: the subscription, else one made
/// from what the queue kept
- (Podcast *)showOfQueueItem:(PodcastQueueItem *)item
{
    for (Podcast *p in [[PodcastManager sharedManager] subscriptions]) {
        if ([[p feedURL] isEqual:[item feedURL]]) {
            return p;
        }
    }
    NSMutableDictionary *plist = [NSMutableDictionary dictionary];
    [plist setValue:[item feedURL] forKey:@"feedURL"];
    [plist setValue:[item showName] forKey:@"name"];
    return [Podcast podcastWithPropertyList:plist];
}

- (void)queueChosenEpisodesNext:(BOOL)next
{
    NSIndexSet *rows = [self.episodeTable selectedRowIndexes];
    __block NSUInteger queued = 0;
    // Play Next keeps the chosen episodes in their order before the rest
    [rows enumerateIndexesWithOptions:next ? NSEnumerationReverse : 0 usingBlock:^(NSUInteger row, BOOL *stop) {
        PodcastEpisode *e = [self episodeAtRow:(NSInteger)row];
        Podcast *show = [self showOfEpisodeAtRow:(NSInteger)row];
        if (e) {
            [self.podcastQueue addEpisode:e feedURL:[show feedURL] showName:[show name] next:next];
            queued++;
        }
    }];
    if (queued == 0) {
        return;
    }
    [self.podcastQueue save];
    [self reloadEpisodeRows];
    [self updateView];
    // Nothing plays: the queue starts at once
    PlayerPlaybackState state = [self.playback state];
    if (state == PlayerPlaybackStopped || state == PlayerPlaybackEmpty) {
        [self playNextQueuedEpisode];
    }
}

- (IBAction)playEpisodeNext:(id)sender
{
    [self queueChosenEpisodesNext:YES];
}

- (IBAction)playEpisodeLater:(id)sender
{
    [self queueChosenEpisodesNext:NO];
}

- (void)showEpisodeInfo
{
    if (self.episodeNotesPanel == nil) {
        self.episodeNotesPanel = [[SLEpisodeNotesPanel alloc] init];
    }
    PodcastEpisode *e = [self chosenEpisode];
    Podcast *show = e ? [self showOfEpisodeAtRow:[self.episodeTable selectedRow]] : nil;
    NSString *file = e ? [self.podcastCenter fileOfEpisode:e] : nil;
    long long size = file ? (long long)[[[NSFileManager defaultManager] attributesOfItemAtPath:file error:NULL] fileSize]
                          : e.enclosureLength;
    [self.episodeNotesPanel showEpisode:e showName:[show name] size:size];
}

- (IBAction)removeFromUpNext:(id)sender
{
    for (PodcastEpisode *e in [self chosenEpisodes]) {
        [self.podcastQueue removeEpisode:e];
    }
    [self.podcastQueue save];
    [self reloadEpisodeRows];
    [self updateView];
}

- (IBAction)nextFromMenu:(id)sender
{
    if ([self.playback playingEpisode]) {
        [self playNextQueuedEpisode];
    } else {
        [self nextTrack:sender];
    }
}

- (IBAction)previousFromMenu:(id)sender
{
    if ([self.playback playingEpisode]) {
        [self.playback seekTo:0];
    } else {
        [self previousTrack:sender];
    }
}

- (BOOL)playNextQueuedEpisode
{
    PodcastQueueItem *item = [self.podcastQueue popNext];
    if (item == nil) {
        return NO;
    }
    [self.podcastQueue save];
    [self playEpisode:[item episode] ofShow:[self showOfQueueItem:item]];
    // It left Up Next, which may be in view
    [self reloadEpisodeRows];
    return YES;
}

- (void)podcastEpisodeDidEnd
{
    if (self.playingEpisode) {
        // Heard to its end: played again it starts over
        NSString *key = PodcastResumeKey(self.playingEpisode);
        if (key) {
            [[PlayerResumeStore sharedStore] forgetKey:key];
            [[PlayerResumeStore sharedStore] save];
        }
        [self.podcastCenter markEpisodes:@[self.playingEpisode] played:YES];
    }
    [self playNextQueuedEpisode];
}

- (PodcastEpisodeFilter)episodeFilter
{
    NSInteger i = [[NSUserDefaults standardUserDefaults] integerForKey:@"SoundLibraryPodcastFilter"];
    return i == PodcastEpisodesUnplayed || i == PodcastEpisodesDownloaded ? (PodcastEpisodeFilter)i : PodcastEpisodesAll;
}

- (void)setEpisodeFilter:(NSInteger)filter
{
    [[NSUserDefaults standardUserDefaults] setInteger:filter forKey:@"SoundLibraryPodcastFilter"];
    [self.episodeFilterPopUp selectItemAtIndex:filter];
    [self reloadEpisodeRows];
    [self updateView];
}

- (IBAction)episodeFilterChosen:(id)sender
{
    [self setEpisodeFilter:[self.episodeFilterPopUp indexOfSelectedItem]];
}

- (IBAction)setEpisodeFilterFromMenu:(id)sender
{
    [self setEpisodeFilter:[sender tag]];
}

/// The episodes the filter chosen lets through
- (NSArray *)filteredEpisodes:(NSArray *)episodes
{
    SLPodcastCenter *center = self.podcastCenter;
    return PodcastFilterEpisodes(episodes, [self episodeFilter],
        ^BOOL(PodcastEpisode *e) { return [center isEpisodePlayed:e]; },
        ^BOOL(PodcastEpisode *e) { return [center fileOfEpisode:e] != nil; });
}

- (BOOL)validateEpisodeItem:(NSMenuItem *)item
{
    PodcastEpisode *e = [self chosenEpisode];
    if (e == nil) {
        return NO;
    }
    SEL action = [item action];
    if (action == @selector(removeFromUpNext:)) {
        return [self.podcastQueue containsEpisode:e];
    }
    if (action == @selector(playEpisodeNext:) || action == @selector(playEpisodeLater:)) {
        return YES;
    }
    if (action == @selector(markEpisodeUnplayed:)) {
        return [self.podcastCenter isEpisodePlayed:e];
    }
    if (action == @selector(downloadEpisode:)) {
        return [self.podcastCenter fileOfEpisode:e] == nil && [self.podcastCenter progressOfEpisode:e] < 0;
    }
    if (action == @selector(deleteEpisodeDownload:)) {
        return [self.podcastCenter fileOfEpisode:e] != nil;
    }
    return ![self.podcastCenter isEpisodePlayed:e];
}

- (BOOL)searchingPodcasts
{
    return [[self.searchField stringValue] length] > 0;
}

- (void)reloadStreams
{
    if (self.selectedSource.kind == SLSourceRadio && [[[RadioManager sharedManager] stations] count] == 0
        && !self.stationsRequested) {
        self.stationsRequested = YES;
        [[RadioManager sharedManager] loadLocalStations];
    }
    PodcastManager *podcasts = [PodcastManager sharedManager];
    self.podcastShows = [self searchingPodcasts] ? [podcasts searchResults] : [podcasts subscriptions];
    [self.stationTable reloadData];
    [self.showTable reloadData];
    [self reloadEpisodeRows];
    if (self.selectedSource.kind == SLSourcePodcasts) {
        self.coverItems = [self podcastCoverItems];
        [self reloadCovers];
    } else if (self.selectedSource.kind == SLSourceRadio) {
        self.coverItems = SLCoverItemsOfStations([[RadioManager sharedManager] stations]);
        [self reloadCovers];
    }
    [self updateView];
}

- (NSImage *)iconOfStation:(RadioStation *)station
{
    // The station's own icon once fetched; Player's drawn stand-in, with
    // the station's name, while it loads or when the station has none
    return [[RadioManager sharedManager] imageForStation:station];
}

- (void)prefetchIconsOfStationsInRange:(NSRange)range
{
    RadioManager *radio = [RadioManager sharedManager];
    NSUInteger end = MIN(NSMaxRange(range), [[radio stations] count]);
    for (NSUInteger i = range.location; i < end; i++) {
        [radio prefetchIconForStationAtIndex:i];
    }
}

- (void)chooseStationAtIndex:(NSUInteger)index
{
    if (index >= [[[RadioManager sharedManager] stations] count]
        || [self.stationTable selectedRow] == (NSInteger)index) {
        return;
    }
    [self.stationTable selectRowIndexes:[NSIndexSet indexSetWithIndex:index] byExtendingSelection:NO];
    [self.stationTable scrollRowToVisible:(NSInteger)index];
}

- (void)playStationAtIndex:(NSUInteger)index
{
    NSArray *stations = [[RadioManager sharedManager] stations];
    if (index < [stations count]) {
        [self.playback playStation:stations[index]];
    }
}

- (NSArray *)podcastCoverItems
{
    SLPodcastCenter *center = self.podcastCenter;
    return SLCoverItemsOfPodcasts(self.podcastShows, ^NSInteger (id show) {
        return [center unplayedCountOfShow:show];
    });
}

- (void)reloadEpisodeRows
{
    // The view chosen, not the view state: this runs while a source is chosen
    // Up Next mixes shows: each row says whose episode it is
    NSTableColumn *showColumn = [self.episodeTable tableColumnWithIdentifier:@"show"];
    if ([self showingUpNext] && showColumn == nil && self.upNextShowColumn) {
        [self.episodeTable addTableColumn:self.upNextShowColumn];
        [self.episodeTable moveColumn:[[self.episodeTable tableColumns] count] - 1 toColumn:2];
        // Taken from the title, which has room to spare
        NSTableColumn *title = [self.episodeTable tableColumnWithIdentifier:@"title"];
        [title setWidth:MAX(160, [title width] - 180)];
        [self.upNextShowColumn setWidth:180];
    } else if (![self showingUpNext] && showColumn) {
        [self.episodeTable removeTableColumn:showColumn];
        NSTableColumn *title = [self.episodeTable tableColumnWithIdentifier:@"title"];
        [title setWidth:[title width] + [showColumn width]];
    }
    if ([self showingUpNext]) {
        self.podcastLayout = nil;
        self.episodeRows = [[self.podcastQueue items] valueForKey:@"episode"];
        [self.episodeTable setEmptyMessage:NSLocalizedString(@"Nothing is up next. Choose Play Next or Play Later for episodes to play one after the other.", nil)];
    } else if (self.selectedSource.kind == SLSourcePodcasts && self.viewMode == SLViewModeAlbum) {
        // Every podcast's episodes beneath its picture
        NSArray *groups = SLCoverItemsOfPodcasts(self.podcastShows, nil);
        for (SLCoverItem *group in groups) {
            group.tracks = [self filteredEpisodes:[self.podcastCenter episodesOfShow:group.object] ?: @[]];
        }
        NSUInteger rows = [self albumRowsNeededWithCover:YES];
        self.podcastLayout = [[SLAlbumRowLayout alloc] initWithGroups:groups minimumRows:^NSUInteger (id g) {
            return rows;
        }];
        self.episodeRows = self.podcastLayout.rows;
    } else {
        self.podcastLayout = nil;
        self.episodeRows = [self filteredEpisodes:self.podcastEpisodes ?: @[]];
    }
    [self.episodeTable setUsesAlternatingRowBackgroundColors:[self.episodeRows count] > 0];
    [self.episodeTable reloadData];
}

- (NSImage *)imageOfPodcast:(Podcast *)show
{
    NSString *file = [self.podcastCenter artworkFileOfShow:show];
    NSImage *image = file ? [self.store thumbnailOfFile:file] : nil;
    if (image == nil) {
        [self.podcastCenter fetchArtworkOfShow:show];
    }
    return image ?: [self.store placeholderPodcastArtwork];
}

- (void)choosePodcastAtIndex:(NSUInteger)index
{
    if (index >= [self.podcastShows count] || [self.showTable selectedRow] == (NSInteger)index) {
        return;
    }
    [self.showTable selectRowIndexes:[NSIndexSet indexSetWithIndex:index] byExtendingSelection:NO];
    [self.showTable scrollRowToVisible:(NSInteger)index];
}

- (void)playNewestEpisodeOfPodcast:(Podcast *)show
{
    PodcastEpisode *newest = [[self.podcastCenter episodesOfShow:show] firstObject];
    if (newest) {
        [self playEpisode:newest ofShow:show];
    } else {
        NSBeep();
    }
}

- (void)playEpisode:(PodcastEpisode *)e ofShow:(Podcast *)show
{
    self.playingEpisode = e;
    self.playingShow = show;
    [self.podcastCenter setPlayingEpisodeID:[e identifier]];
    if ([self.podcastQueue containsEpisode:e]) {
        [self.podcastQueue removeEpisode:e];
        [self.podcastQueue save];
        [self reloadEpisodeRows];
    }
    // It goes on where it was left, at the speed chosen for its show
    PlayerResumeStore *store = [PlayerResumeStore sharedStore];
    PodcastMigrateResumeMemory(store, e);
    NSTimeInterval position = PodcastResumePosition(store, PodcastResumeKey(e), [e durationSeconds], [NSDate date]);
    float rate = [show feedURL] ? [store speedForKey:PodcastShowSpeedKey([show feedURL])] : 1;
    self.podcastNotedPosition = position;
    // From the file when it was downloaded, so it plays without the network
    NSString *file = [self.podcastCenter fileOfEpisode:e];
    [self.playback playEpisodeURL:file ?: e.streamURL title:e.title show:show.name startingAt:position rate:rate];
    if (e.chapters == nil && [e.chaptersURL length] > 0) {
        [PodcastChapter fetchChaptersFromURL:e.chaptersURL completion:^(NSArray *chapters, NSError *error) {
            if (chapters && e.chapters == nil) {
                e.chapters = chapters;
            }
        }];
    }
    [self.podcastCenter playedEpisodesDidChange];
}

#pragma mark - Listening

- (void)notePodcastProgress
{
    PodcastEpisode *e = self.playingEpisode;
    NSString *key = PodcastResumeKey(e);
    if (key == nil || ![self.playback playingEpisode]) {
        return;
    }
    PlayerResumeStore *store = [PlayerResumeStore sharedStore];
    PlayerPlaybackState state = [self.playback state];
    BOOL playing = state == PlayerPlaybackPlaying;
    BOOL paused = state == PlayerPlaybackPaused;
    NSTimeInterval position = [self.playback position];
    // While it opens or after it stopped the position means nothing
    if ((!playing && !paused) || position <= 0) {
        if (!playing && !paused && [store isDirty]) {
            [store save];
        }
        return;
    }
    if (playing && fabs(position - self.podcastNotedPosition) < kNotePositionEvery) {
        return;
    }
    if (paused && position == self.podcastNotedPosition && ![store isDirty]) {
        return;
    }
    self.podcastNotedPosition = position;
    [store setPosition:position forKey:key];
    NSTimeInterval duration = [self.playback duration] > 0 ? [self.playback duration] : [e durationSeconds];
    if (PodcastPositionCountsAsPlayed(position, duration) && ![self.podcastCenter isEpisodePlayed:e]) {
        [self.podcastCenter markEpisodes:@[e] played:YES];
    }
    if (paused || self.podcastPositionsSaved == nil
        || -[self.podcastPositionsSaved timeIntervalSinceNow] > kSavePositionsEvery) {
        [store save];
        self.podcastPositionsSaved = [NSDate date];
    }
    [self.episodeTable setNeedsDisplay:YES];
}

- (void)notePodcastPositionBeforeQuitting
{
    PodcastEpisode *e = self.playingEpisode;
    NSString *key = PodcastResumeKey(e);
    PlayerPlaybackState state = [self.playback state];
    if (key && [self.playback playingEpisode]
        && (state == PlayerPlaybackPlaying || state == PlayerPlaybackPaused) && [self.playback position] > 0) {
        [[PlayerResumeStore sharedStore] setPosition:[self.playback position] forKey:key];
    }
    [[PlayerResumeStore sharedStore] save];
}

- (IBAction)skipBack:(id)sender
{
    [self.playback skipBy:-PodcastSkipBackSeconds];
}

- (IBAction)skipForward:(id)sender
{
    [self.playback skipBy:PodcastSkipForwardSeconds];
}

- (IBAction)previousChapter:(id)sender
{
    NSTimeInterval start = PodcastPreviousChapterStart(self.playingEpisode.chapters, [self.playback position]);
    if (start >= 0) {
        [self.playback seekTo:start];
    }
}

- (IBAction)nextChapter:(id)sender
{
    NSTimeInterval start = PodcastNextChapterStart(self.playingEpisode.chapters, [self.playback position]);
    if (start >= 0) {
        [self.playback seekTo:start];
    }
}

- (IBAction)goToChapter:(id)sender
{
    NSArray *chapters = self.playingEpisode.chapters;
    NSInteger i = [sender tag];
    if (i >= 0 && (NSUInteger)i < [chapters count]) {
        [self.playback seekTo:[chapters[i] startTime]];
    }
}

- (void)fillChaptersMenu:(NSMenu *)menu
{
    // Changing the menu updates it, which asks for its items again
    static BOOL filling = NO;
    if (filling) {
        return;
    }
    filling = YES;
    [self fillChaptersMenuItems:menu];
    filling = NO;
}

- (void)fillChaptersMenuItems:(NSMenu *)menu
{
    while ([menu numberOfItems] > 0) {
        [menu removeItemAtIndex:0];
    }
    NSArray *chapters = [self.playback playingEpisode] ? self.playingEpisode.chapters : nil;
    if ([chapters count] == 0) {
        NSMenuItem *none = (NSMenuItem *)[menu addItemWithTitle:NSLocalizedString(@"No Chapters", nil) action:NULL keyEquivalent:@""];
        [none setEnabled:NO];
        return;
    }
    NSArray *sorted = [chapters sortedArrayUsingComparator:^NSComparisonResult(PodcastChapter *a, PodcastChapter *b) {
        return [a startTime] < [b startTime] ? NSOrderedAscending
            : [a startTime] > [b startTime] ? NSOrderedDescending : NSOrderedSame;
    }];
    NSUInteger current = PodcastChapterIndexAtTime(chapters, [self.playback position]);
    for (PodcastChapter *c in sorted) {
        NSString *title = [NSString stringWithFormat:@"%@  %@", SLFormatTime([c startTime]),
                                    [[c title] length] > 0 ? [c title] : NSLocalizedString(@"Chapter", nil)];
        NSMenuItem *item = (NSMenuItem *)[menu addItemWithTitle:title action:@selector(goToChapter:) keyEquivalent:@""];
        NSUInteger index = [chapters indexOfObjectIdenticalTo:c];
        [item setTag:(NSInteger)index];
        [item setTarget:self];
        [item setState:index == current ? NSOnState : NSOffState];
    }
}

- (IBAction)setEpisodeSpeedFromMenu:(id)sender
{
    float rate = [PlayerResumeStore clampedSpeed:(float)[sender tag] / 100.0f];
    [self.playback setEpisodeRate:rate];
    NSString *feed = [self.playingShow feedURL];
    if (feed) {
        PlayerResumeStore *store = [PlayerResumeStore sharedStore];
        [store setSpeed:rate forKey:PodcastShowSpeedKey(feed)];
        [store save];
    }
}

+ (NSArray *)episodeSpeedTags
{
    NSMutableArray *tags = [NSMutableArray array];
    for (NSUInteger i = 0; i < sizeof(kSpeeds) / sizeof(kSpeeds[0]); i++) {
        [tags addObject:@(kSpeeds[i])];
    }
    return tags;
}

- (BOOL)validateListeningItem:(NSMenuItem *)item
{
    SEL action = [item action];
    BOOL episode = [self.playback playingEpisode];
    if (action == @selector(setEpisodeSpeedFromMenu:)) {
        float rate = [self.playback episodeRate];
        [item setState:episode && fabsf(rate - (float)[item tag] / 100.0f) < 0.01f ? NSOnState : NSOffState];
        return episode;
    }
    if (action == @selector(previousChapter:) || action == @selector(nextChapter:)) {
        return episode && [self.playingEpisode.chapters count] > 0;
    }
    return episode;
}

- (void)searchStreams:(NSString *)text
{
    NSString *query = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (self.selectedSource.kind == SLSourceRadio) {
        if ([query length] > 0) {
            [[RadioManager sharedManager] searchStations:query];
        } else {
            [[RadioManager sharedManager] loadLocalStations];
        }
    } else {
        [[PodcastManager sharedManager] searchPodcasts:query];
        [self reloadStreams];
    }
}

- (NSInteger)streamRowCount
{
    if (self.selectedSource.kind == SLSourceRadio) {
        return (NSInteger)[[[RadioManager sharedManager] stations] count];
    }
    return (NSInteger)[self.podcastShows count];
}

- (BOOL)isStreamTable:(NSTableView *)table
{
    return table == self.stationTable || table == self.showTable || table == self.episodeTable;
}

- (NSInteger)numberOfRowsInStreamTable:(NSTableView *)table
{
    if (table == self.stationTable) {
        return (NSInteger)[[[RadioManager sharedManager] stations] count];
    }
    if (table == self.showTable) {
        return (NSInteger)[self.podcastShows count];
    }
    if (table == self.episodeTable) {
        return (NSInteger)[self.episodeRows count];
    }
    return 0;
}

- (id)streamTable:(NSTableView *)table valueForColumn:(NSTableColumn *)column row:(NSInteger)row
{
    NSString *key = [column identifier];
    if (table == self.stationTable) {
        NSArray *stations = [[RadioManager sharedManager] stations];
        if ((NSUInteger)row >= [stations count]) {
            return nil;
        }
        RadioStation *s = stations[row];
        if ([key isEqual:@"icon"]) {
            return [self iconOfStation:s];
        }
        return [key isEqual:@"name"] ? s.name : s.subtext;
    }
    if (table == self.showTable) {
        if ((NSUInteger)row >= [self.podcastShows count]) {
            return nil;
        }
        Podcast *p = self.podcastShows[row];
        if ([key isEqual:@"name"]) {
            return p.name ?: p.feedURL;
        }
        if ([key isEqual:@"artist"]) {
            return p.artistName;
        }
        if ([key isEqual:@"unplayed"]) {
            NSInteger n = [self.podcastCenter unplayedCountOfShow:p];
            return n > 0 ? [NSString stringWithFormat:@"%ld", (long)n] : @"";
        }
        if ([key isEqual:@"space"]) {
            long long bytes = [self.podcastCenter downloadSizeOfShow:p];
            return bytes > 0 ? SLFormatSize(bytes) : @"";
        }
        return [self stateOfShow:p];
    }
    PodcastEpisode *e = [self episodeAtRow:row];
    if (e == nil || [key isEqual:@"albumArtwork"]) {
        return nil;
    }
    if ([key isEqual:@"show"]) {
        return [[self showOfEpisodeAtRow:row] name];
    }
    if ([key isEqual:@"played"]) {
        // The episode that plays is marked as such wherever it is listed
        if (self.playingEpisode && [[e identifier] isEqual:[self.playingEpisode identifier]]) {
            return @"\u25B6";
        }
        // New for what came out lately, a dot for the rest not heard yet
        if ([self.podcastCenter isEpisodePlayed:e]) {
            return @"";
        }
        return [self.podcastCenter isEpisodeNew:e ofShow:[self showOfEpisodeAtRow:row]] ? NSLocalizedString(@"New", nil)
                                                                                         : @"\u2022";
    }
    if ([key isEqual:@"title"]) {
        return e.title;
    }
    if ([key isEqual:@"get"]) {
        double progress = [self.podcastCenter progressOfEpisode:e];
        if (progress >= 0) {
            return [NSString stringWithFormat:@"%ld%%", lround(progress * 100)];
        }
        // Downloaded episodes need no word; the others can be fetched
        return [self.podcastCenter fileOfEpisode:e] ? @"" : NSLocalizedString(@"Get", nil);
    }
    if ([key isEqual:@"date"]) {
        static NSDateFormatter *dates;
        if (dates == nil) {
            dates = [[NSDateFormatter alloc] init];
            [dates setDateFormat:@"M/d/yy"];
        }
        return e.pubDate ? [dates stringFromDate:e.pubDate] : e.pubDateString;
    }
    // An episode begun and not heard to its end says how much is left
    NSString *resumeKey = PodcastResumeKey(e);
    PlayerResumeStore *store = [PlayerResumeStore sharedStore];
    PodcastMigrateResumeMemory(store, e);
    NSTimeInterval duration = [e durationSeconds];
    if (resumeKey && duration > 0 && [store hasPositionForKey:resumeKey]) {
        NSTimeInterval position = [store positionForKey:resumeKey];
        if (position > 0 && !PodcastPositionCountsAsPlayed(position, duration)) {
            return [NSString stringWithFormat:NSLocalizedString(@"%@ left", nil), SLFormatTime(duration - position)];
        }
    }
    return [e formattedDuration];
}

/// What the state column says of a show: that it is being checked, why
/// its last check failed, or in search results whether it is subscribed
- (NSString *)stateOfShow:(Podcast *)show
{
    BOOL subscribed = [[PodcastManager sharedManager] isSubscribed:show];
    if (subscribed && [self.podcastCenter isRefreshingShow:show]) {
        return NSLocalizedString(@"Checking...", nil);
    }
    NSString *error = subscribed ? [self.podcastCenter errorOfShow:show] : nil;
    if (error) {
        return error;
    }
    return subscribed && [self searchingPodcasts] ? NSLocalizedString(@"Subscribed", nil) : @"";
}

- (void)streamTable:(NSTableView *)table willDisplayCell:(id)cell column:(NSTableColumn *)column row:(NSInteger)row
{
    if (![cell respondsToSelector:@selector(setTextColor:)]) {
        return;
    }
    NSColor *color = [NSColor blackColor];
    if (table == self.showTable && [[column identifier] isEqual:@"state"] && (NSUInteger)row < [self.podcastShows count]) {
        Podcast *p = self.podcastShows[row];
        if (![self.podcastCenter isRefreshingShow:p] && [self.podcastCenter errorOfShow:p]
            && [[PodcastManager sharedManager] isSubscribed:p]) {
            color = [NSColor colorWithCalibratedRed:0.7 green:0.1 blue:0.1 alpha:1];
        } else if ([self.podcastCenter isRefreshingShow:p]) {
            color = [NSColor grayColor];
        }
    }
    if (table == self.episodeTable && [cell respondsToSelector:@selector(setFont:)]) {
        BOOL mark = [[column identifier] isEqual:@"played"];
        PodcastEpisode *e = mark ? [self episodeAtRow:row] : nil;
        BOOL isNew = e && ![self.podcastCenter isEpisodePlayed:e]
            && [self.podcastCenter isEpisodeNew:e ofShow:[self showOfEpisodeAtRow:row]];
        [cell setFont:isNew ? METRICS_FONT_SYSTEM_BOLD_11 : METRICS_FONT_SYSTEM_REGULAR_11];
        if (isNew) {
            color = [NSColor colorWithCalibratedRed:0.1 green:0.35 blue:0.8 alpha:1];
        }
    }
    [cell setTextColor:color];
}

- (void)streamTableSelectionDidChange:(NSTableView *)table
{
    if (table == self.episodeTable) {
        if ([self.episodeNotesPanel isVisible]) {
            [self showEpisodeInfo];
        }
        return;
    }
    if (table == self.stationTable) {
        NSInteger row = [table selectedRow];
        NSArray *stations = [[RadioManager sharedManager] stations];
        [self showCoverOfObject:row >= 0 && (NSUInteger)row < [stations count] ? stations[row] : nil];
        return;
    }
    if (table == self.showTable) {
        NSInteger row = [table selectedRow];
        if (row >= 0 && (NSUInteger)row < [self.podcastShows count]) {
            // What is known of the show shows at once; its feed may take long
            Podcast *show = self.podcastShows[row];
            NSArray *known = [self.podcastCenter episodesOfShow:show];
            self.podcastEpisodes = SLEpisodesShown(known, nil);
            [self.episodeTable setEmptyMessage:SLEpisodesEmptyMessage(known, YES, nil, [self episodeFilter])];
            [self reloadEpisodeRows];
            [[PodcastManager sharedManager] selectShow:show];
            [self showCoverOfObject:self.podcastShows[row]];
            [self updateArtwork];
        }
    }
}

- (void)streamDoubleClicked:(id)sender
{
    [self streamTableDoubleClicked:sender];
}

- (void)streamTableDoubleClicked:(NSTableView *)table
{
    NSInteger row = [table clickedRow] >= 0 ? [table clickedRow] : [table selectedRow];
    if (row < 0) {
        return;
    }
    if (table == self.stationTable) {
        NSArray *stations = [[RadioManager sharedManager] stations];
        if ((NSUInteger)row < [stations count]) {
            [self.playback playStation:stations[row]];
        }
    } else if (table == self.episodeTable && [self episodeAtRow:row]) {
        [self playEpisode:[self episodeAtRow:row] ofShow:[self showOfEpisodeAtRow:row]];
    } else if (table == self.showTable) {
        [self subscribeToPodcast:table];
    }
}

- (IBAction)subscribeToPodcast:(id)sender
{
    PodcastManager *podcasts = [PodcastManager sharedManager];
    NSInteger row = [self.showTable selectedRow];
    if (self.selectedSource.kind == SLSourcePodcasts && row >= 0
        && (NSUInteger)row < [self.podcastShows count]) {
        Podcast *p = self.podcastShows[row];
        if ([podcasts isSubscribed:p]) {
            [self unsubscribeFromShow:p];
        } else {
            [podcasts subscribeToPodcast:p];
            [self.podcastCenter refreshShow:p];
        }
        [self reloadStreams];
        return;
    }
    [self subscribeToPodcastFeed:sender];
}

- (IBAction)subscribeToPodcastFeed:(id)sender
{
    NSString *typed = SLAskForText(self.window, NSLocalizedString(@"Subscribe to Podcast", nil),
                                   NSLocalizedString(@"Address of the podcast's feed:", nil),
                                   @"https://example.com/feed.xml", nil, NSLocalizedString(@"Subscribe", nil));
    if (typed == nil) {
        return;
    }
    NSString *address = PodcastFeedAddress(typed);
    if (address == nil) {
        NSRunAlertPanel(NSLocalizedString(@"This is not the address of a podcast feed", nil),
                        @"%@", NSLocalizedString(@"OK", nil), nil, nil,
                        NSLocalizedString(@"Type the address of the feed, as in https://example.com/feed.xml.", nil));
        return;
    }
    PodcastManager *podcasts = [PodcastManager sharedManager];
    Podcast *wanted = [Podcast podcastWithPropertyList:@{@"feedURL": address}];
    if ([podcasts isSubscribed:wanted]) {
        [self showSubscribedPodcast:wanted];
        return;
    }
    // Read before it is added: a mistyped address or a web page is no podcast
    [self showActivity:NSLocalizedString(@"Checking the feed...", nil)];
    [PodcastFeedParser fetchFeedURL:address etag:nil lastModified:nil completion:^(PodcastFeedFetch *result) {
        [self showActivity:nil];
        if ([result outcome] != PodcastFetchRead) {
            NSRunAlertPanel(NSLocalizedString(@"The podcast could not be subscribed to", nil),
                            @"%@", NSLocalizedString(@"OK", nil), nil, nil,
                            [result errorText] ?: NSLocalizedString(@"The feed could not be read.", nil));
            return;
        }
        PodcastFeed *feed = [result feed];
        NSMutableDictionary *plist = [NSMutableDictionary dictionaryWithObject:address forKey:@"feedURL"];
        [plist setValue:[feed title] ?: address forKey:@"name"];
        [plist setValue:[feed author] forKey:@"artistName"];
        [plist setValue:[feed imageURL] forKey:@"artworkURL"];
        Podcast *p = [Podcast podcastWithPropertyList:plist];
        [podcasts subscribeToPodcast:p];
        [self.podcastCenter noteEpisodes:[feed episodes] ofShow:p];
        [self showSubscribedPodcast:p];
    }];
}

- (IBAction)removePodcastDownloads:(id)sender
{
    Podcast *show = [self showForCommand];
    if (show) {
        [self.podcastCenter removeDownloadsOfShow:show];
        [self reloadEpisodeRows];
        [self updateView];
    }
}

- (IBAction)importPodcasts:(id)sender
{
    NSOpenPanel *open = [NSOpenPanel openPanel];
    [open setCanChooseFiles:YES];
    [open setCanChooseDirectories:NO];
    [open setAllowsMultipleSelection:NO];
    [open setTitle:NSLocalizedString(@"Import Podcasts", nil)];
    if ([open runModalForDirectory:nil file:nil types:@[@"opml", @"xml"]] != NSOKButton) {
        return;
    }
    NSString *path = [[open filenames] firstObject];
    NSArray *shows = [PodcastOPML podcastsInData:[NSData dataWithContentsOfFile:path]];
    if (shows == nil) {
        NSRunAlertPanel(NSLocalizedString(@"The podcasts could not be imported", nil),
                        NSLocalizedString(@"%@ is not an OPML file.", nil), @"OK", nil, nil, [path lastPathComponent]);
        return;
    }
    PodcastManager *podcasts = [PodcastManager sharedManager];
    NSUInteger added = 0;
    for (Podcast *show in shows) {
        if ([podcasts isSubscribed:show]) {
            continue;
        }
        [podcasts subscribeToPodcast:show];
        [self.podcastCenter refreshShow:show];
        added++;
    }
    [self reloadStreams];
    if ([shows count] == 0) {
        [self showNotice:NSLocalizedString(@"That file lists no podcasts.", nil)];
        return;
    }
    [self showNotice:added == 0 ? NSLocalizedString(@"You are subscribed to all of these podcasts already.", nil)
                    : added == 1 ? NSLocalizedString(@"Subscribed to 1 podcast.", nil)
                    : [NSString stringWithFormat:NSLocalizedString(@"Subscribed to %lu podcasts.", nil), (unsigned long)added]];
}

- (IBAction)exportPodcasts:(id)sender
{
    NSSavePanel *save = [NSSavePanel savePanel];
    [save setTitle:NSLocalizedString(@"Export Podcasts", nil)];
    [save setRequiredFileType:@"opml"];
    if ([save runModalForDirectory:nil file:NSLocalizedString(@"Podcasts", nil)] != NSModalResponseOK) {
        return;
    }
    NSData *data = [PodcastOPML dataWithPodcasts:[[PodcastManager sharedManager] subscriptions]
                                           title:NSLocalizedString(@"Podcasts", nil)];
    if (![data writeToFile:[save filename] atomically:YES]) {
        NSRunAlertPanel(NSLocalizedString(@"The podcasts could not be exported", nil), NSLocalizedString(@"%@ cannot be written.", nil),
                        @"OK", nil, nil, [save filename]);
    }
}

/// The podcast subscribed to, chosen in the list of subscriptions
- (void)showSubscribedPodcast:(Podcast *)show
{
    if ([self searchingPodcasts]) {
        [self.searchField setStringValue:@""];
    }
    [self reloadStreams];
    NSUInteger i = [self.podcastShows indexOfObjectPassingTest:^BOOL(Podcast *p, NSUInteger n, BOOL *stop) {
        return [p isSamePodcastAs:show];
    }];
    if (i != NSNotFound && self.selectedSource.kind == SLSourcePodcasts) {
        [self.showTable selectRowIndexes:[NSIndexSet indexSetWithIndex:i] byExtendingSelection:NO];
        [self.showTable scrollRowToVisible:(NSInteger)i];
    }
}

@end

@implementation SLMainWindowController (StreamsDelegate)

- (void)podcastCenterDidChange:(SLPodcastCenter *)center
{
    // A new reading of the feed shown brings its new episodes into view
    NSArray *latest = [center episodesOfShow:[[PodcastManager sharedManager] currentShow]];
    if (self.podcastLayout) {
        PodcastEpisode *selected = [self chosenEpisode];
        [self reloadEpisodeRows];
        NSUInteger row = selected ? [self.episodeRows indexOfObjectIdenticalTo:selected] : NSNotFound;
        if (row != NSNotFound) {
            [self.episodeTable selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
        }
    } else if (latest && [self.podcastEpisodes count] > 0 && ![latest isEqualToArray:self.podcastEpisodes]) {
        PodcastEpisode *selected = [self chosenEpisode];
        self.podcastEpisodes = latest;
        [self reloadEpisodeRows];
        NSString *selectedID = selected ? [SLPodcastCenter identifierOfEpisode:selected] : nil;
        NSUInteger row = [latest indexOfObjectPassingTest:^BOOL(PodcastEpisode *e, NSUInteger i, BOOL *stop) {
            return selectedID && [[SLPodcastCenter identifierOfEpisode:e] isEqual:selectedID];
        }];
        if (row != NSNotFound) {
            [self.episodeTable selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
        }
    }
    if ([self episodeFilter] != PodcastEpisodesAll && !self.podcastLayout) {
        // Played or downloaded meanwhile: the filter lets other episodes through
        [self reloadEpisodeRows];
    }
    [self.showTable reloadData];
    [self.episodeTable reloadData];
    [self.sourceList setNeedsDisplay:YES];
    if (self.selectedSource.kind == SLSourcePodcasts) {
        // The unplayed counts on the covers
        self.coverItems = [self podcastCoverItems];
        [self.gridView setItems:self.coverItems];
    }
    [self updateView];
}

- (void)podcastCenter:(SLPodcastCenter *)center didLoadArtworkOfShow:(Podcast *)show
{
    [self.store forgetThumbnailOfFile:[center artworkFileOfShow:show]];
    [self updateArtwork];
    NSUInteger i = SLIndexOfCoverObject(self.coverItems, show);
    if (i == NSNotFound || self.selectedSource.kind != SLSourcePodcasts) {
        return;
    }
    [self.gridView reloadItemAtIndex:i];
    [self.episodeTable setNeedsDisplay:YES];
    if ([self.viewState showsFlow]) {
        // Drawn before the carousel's GL context is current, as it wants
        [self imageOfPodcast:show];
        [self.flowView updateTexturesForIndices:[NSIndexSet indexSetWithIndex:i]];
    }
}

- (void)podcastManagerDidUpdateSearchResults:(PodcastManager *)manager
{
    [self reloadStreams];
}

- (void)podcastManagerDidUpdateSubscriptions:(PodcastManager *)manager
{
    [self reloadStreams];
}

- (void)podcastManager:(PodcastManager *)manager didUpdateEpisodesForShow:(Podcast *)show
              episodes:(NSArray *)episodes error:(NSString *)error
{
    if (episodes) {
        [self.podcastCenter noteEpisodes:episodes ofShow:show];
    }
    NSArray *known = [self.podcastCenter episodesOfShow:show];
    self.podcastEpisodes = SLEpisodesShown(known, episodes);
    [self.episodeTable setEmptyMessage:SLEpisodesEmptyMessage(known ?: episodes, NO, error, [self episodeFilter])];
    [self reloadEpisodeRows];
}

@end
