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
#import "PodcastLibrary.h"
#import "PlayerAsync.h"
#import "PodcastHTTP.h"

/// Shows that follow the preference get no more than this many new
/// episodes downloaded at a time
static const NSUInteger kAutomaticLimit = 3;

static NSString *const kRefreshDefaultsKey = @"SoundLibraryPodcastRefresh";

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
    NSMutableDictionary *_unsubscribed; // feed URL -> episodes of shows looked at, this session
    NSMutableSet *_checking;           // feed URLs being checked
    NSMutableSet *_artworkTried;       // feed URLs whose picture was asked for
}

+ (BOOL)downloadsAutomatically
{
    id value = [[NSUserDefaults standardUserDefaults] objectForKey:@"SoundLibraryPodcastAutoDownload"];
    return value ? [value boolValue] : YES;
}

+ (PodcastRefreshInterval)refreshInterval
{
    id value = [[NSUserDefaults standardUserDefaults] objectForKey:kRefreshDefaultsKey];
    NSInteger interval = value ? [value integerValue] : PodcastRefreshHourly;
    return interval >= PodcastRefreshManually && interval <= PodcastRefreshWeekly
        ? (PodcastRefreshInterval)interval : PodcastRefreshHourly;
}

+ (void)setRefreshInterval:(PodcastRefreshInterval)interval
{
    [[NSUserDefaults standardUserDefaults] setInteger:interval forKey:kRefreshDefaultsKey];
}

+ (NSString *)identifierOfEpisode:(PodcastEpisode *)episode
{
    // As Player's podcast manager knows episodes, for the played marks
    return [episode identifier];
}

