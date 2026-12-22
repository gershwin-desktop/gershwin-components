/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "SLPodcastCenter.h"
#import "SLPodcastDownloads.h"
#import "PodcastManager.h"
#import "PodcastFeedParser.h"
#import "Podcast.h"
#import "PodcastEpisode.h"
#import "PlayerAsync.h"

/// No more than this many new episodes of a show are fetched at a time
static const NSUInteger kAutomaticLimit = 3;

/// One download, written to a partial file beside where it goes
@interface SLEpisodeDownload : NSObject
@property (nonatomic, copy) NSString *episodeID;
@property (nonatomic, copy) NSString *destination;
@property (nonatomic, copy) NSString *partial;
@property (nonatomic, strong) NSFileHandle *file;
@property (nonatomic, strong) NSURLConnection *connection;
@property (nonatomic, assign) long long expected;
@property (nonatomic, assign) long long received;
@end

@implementation SLEpisodeDownload
@end

@implementation SLPodcastCenter
{
    SLPodcastDownloads *_downloads;
    NSMutableDictionary *_active;      // episode ID -> SLEpisodeDownload
    NSMutableDictionary *_episodes;    // feed URL -> episode IDs
    NSMutableDictionary *_episodeObjects; // feed URL -> episodes, newest first
    NSUInteger _pendingFeeds;
    NSMutableSet *_artworkTried;       // feed URLs whose picture was asked for
}

+ (BOOL)downloadsAutomatically
{
    id value = [[NSUserDefaults standardUserDefaults] objectForKey:@"SoundLibraryPodcastAutoDownload"];
    return value ? [value boolValue] : YES;
}

+ (NSString *)identifierOfEpisode:(PodcastEpisode *)episode
{
    // As Player's podcast manager knows episodes, for the played marks
    return [episode guid] ?: [episode streamURL];
}

- (instancetype)initWithListFile:(NSString *)path folder:(NSString *)folder
{
    if ((self = [super init])) {
        _downloads = [[SLPodcastDownloads alloc] initWithFile:path folder:folder];
        _active = [NSMutableDictionary dictionary];
        _episodes = [NSMutableDictionary dictionary];
        _episodeObjects = [NSMutableDictionary dictionary];
        _artworkTried = [NSMutableSet set];
    }
    return self;
}

- (void)changed
{
    [_delegate podcastCenterDidChange:self];
}

#pragma mark - Downloads

- (NSString *)fileOfEpisode:(PodcastEpisode *)episode
{
    return [_downloads fileOfEpisode:[SLPodcastCenter identifierOfEpisode:episode]];
}

- (double)progressOfEpisode:(PodcastEpisode *)episode
{
    SLEpisodeDownload *d = _active[[SLPodcastCenter identifierOfEpisode:episode] ?: @""];
    if (d == nil) {
        return -1;
    }
    return d.expected > 0 ? MIN(1.0, (double)d.received / (double)d.expected) : 0;
}

- (void)downloadEpisode:(PodcastEpisode *)episode ofShow:(Podcast *)show
{
    NSString *identifier = [SLPodcastCenter identifierOfEpisode:episode];
    NSURL *url = [NSURL URLWithString:[episode streamURL] ?: @""];
    if (identifier == nil || url == nil || _active[identifier] || [self fileOfEpisode:episode]) {
        return;
    }
    SLEpisodeDownload *d = [[SLEpisodeDownload alloc] init];
    d.episodeID = identifier;
    d.destination = [_downloads pathForEpisodeTitled:[episode title] show:[show name] ?: [show feedURL]
                                                 URL:[episode streamURL] mimeType:[episode mimeType]];
    d.partial = [d.destination stringByAppendingPathExtension:@"download"];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:[d.destination stringByDeletingLastPathComponent]
  withIntermediateDirectories:YES attributes:nil error:NULL];
    if (![fm createFileAtPath:d.partial contents:nil attributes:nil]) {
        NSLog(@"SoundLibrary: cannot write %@", d.partial);
        return;
    }
    d.file = [NSFileHandle fileHandleForWritingAtPath:d.partial];
    _active[identifier] = d;
    d.connection = [[NSURLConnection alloc] initWithRequest:[NSURLRequest requestWithURL:url]
                                                   delegate:self startImmediately:NO];
    [d.connection scheduleInRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    [d.connection start];
    [self changed];
}

