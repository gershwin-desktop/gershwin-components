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

@interface SLMainWindowController (StreamsDelegate) <PodcastManagerDelegate>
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
                                                    @[@"state", @"", @90]]];
    self.episodeTable = [self streamTableWithColumns:@[@[@"played", @"", @18],
                                                       @[@"title", @"Episode", @340],
                                                       @[@"date", @"Released", @110],
                                                       @[@"length", @"Time", @70]]];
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
        [self.playback playEpisodeURL:e.streamURL title:e.title show:show.name];
        [self.episodeTable reloadData];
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
    Podcast *p = [Podcast podcastWithPropertyList:@{@"feedURL": url, @"name": url}];
    if (p) {
        [podcasts subscribeToPodcast:p];
        [self reloadStreams];
    }
}

@end

@implementation SLMainWindowController (StreamsDelegate)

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
    self.podcastEpisodes = episodes ?: @[];
    [self.episodeTable setEmptyMessage:error ? [NSString stringWithFormat:@"The episodes could not be loaded: %@", error]
                                             : @"This podcast has no episodes."];
    [self.episodeTable setUsesAlternatingRowBackgroundColors:[self.podcastEpisodes count] > 0];
    [self.episodeTable reloadData];
}

@end