- (instancetype)initWithListFile:(NSString *)path libraryFile:(NSString *)libraryPath
                          folder:(NSString *)folder
{
    if ((self = [super init])) {
        _downloads = [[SLPodcastDownloads alloc] initWithFile:path folder:folder];
        _library = [[PodcastLibrary alloc] initWithFile:libraryPath];
        _active = [NSMutableDictionary dictionary];
        _unsubscribed = [NSMutableDictionary dictionary];
        _checking = [NSMutableSet set];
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
    NSString *identifier = [SLPodcastCenter identifierOfEpisode:episode];
    NSString *file = [_downloads fileOfEpisode:identifier];
    NSString *legacy = [episode legacyIdentifier];
    if (file == nil && legacy && identifier && ![legacy isEqualToString:identifier]) {
        // Downloaded before episodes were known within their show
        file = [_downloads fileOfEpisode:legacy];
        if (file) {
            [_downloads forgetEpisode:legacy];
            [_downloads setFile:file ofEpisode:identifier];
            [_downloads save];
        }
    }
    return file;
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

- (NSArray *)episodeIDsOfShow:(Podcast *)show
{
    NSMutableArray *ids = [NSMutableArray array];
    for (PodcastEpisode *e in [self episodesOfShow:show]) {
        NSString *identifier = [SLPodcastCenter identifierOfEpisode:e];
        if (identifier) {
            [ids addObject:identifier];
        }
    }
    return ids;
}

- (void)removeDownloadsOfShow:(Podcast *)show
{
    [_downloads removeEpisodes:[self episodeIDsOfShow:show] except:_playingEpisodeID];
    [_downloads save];
    [self changed];
}

- (long long)downloadSizeOfShow:(Podcast *)show
{
    return [_downloads sizeOfEpisodes:[self episodeIDsOfShow:show]];
}

- (long long)downloadSize
{
    // Only what belongs to a subscription; the rest is not the user's to free here
    long long total = 0;
    for (Podcast *show in [[PodcastManager sharedManager] subscriptions]) {
        total += [self downloadSizeOfShow:show];
    }
    return total;
}

- (NSURLRequest *)connection:(NSURLConnection *)connection willSendRequest:(NSURLRequest *)request
            redirectResponse:(NSURLResponse *)redirectResponse
{
    // Hosts of episodes move them on to other addresses, relative ones too
    return PodcastRedirectRequest(request, redirectResponse);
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
        NSLog(@"SoundLibrary: the episode could not be downloaded: %@", PodcastNetworkErrorText(error));
        [self endDownload:d succeeded:NO];
    }
}

#pragma mark - Checking feeds

- (BOOL)isUpdating
{
    return [_checking count] > 0;
}

- (BOOL)isRefreshingShow:(Podcast *)show
{
    return [show feedURL] != nil && [_checking containsObject:[show feedURL]];
}

- (NSString *)errorOfShow:(Podcast *)show
{
    return [_library errorOfFeed:[show feedURL]];
}

- (void)refreshShow:(Podcast *)show
{
    NSString *feed = [show feedURL];
    if (feed == nil || [_checking containsObject:feed]) {
        return;
    }
    [_checking addObject:feed];
    [self changed];
    // The validators of the last reading: an unchanged feed is not sent again
    [PodcastFeedParser fetchFeedURL:feed etag:[_library etagOfFeed:feed] lastModified:[_library lastModifiedOfFeed:feed]
                         completion:^(PodcastFeedFetch *result) {
        [self->_checking removeObject:feed];
        if (![[PodcastManager sharedManager] isSubscribed:show]) {
            [self changed];
            return;
        }
        if ([result feed]) {
            // Imported subscriptions are named by the file, until read
            [[PodcastManager sharedManager] takeDetailsOfFeed:[result feed] forShow:show];
        }
        NSArray *fresh = [self->_library noteFetch:result ofFeed:feed atDate:[NSDate date]];
        [self downloadNewEpisodes:fresh ofShow:show];
        [self applySettingsOfShow:show];
        [self->_library save];
        [self changed];
    }];
}

- (void)refreshAll
{
    for (Podcast *show in [[PodcastManager sharedManager] subscriptions]) {
        [self refreshShow:show];
    }
}

- (void)refreshDue
{
    PodcastRefreshInterval interval = [SLPodcastCenter refreshInterval];
    NSDate *now = [NSDate date];
    for (Podcast *show in [[PodcastManager sharedManager] subscriptions]) {
        NSString *feed = [show feedURL];
        if (PodcastRefreshIsDue(interval, [_library settingsOfFeed:feed], [_library lastCheckOfFeed:feed], now)) {
            [self refreshShow:show];
        }
    }
}

- (void)refreshAtLaunch
{
    if ([SLPodcastCenter refreshInterval] == PodcastRefreshManually) {
        return;
    }
    for (Podcast *show in [[PodcastManager sharedManager] subscriptions]) {
        if ([[_library settingsOfFeed:[show feedURL]] check] != PodcastCheckNever) {
            [self refreshShow:show];
        }
    }
    // Downloads kept longer than the settings allow go, also with no check
    for (Podcast *show in [[PodcastManager sharedManager] subscriptions]) {
        [self applySettingsOfShow:show];
    }
}

#pragma mark - Episodes and counts

- (BOOL)isEpisodePlayed:(PodcastEpisode *)episode
{
    return [[PodcastManager sharedManager] isEpisodePlayed:episode];
}

- (BOOL)isEpisodeNew:(PodcastEpisode *)episode ofShow:(Podcast *)show
{
    return ![self isEpisodePlayed:episode]
        && [_library isEpisodeNew:episode ofFeed:[show feedURL] atDate:[NSDate date]];
}

- (void)markEpisodes:(NSArray *)episodes played:(BOOL)played
{
    [[PodcastManager sharedManager] markEpisodes:episodes played:played];
    NSDate *now = [NSDate date];
    for (PodcastEpisode *e in episodes) {
        // Kept the first time only: deleting after a while counts from then
        if (!played || [_library playedDateOfEpisode:e] == nil) {
            [_library setPlayedDate:played ? now : nil ofEpisode:e];
        }
    }
    if (played) {
        // A show that keeps only unplayed episodes lets these go now
        for (Podcast *show in [[PodcastManager sharedManager] subscriptions]) {
            [self applySettingsOfShow:show];
        }
    }
    [_library save];
    [self changed];
}

- (NSInteger)unplayedCountOfShow:(Podcast *)show
{
    NSArray *episodes = [self episodesOfShow:show];
    if (episodes == nil) {
        return -1;
    }
    PodcastManager *manager = [PodcastManager sharedManager];
    return (NSInteger)PodcastUnplayedCount(episodes, ^BOOL(PodcastEpisode *e) {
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
    NSString *feed = [show feedURL];
    if (feed == nil) {
        return;
    }
    for (PodcastEpisode *e in episodes) {
        if ([e feedURL] == nil) {
            [e setFeedURL:feed];
        }
    }
    if (![[PodcastManager sharedManager] isSubscribed:show]) {
        // Merged with what was read before, so an older copy of the feed
        // (Player's) never hides episodes a later reading found
        NSMutableArray *all = [NSMutableArray arrayWithArray:episodes];
        NSMutableSet *ids = [NSMutableSet setWithArray:[episodes valueForKey:@"identifier"]];
        for (PodcastEpisode *e in _unsubscribed[feed]) {
            if ([e identifier] && ![ids containsObject:[e identifier]]) {
                [all addObject:e];
            }
        }
        _unsubscribed[feed] = PodcastEpisodesNewestFirst(all);
        [self changed];
        return;
    }
    NSArray *fresh = [_library noteEpisodes:episodes ofFeed:feed atDate:[NSDate date]];
    [self downloadNewEpisodes:fresh ofShow:show];
    [_library save];
    [self changed];
}

- (NSArray *)episodesOfShow:(Podcast *)show
{
    NSString *feed = [show feedURL];
    return feed ? ([_library episodesOfFeed:feed] ?: _unsubscribed[feed]) : nil;
}

- (void)playedEpisodesDidChange
{
    [self changed];
}

#pragma mark - Settings

- (PodcastShowSettings *)settingsOfShow:(Podcast *)show
{
    return [_library settingsOfFeed:[show feedURL]];
}

- (void)setSettings:(PodcastShowSettings *)settings ofShow:(Podcast *)show
{
    [_library setSettings:settings ofFeed:[show feedURL]];
    [self applySettingsOfShow:show];
    [_library save];
    [self changed];
}

- (void)forgetShow:(Podcast *)show removingDownloads:(BOOL)removeDownloads
{
    if (removeDownloads) {
        [_downloads removeEpisodes:[self episodeIDsOfShow:show] except:_playingEpisodeID];
        [_downloads save];
    }
    [self forgetShow:show];
}

- (void)forgetShow:(Podcast *)show
{
    [_library forgetFeed:[show feedURL]];
    [_library save];
    [self changed];
}

- (void)downloadNewEpisodes:(NSArray *)fresh ofShow:(Podcast *)show
{
    NSMutableArray *wanted = [NSMutableArray array];
    for (PodcastEpisode *e in fresh) {
        if (![self isEpisodePlayed:e] && [self fileOfEpisode:e] == nil) {
            [wanted addObject:e];
        }
    }
    PodcastShowSettings *settings = [self settingsOfShow:show];
    PodcastDownloadMode fallback = [SLPodcastCenter downloadsAutomatically] ? PodcastDownloadAllNew : PodcastDownloadNone;
    NSArray *chosen = [settings episodesToDownloadAmong:wanted fallback:fallback];
    if ([settings download] == PodcastDownloadDefault && [chosen count] > kAutomaticLimit) {
        chosen = [chosen subarrayWithRange:NSMakeRange(0, kAutomaticLimit)];
    }
    for (PodcastEpisode *e in chosen) {
        [self downloadEpisode:e ofShow:show];
    }
}

/// Removes the downloads the show's settings no longer keep
- (void)applySettingsOfShow:(Podcast *)show
{
    NSArray *episodes = [self episodesOfShow:show];
    if ([episodes count] == 0) {
        return;
    }
    NSString *playing = _playingEpisodeID;
    PodcastLibrary *library = _library;
    NSArray *gone = [[self settingsOfShow:show] downloadsToRemoveAmong:episodes
        downloaded:^BOOL(PodcastEpisode *e) {
            return [self fileOfEpisode:e] != nil && ![[e identifier] isEqual:playing];
        }
        played:^BOOL(PodcastEpisode *e) {
            return [self isEpisodePlayed:e];
        }
        playedDate:^NSDate *(PodcastEpisode *e) {
            return [library playedDateOfEpisode:e];
        }
        atDate:[NSDate date]];
    for (PodcastEpisode *e in gone) {
        [self deleteDownloadOfEpisode:e];
    }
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
    return PodcastHTTPGet(request, NULL, NULL);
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
        NSString *address = [named length] > 0 ? named : [[PodcastFeedParser feedWithData:fetchData(feed) baseURL:[NSURL URLWithString:feed]] imageURL];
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