- (SLEpisodeDownload *)downloadOfConnection:(NSURLConnection *)connection
{
    for (SLEpisodeDownload *d in [_active allValues]) {
        if (d.connection == connection) {
            return d;
        }
    }
    return nil;
}

- (void)endDownload:(SLEpisodeDownload *)d succeeded:(BOOL)ok
{
    [d.file closeFile];
    d.file = nil;
    d.connection = nil;
    [_active removeObjectForKey:d.episodeID];
    NSFileManager *fm = [NSFileManager defaultManager];
    if (ok && [fm moveItemAtPath:d.partial toPath:d.destination error:NULL]) {
        [_downloads setFile:d.destination ofEpisode:d.episodeID];
        [_downloads save];
    } else {
        [fm removeItemAtPath:d.partial error:NULL];
    }
    [self changed];
}

- (void)cancelDownloadOfEpisode:(PodcastEpisode *)episode
{
    SLEpisodeDownload *d = _active[[SLPodcastCenter identifierOfEpisode:episode] ?: @""];
    if (d) {
        [d.connection cancel];
        [self endDownload:d succeeded:NO];
    }
}

- (void)deleteDownloadOfEpisode:(PodcastEpisode *)episode
{
    NSString *identifier = [SLPodcastCenter identifierOfEpisode:episode];
    NSString *path = [_downloads fileOfEpisode:identifier];
    if (path) {
        [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
    }
    [_downloads forgetEpisode:identifier];
    [_downloads save];
    [self changed];
}

- (void)connection:(NSURLConnection *)connection didReceiveResponse:(NSURLResponse *)response
{
    SLEpisodeDownload *d = [self downloadOfConnection:connection];
    d.expected = [response expectedContentLength];
    if ([response isKindOfClass:[NSHTTPURLResponse class]]
        && [(NSHTTPURLResponse *)response statusCode] >= 400) {
        [connection cancel];
        [self endDownload:d succeeded:NO];
    }
}

- (void)connection:(NSURLConnection *)connection didReceiveData:(NSData *)data
{
    SLEpisodeDownload *d = [self downloadOfConnection:connection];
    [d.file writeData:data];
    d.received += (long long)[data length];
    [self changed];
}

- (void)connectionDidFinishLoading:(NSURLConnection *)connection
{
    SLEpisodeDownload *d = [self downloadOfConnection:connection];
    if (d) {
        [self endDownload:d succeeded:d.received > 0];
    }
}

- (void)connection:(NSURLConnection *)connection didFailWithError:(NSError *)error
{
    SLEpisodeDownload *d = [self downloadOfConnection:connection];
    if (d) {
        NSLog(@"SoundLibrary: the episode could not be downloaded: %@", [error localizedDescription]);
        [self endDownload:d succeeded:NO];
    }
}

#pragma mark - Feeds and counts

- (NSInteger)unplayedCountOfShow:(Podcast *)show
{
    NSArray *ids = [show feedURL] ? _episodes[[show feedURL]] : nil;
    if (ids == nil) {
        return -1;
    }
    PodcastManager *manager = [PodcastManager sharedManager];
    // The manager knows played episodes by episode objects; one stands in
    return (NSInteger)SLUnplayedCount(ids, ^BOOL(NSString *identifier) {
        PodcastEpisode *e = [[PodcastEpisode alloc] init];
        [e setGuid:identifier];
        return [manager isEpisodePlayed:e];
    });
}

- (NSUInteger)unplayedCount
{
    NSUInteger total = 0;
    for (Podcast *p in [[PodcastManager sharedManager] subscriptions]) {
        NSInteger n = [self unplayedCountOfShow:p];
        total += n > 0 ? (NSUInteger)n : 0;
    }
    return total;
}

- (void)noteEpisodes:(NSArray *)episodes ofShow:(Podcast *)show
{
    if ([show feedURL] == nil) {
        return;
    }
    NSMutableArray *ids = [NSMutableArray array];
    NSMutableDictionary *byID = [NSMutableDictionary dictionary];
    for (PodcastEpisode *e in episodes) {
        NSString *identifier = [SLPodcastCenter identifierOfEpisode:e];
        if (identifier && byID[identifier] == nil) {
            [ids addObject:identifier];
            byID[identifier] = e;
        }
    }
    // Merged with what was read before, so an older copy of the feed
    // (Player's) never hides episodes a later reading found
    for (PodcastEpisode *e in _episodeObjects[[show feedURL]]) {
        NSString *identifier = [SLPodcastCenter identifierOfEpisode:e];
        if (identifier && byID[identifier] == nil) {
            byID[identifier] = e;
        }
    }
    NSArray *merged = [[byID allValues] sortedArrayUsingComparator:^NSComparisonResult(PodcastEpisode *a, PodcastEpisode *b) {
        NSDate *da = [a pubDate] ?: [NSDate distantPast];
        NSDate *db = [b pubDate] ?: [NSDate distantPast];
        return [db compare:da];
    }];
    _episodeObjects[[show feedURL]] = merged;
    NSMutableArray *allIDs = [NSMutableArray array];
    for (PodcastEpisode *e in merged) {
        [allIDs addObject:[SLPodcastCenter identifierOfEpisode:e]];
    }
    _episodes[[show feedURL]] = allIDs;
    PodcastManager *manager = [PodcastManager sharedManager];
    if ([manager isSubscribed:show]) {
        NSArray *fresh = [_downloads noteEpisodes:ids ofFeed:[show feedURL] limit:kAutomaticLimit];
        [_downloads save];
        if ([SLPodcastCenter downloadsAutomatically]) {
            for (NSString *identifier in fresh) {
                if (![manager isEpisodePlayed:byID[identifier]]) {
                    [self downloadEpisode:byID[identifier] ofShow:show];
                }
            }
        }
    }
    [self changed];
}

- (NSArray *)episodesOfShow:(Podcast *)show
{
    return [show feedURL] ? _episodeObjects[[show feedURL]] : nil;
}

- (void)updateAll
{
    if (_updating) {
        return;
    }
    NSArray *shows = [[PodcastManager sharedManager] subscriptions];
    if ([shows count] == 0) {
        return;
    }
    _updating = YES;
    _pendingFeeds = [shows count];
    [self changed];
    for (Podcast *show in shows) {
        [PodcastFeedParser fetchEpisodesForFeedURL:[show feedURL] completion:^(NSArray *episodes, NSError *error) {
            if (episodes) {
                [self noteEpisodes:episodes ofShow:show];
            }
            if (--self->_pendingFeeds == 0) {
                self->_updating = NO;
                [self changed];
            }
        }];
    }
}

- (void)playedEpisodesDidChange
{
    [self changed];
}

#pragma mark - Artwork

- (NSString *)artworkPathOfShow:(Podcast *)show
{
    NSString *feed = [show feedURL];
    if ([feed length] == 0 || [_artworkFolder length] == 0) {
        return nil;
    }
    return [_artworkFolder stringByAppendingPathComponent:SLPodcastArtworkFileName(feed)];
}

- (NSString *)artworkFileOfShow:(Podcast *)show
{
    NSString *path = [self artworkPathOfShow:show];
    return path && [[NSFileManager defaultManager] fileExistsAtPath:path] ? path : nil;
}

static NSData *fetchData(NSString *address)
{
    NSURL *url = [NSURL URLWithString:address ?: @""];
    if (url == nil) {
        return nil;
    }
    NSURLRequest *request = [NSURLRequest requestWithURL:url
                                             cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                         timeoutInterval:20.0];
    return [NSURLConnection sendSynchronousRequest:request returningResponse:NULL error:NULL];
}

- (void)fetchArtworkOfShow:(Podcast *)show
{
    NSString *path = [self artworkPathOfShow:show];
    NSString *feed = [show feedURL];
    // Once a session: a podcast without a picture is not asked again and again
    if (path == nil || [_artworkTried containsObject:feed] || [self artworkFileOfShow:show]) {
        return;
    }
    [_artworkTried addObject:feed];
    NSString *named = [show artworkURL];
    NSString *folder = _artworkFolder;
    PlayerRunInBackground(^{
        NSString *address = [named length] > 0 ? named : [[PodcastFeedParser feedWithData:fetchData(feed)] imageURL];
        NSData *data = [address length] > 0 ? fetchData(address) : nil;
        // Decoded on the main thread, as AppKit wants images made
        PlayerRunOnMainThread(^{
            BOOL saved = NO;
            // Only a picture is kept: an error page would stand in for the art
            if ([data length] > 0 && [[NSImage alloc] initWithData:data] != nil) {
                [[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES
                                                           attributes:nil error:NULL];
                saved = [data writeToFile:path atomically:YES];
            }
            if (saved && [self->_delegate respondsToSelector:@selector(podcastCenter:didLoadArtworkOfShow:)]) {
                [self->_delegate podcastCenter:self didLoadArtworkOfShow:show];
            }
        });
    });
}

@end
