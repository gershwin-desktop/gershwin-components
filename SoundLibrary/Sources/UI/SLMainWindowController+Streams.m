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
#import "SLPodcastCenter.h"
#import "SLLibraryStore.h"
#import "SLPodcastDownloads.h"
#import "PlayerAsync.h"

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
        [[c dataCell] setFont:[NSFont systemFontOfSize:11]];
        [t addTableColumn:c];
    }
    [t setColumnAutoresizingStyle:NSTableViewLastColumnOnlyAutoresizingStyle];
    [t setRowHeight:17];
    [t setActions:self];
    [t setDataSource:self];
    [t setDelegate:self];
    [t setTarget:self];
    [t setDoubleAction:@selector(streamDoubleClicked:)];
    return t;
}

- (void)buildStreamViews
{
    self.stationTable = [self streamTableWithColumns:@[@[@"name", @"Station", @260],
                                                       @[@"subtext", @"Description", @400]]];
    self.stationScroll = [self scrollViewWithTable:self.stationTable];
    [self.contentPane addSubview:self.stationScroll];

    NSSplitView *split = [[NSSplitView alloc] initWithFrame:NSMakeRect(0, 0, 600, 400)];
    [split setVertical:NO];
    self.showTable = [self streamTableWithColumns:@[@[@"name", @"Podcast", @300],
                                                    @[@"artist", @"Author", @200],
                                                    @[@"unplayed", @"Unplayed", @70],
                                                    @[@"state", @"", @90]]];
    self.episodeTable = [self streamTableWithColumns:@[@[@"played", @"", @18],
                                                       @[@"title", @"Episode", @340],
                                                       @[@"date", @"Released", @110],
                                                       @[@"length", @"Time", @70],
                                                       @[@"get", @"", @90]]];
    [self.episodeTable setAction:@selector(episodeClicked:)];
    NSMenu *episodeMenu = [[NSMenu alloc] initWithTitle:@"Episode"];
    [episodeMenu addItemWithTitle:@"Download Episode" action:@selector(downloadEpisode:) keyEquivalent:@""];
    [episodeMenu addItemWithTitle:@"Delete Download" action:@selector(deleteEpisodeDownload:) keyEquivalent:@""];
    [episodeMenu addItemWithTitle:@"Mark as Played" action:@selector(markEpisodePlayed:) keyEquivalent:@""];
    for (NSMenuItem *item in [episodeMenu itemArray]) {
        [item setTarget:self];
    }
    [self.episodeTable setMenu:episodeMenu];
    NSScrollView *shows = [self scrollViewWithTable:self.showTable];
    NSScrollView *episodes = [self scrollViewWithTable:self.episodeTable];
    [shows setFrame:NSMakeRect(0, 0, 600, 160)];
    [episodes setFrame:NSMakeRect(0, 161, 600, 239)];
    [split addSubview:shows];
    [split addSubview:episodes];
    [split setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    self.podcastPane = split;
    [self.contentPane addSubview:split];

    [[PodcastManager sharedManager] setDelegate:self];
    self.podcastShows = [[PodcastManager sharedManager] subscriptions];
    self.podcastEpisodes = @[];

    NSString *list = [[self.store directory] stringByAppendingPathComponent:@"Podcasts.plist"];
    NSString *folder = [[self.store musicFolderPath] stringByAppendingPathComponent:@"Podcasts"];
    self.podcastCenter = [[SLPodcastCenter alloc] initWithListFile:list folder:folder];
    [self.podcastCenter setDelegate:self];
    // New episodes are looked for soon after launch and then every hour
    [self performSelector:@selector(updatePodcasts:) withObject:nil afterDelay:5.0];
    self.podcastTimer = [NSTimer scheduledTimerWithTimeInterval:3600 target:self
                                                       selector:@selector(updatePodcasts:)
                                                       userInfo:nil repeats:YES];
}

- (IBAction)updatePodcasts:(id)sender
{
    [self.podcastCenter updateAll];
}

- (PodcastEpisode *)episodeAtRow:(NSInteger)row
{
    return row >= 0 && (NSUInteger)row < [self.podcastEpisodes count] ? self.podcastEpisodes[row] : nil;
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
    PodcastEpisode *e = [self episodeAtRow:[self.episodeTable clickedRow]];
    if (e == nil || [self.podcastCenter fileOfEpisode:e]) {
        return;
    }
    if ([self.podcastCenter progressOfEpisode:e] >= 0) {
        [self.podcastCenter cancelDownloadOfEpisode:e];
    } else {
        [self.podcastCenter downloadEpisode:e ofShow:[[PodcastManager sharedManager] currentShow]];
    }
}

- (IBAction)downloadEpisode:(id)sender
{
    PodcastEpisode *e = [self chosenEpisode];
    if (e) {
        [self.podcastCenter downloadEpisode:e ofShow:[[PodcastManager sharedManager] currentShow]];
    }
}

- (IBAction)deleteEpisodeDownload:(id)sender
{
    PodcastEpisode *e = [self chosenEpisode];
    if (e) {
        [self.podcastCenter deleteDownloadOfEpisode:e];
    }
}

- (IBAction)markEpisodePlayed:(id)sender
{
    PodcastEpisode *e = [self chosenEpisode];
    if (e) {
        [[PodcastManager sharedManager] markEpisodePlayed:e];
        [self.podcastCenter playedEpisodesDidChange];
    }
}

- (BOOL)validateEpisodeItem:(NSMenuItem *)item
{
    PodcastEpisode *e = [self chosenEpisode];
    if (e == nil) {
        return NO;
    }
    SEL action = [item action];
    if (action == @selector(downloadEpisode:)) {
        return [self.podcastCenter fileOfEpisode:e] == nil && [self.podcastCenter progressOfEpisode:e] < 0;
    }
    if (action == @selector(deleteEpisodeDownload:)) {
        return [self.podcastCenter fileOfEpisode:e] != nil;
    }
    return ![[PodcastManager sharedManager] isEpisodePlayed:e];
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
    [self.episodeTable reloadData];
    [self updateView];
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
        return (NSInteger)[self.podcastEpisodes count];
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
        return [[PodcastManager sharedManager] isSubscribed:p] ? @"Subscribed" : @"";
    }
    if ((NSUInteger)row >= [self.podcastEpisodes count]) {
        return nil;
    }
    PodcastEpisode *e = self.podcastEpisodes[row];
    if ([key isEqual:@"played"]) {
        // A dot for what has not been heard yet
        return [[PodcastManager sharedManager] isEpisodePlayed:e] ? @"" : @"\u2022";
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
        return [self.podcastCenter fileOfEpisode:e] ? @"" : @"Get";
    }
    if ([key isEqual:@"date"]) {
        static NSDateFormatter *dates;
        if (dates == nil) {
            dates = [[NSDateFormatter alloc] init];
            [dates setDateFormat:@"M/d/yy"];
        }
        return e.pubDate ? [dates stringFromDate:e.pubDate] : e.pubDateString;
    }
    return [e formattedDuration];
}

- (void)streamTableSelectionDidChange:(NSTableView *)table
{
    if (table == self.showTable) {
        NSInteger row = [table selectedRow];
        if (row >= 0 && (NSUInteger)row < [self.podcastShows count]) {
            self.podcastEpisodes = @[];
            [self.episodeTable reloadData];
            [[PodcastManager sharedManager] selectShow:self.podcastShows[row]];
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
    } else if (table == self.episodeTable && (NSUInteger)row < [self.podcastEpisodes count]) {
        PodcastEpisode *e = self.podcastEpisodes[row];
        Podcast *show = [[PodcastManager sharedManager] currentShow];
        [[PodcastManager sharedManager] markEpisodePlayed:e];
        // From the file when it was downloaded, so it plays without the network
        NSString *file = [self.podcastCenter fileOfEpisode:e];
        [self.playback playEpisodeURL:file ?: e.streamURL title:e.title show:show.name];
        [self.podcastCenter playedEpisodesDidChange];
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
            [podcasts unsubscribeFromPodcast:p];
        } else {
            [podcasts subscribeToPodcast:p];
        }
        [self reloadStreams];
        return;
    }
    // Nothing chosen: by the address of its feed
    NSString *url = SLAskForText(self.window, @"Subscribe to Podcast", @"Address of the podcast's feed:",
                                 @"https://example.com/feed.xml", nil, @"Subscribe");
    if ([url length] == 0) {
        return;
    }
    NSURL *address = [NSURL URLWithString:url];
    if (address == nil) {
        NSBeep();
        return;
    }
    // The feed is read first, for the podcast's name
    [self showActivity:@"Subscribing..."];
    PlayerRunInBackground(^{
        NSURLRequest *request = [NSURLRequest requestWithURL:address
                                                 cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                             timeoutInterval:20.0];
        NSData *feed = [NSURLConnection sendSynchronousRequest:request returningResponse:NULL error:NULL];
        NSString *title = SLFeedTitle(feed);
        PlayerRunOnMainThread(^{
            [self showActivity:nil];
            Podcast *p = [Podcast podcastWithPropertyList:@{@"feedURL": url, @"name": title ?: url}];
            if (p) {
                [podcasts subscribeToPodcast:p];
                [self reloadStreams];
            }
        });
    });
}

@end

@implementation SLMainWindowController (StreamsDelegate)

- (void)podcastCenterDidChange:(SLPodcastCenter *)center
{
    // A new reading of the feed shown brings its new episodes into view
    NSArray *latest = [center episodesOfShow:[[PodcastManager sharedManager] currentShow]];
    if (latest && [self.podcastEpisodes count] > 0 && ![latest isEqualToArray:self.podcastEpisodes]) {
        PodcastEpisode *selected = [self chosenEpisode];
        self.podcastEpisodes = latest;
        NSString *selectedID = selected ? [SLPodcastCenter identifierOfEpisode:selected] : nil;
        NSUInteger row = [latest indexOfObjectPassingTest:^BOOL(PodcastEpisode *e, NSUInteger i, BOOL *stop) {
            return selectedID && [[SLPodcastCenter identifierOfEpisode:e] isEqual:selectedID];
        }];
        if (row != NSNotFound) {
            [self.episodeTable selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
        }
    }
    [self.showTable reloadData];
    [self.episodeTable reloadData];
    [self updateView];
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
    self.podcastEpisodes = [self.podcastCenter episodesOfShow:show] ?: episodes ?: @[];
    [self.episodeTable setEmptyMessage:error ? [NSString stringWithFormat:@"The episodes could not be loaded: %@", error]
                                             : @"This podcast has no episodes."];
    [self.episodeTable setUsesAlternatingRowBackgroundColors:[self.podcastEpisodes count] > 0];
    [self.episodeTable reloadData];
}

@end
