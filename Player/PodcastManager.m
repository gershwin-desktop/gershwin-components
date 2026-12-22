/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PodcastManager.h"
#import "PodcastHTTP.h"
#import "PlayerAsync.h"
#import "Podcast.h"
#import "PodcastEpisode.h"
#import "PodcastSearch.h"
#import "PodcastFeedParser.h"
#import "PodcastSharedFile.h"
#import "PodcastOPML.h"

static NSString *const kPodcastSubscriptionsDefaultsKey = @"PlayerPodcastSubscriptions";
static NSString *const kPodcastPlayedEpisodesDefaultsKey = @"PlayerPodcastPlayedEpisodes";

NSString *const PodcastManagerFilesDidChangeNotification = @"PodcastManagerFilesDidChangeNotification";

@implementation PodcastManager

@synthesize delegate = _delegate;
@synthesize searchResults = _searchResults;
@synthesize currentShow = _currentShow;
@synthesize episodes = _episodes;

+ (instancetype)sharedManager
{
    static PodcastManager *shared = nil;
    @synchronized(self) {
        if (shared == nil) {
            shared = [[self alloc] init];
            // The other program's subscriptions and marks show here soon
            shared->_lookTimer = [[NSTimer scheduledTimerWithTimeInterval:3.0 target:shared
                                                                 selector:@selector(lookAtFiles:)
                                                                 userInfo:nil repeats:YES] retain];
        }
    }
    return shared;
}

- (instancetype)init
{
    return [self initWithDirectory:PodcastStorageDirectory()];
}

- (instancetype)initWithDirectory:(NSString *)directory
{
    self = [super init];
    if (self) {
        _searchResults = [[NSArray alloc] init];
        _episodeCache = [[NSMutableDictionary alloc] init];
        _artworkImages = [[NSMutableDictionary alloc] init];
        _downloadingArtworkKeys = [[NSMutableSet alloc] init];
        _artworkQueue = [[NSOperationQueue alloc] init];
        [_artworkQueue setMaxConcurrentOperationCount:3];
        _subscriptions = [[NSMutableArray alloc] init];
        _addedDates = [[NSMutableDictionary alloc] init];
        _playedEpisodeDates = [[NSMutableDictionary alloc] init];
        _subscriptionsFile = [[PodcastSharedFile alloc] initWithPath:
            [directory stringByAppendingPathComponent:@"Subscriptions.plist"]];
        _playedFile = [[PodcastSharedFile alloc] initWithPath:
            [directory stringByAppendingPathComponent:@"Played Episodes.plist"]];
        [self takeSubscriptions:[_subscriptionsFile read]];
        [self takePlayed:[_playedFile read]];
        [self takeOverDefaults];
    }
    return self;
}

- (void)dealloc
{
    [_searchResults release];
    [_subscriptions release];
    [_currentShow release];
    [_episodes release];
    [_episodeCache release];
    [_artworkImages release];
    [_downloadingArtworkKeys release];
    [_artworkQueue cancelAllOperations];
    [_artworkQueue release];
    [_lookTimer invalidate];
    [_lookTimer release];
    [_playedEpisodeDates release];
    [_addedDates release];
    [_subscriptionsFile release];
    [_playedFile release];
    [super dealloc];
}

- (NSArray *)subscriptions
{
    return _subscriptions;
}

#pragma mark - Subscriptions

/// The file's shows, in the order they were subscribed to
- (void)takeSubscriptions:(NSDictionary *)plist
{
    NSDictionary *shows = [plist isKindOfClass:[NSDictionary class]] ? [plist objectForKey:@"Shows"] : nil;
    [_subscriptions removeAllObjects];
    [_addedDates removeAllObjects];
    if (![shows isKindOfClass:[NSDictionary class]]) {
        return;
    }
    for (NSString *feed in shows) {
        Podcast *podcast = [Podcast podcastWithPropertyList:[shows objectForKey:feed]];
        NSDate *added = [[shows objectForKey:feed] objectForKey:@"Added"];
        if (podcast) {
            [_subscriptions addObject:podcast];
            [_addedDates setObject:[added isKindOfClass:[NSDate class]] ? added : [NSDate distantPast]
                            forKey:[podcast feedURL]];
        }
    }
    [_subscriptions sortUsingComparator:^NSComparisonResult(Podcast *x, Podcast *y) {
        NSComparisonResult r = [[_addedDates objectForKey:[x feedURL]] compare:[_addedDates objectForKey:[y feedURL]]];
        return r != NSOrderedSame ? r : [[x feedURL] compare:[y feedURL]];
    }];
}

- (void)saveSubscriptions
{
    NSMutableDictionary *shows = [NSMutableDictionary dictionary];
    for (Podcast *podcast in _subscriptions) {
        NSMutableDictionary *plist = [NSMutableDictionary dictionaryWithDictionary:[podcast propertyList]];
        [plist setValue:[_addedDates objectForKey:[podcast feedURL]] forKey:@"Added"];
        [shows setObject:plist forKey:[podcast feedURL]];
    }
    id written = [_subscriptionsFile save:[NSDictionary dictionaryWithObject:shows forKey:@"Shows"]];
    if (written) {
        // With what the other program subscribed to meanwhile
        [self takeSubscriptions:written];
    }
}

- (void)takePlayed:(NSDictionary *)plist
{
    NSDictionary *played = [plist isKindOfClass:[NSDictionary class]] ? [plist objectForKey:@"Played"] : nil;
    [_playedEpisodeDates removeAllObjects];
    if ([played isKindOfClass:[NSDictionary class]]) {
        [_playedEpisodeDates addEntriesFromDictionary:played];
    }
}

- (void)savePlayed
{
    id written = [_playedFile save:[NSDictionary dictionaryWithObject:
        [NSDictionary dictionaryWithDictionary:_playedEpisodeDates] forKey:@"Played"]];
    if (written) {
        [self takePlayed:written];
    }
}

/// Kept in this program's defaults before both programs shared them:
/// added to the shared files once, then gone from the defaults
- (void)takeOverDefaults
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSArray *plists = [defaults arrayForKey:kPodcastSubscriptionsDefaultsKey];
    NSArray *played = [defaults arrayForKey:kPodcastPlayedEpisodesDefaultsKey];
    if (plists == nil && played == nil) {
        return;
    }
    NSUInteger n = 0;
    for (NSDictionary *plist in plists) {
        Podcast *podcast = [Podcast podcastWithPropertyList:plist];
        if (podcast && ![self isSubscribed:podcast]) {
            [_subscriptions addObject:podcast];
            // In the order the defaults had them
            [_addedDates setObject:[NSDate dateWithTimeIntervalSinceNow:(NSTimeInterval)n++ / 1000.0]
                            forKey:[podcast feedURL]];
        }
    }
    for (NSString *identifier in played) {
        if ([identifier isKindOfClass:[NSString class]] && [_playedEpisodeDates objectForKey:identifier] == nil) {
            [_playedEpisodeDates setObject:[NSDate date] forKey:identifier];
        }
    }
    [self saveSubscriptions];
    [self savePlayed];
    [defaults removeObjectForKey:kPodcastSubscriptionsDefaultsKey];
    [defaults removeObjectForKey:kPodcastPlayedEpisodesDefaultsKey];
    [defaults synchronize];
}

- (BOOL)reloadIfChanged
{
    BOOL subscriptions = [_subscriptionsFile changedOnDisk];
    BOOL played = [_playedFile changedOnDisk];
    if (subscriptions) {
        [self takeSubscriptions:[_subscriptionsFile read]];
    }
    if (played) {
        [self takePlayed:[_playedFile read]];
    }
    if (subscriptions && _delegate != nil
        && [_delegate respondsToSelector:@selector(podcastManagerDidUpdateSubscriptions:)]) {
        [_delegate podcastManagerDidUpdateSubscriptions:self];
    }
    return subscriptions || played;
}

- (void)lookAtFiles:(NSTimer *)timer
{
    if ([self reloadIfChanged]) {
        [[NSNotificationCenter defaultCenter] postNotificationName:PodcastManagerFilesDidChangeNotification
                                                            object:self];
    }
}

- (BOOL)isSubscribed:(Podcast *)podcast
{
    for (Podcast *existing in _subscriptions) {
        if ([existing isSamePodcastAs:podcast]) {
            return YES;
        }
    }
    return NO;
}

- (void)takeDetailsOfFeed:(PodcastFeed *)feed forShow:(Podcast *)podcast
{
    BOOL changed = NO;
    for (Podcast *existing in _subscriptions) {
        if ([existing isSamePodcastAs:podcast]) {
            changed = [existing takeDetailsOfFeed:feed] || changed;
        }
    }
    [podcast takeDetailsOfFeed:feed];
    if (!changed) {
        return;
    }
    [self saveSubscriptions];
    if (_delegate != nil && [_delegate respondsToSelector:@selector(podcastManagerDidUpdateSubscriptions:)]) {
        [_delegate podcastManagerDidUpdateSubscriptions:self];
    }
}

- (void)subscribeToPodcast:(Podcast *)podcast
{
    // Without a feed there is nothing to subscribe to
    if (!podcast || [podcast feedURL] == nil || [self isSubscribed:podcast]) {
        return;
    }
    [_subscriptions addObject:podcast];
    [_addedDates setObject:[NSDate date] forKey:[podcast feedURL]];
    [self saveSubscriptions];
    if (_delegate != nil && [_delegate respondsToSelector:@selector(podcastManagerDidUpdateSubscriptions:)]) {
        [_delegate podcastManagerDidUpdateSubscriptions:self];
    }
}

- (void)unsubscribeFromPodcast:(Podcast *)podcast
{
    NSUInteger index = NSNotFound;
    for (NSUInteger i = 0; i < [_subscriptions count]; i++) {
        if ([[_subscriptions objectAtIndex:i] isSamePodcastAs:podcast]) {
            index = i;
            break;
        }
    }
    if (index == NSNotFound) {
        return;
    }
    [_addedDates removeObjectForKey:[[_subscriptions objectAtIndex:index] feedURL]];
    [_subscriptions removeObjectAtIndex:index];
    [self saveSubscriptions];
    if (_delegate != nil && [_delegate respondsToSelector:@selector(podcastManagerDidUpdateSubscriptions:)]) {
        [_delegate podcastManagerDidUpdateSubscriptions:self];
    }
}

- (void)subscribeToFeedAddress:(NSString *)typed
                    completion:(void (^)(Podcast *show, NSArray *episodes, NSString *error))completion
{
    NSString *address = PodcastFeedAddress(typed);
    if (address == nil) {
        completion(nil, nil, NSLocalizedString(@"Type the address of the feed, as in https://example.com/feed.xml.", @""));
        return;
    }
    Podcast *wanted = [Podcast podcastWithPropertyList:[NSDictionary dictionaryWithObject:address forKey:@"feedURL"]];
    for (Podcast *existing in _subscriptions) {
        if ([existing isSamePodcastAs:wanted]) {
            completion(existing, nil, nil);
            return;
        }
    }
    void (^done)(Podcast *, NSArray *, NSString *) = [completion copy];
    [PodcastFeedParser fetchFeedURL:address etag:nil lastModified:nil completion:^(PodcastFeedFetch *result) {
        if ([result outcome] != PodcastFetchRead) {
            done(nil, nil, [result errorText] ?: NSLocalizedString(@"The feed could not be read.", @""));
            [done release];
            return;
        }
        PodcastFeed *feed = [result feed];
        NSMutableDictionary *plist = [NSMutableDictionary dictionaryWithObject:address forKey:@"feedURL"];
        [plist setValue:[feed title] ?: address forKey:@"name"];
        [plist setValue:[feed author] forKey:@"artistName"];
        [plist setValue:[feed imageURL] forKey:@"artworkURL"];
        Podcast *show = [Podcast podcastWithPropertyList:plist];
        [self subscribeToPodcast:show];
        done(show, [feed episodes], nil);
        [done release];
    }];
}

- (NSString *)importPodcastsFromData:(NSData *)data added:(NSArray **)added
{
    NSArray *shows = [PodcastOPML podcastsInData:data];
    NSMutableArray *subscribed = [NSMutableArray array];
    for (Podcast *show in shows) {
        if (![self isSubscribed:show]) {
            [self subscribeToPodcast:show];
            [subscribed addObject:show];
        }
    }
    if (added) {
        *added = subscribed;
    }
    if (shows == nil) {
        return nil;
    }
    if ([shows count] == 0) {
        return NSLocalizedString(@"That file lists no podcasts.", @"");
    }
    NSUInteger n = [subscribed count];
    return n == 0 ? NSLocalizedString(@"You are subscribed to all of these podcasts already.", @"")
        : n == 1 ? NSLocalizedString(@"Subscribed to 1 podcast.", @"")
        : [NSString stringWithFormat:NSLocalizedString(@"Subscribed to %lu podcasts.", @""), (unsigned long)n];
}

- (void)forgetReadEpisodes
{
    [_episodeCache removeAllObjects];
}

#pragma mark - Search

- (void)searchPodcasts:(NSString *)query
{
    if ([query length] == 0) {
        [_searchResults release];
        _searchResults = [[NSArray alloc] init];
        if (_delegate != nil && [_delegate respondsToSelector:@selector(podcastManagerDidUpdateSearchResults:)]) {
            [_delegate podcastManagerDidUpdateSearchResults:self];
        }
        return;
    }

    if (_delegate != nil && [_delegate respondsToSelector:@selector(podcastManagerDidUpdateStatus:status:)]) {
        [_delegate podcastManagerDidUpdateStatus:self status:[NSString stringWithFormat:NSLocalizedString(@"Searching: %@", @""), query]];
    }

    [[PodcastSearch sharedSearch] searchPodcasts:query completion:^(NSArray *podcasts, NSError *error) {
        if (!podcasts) {
            if (_delegate != nil && [_delegate respondsToSelector:@selector(podcastManagerDidUpdateStatus:status:)]) {
                [_delegate podcastManagerDidUpdateStatus:self status:
                    error ? PodcastNetworkErrorText(error) : NSLocalizedString(@"Search failed", @"")];
            }
            return;
        }
        [_searchResults release];
        _searchResults = [podcasts retain];
        if (_delegate != nil && [_delegate respondsToSelector:@selector(podcastManagerDidUpdateSearchResults:)]) {
            [_delegate podcastManagerDidUpdateSearchResults:self];
        }
        if (_delegate != nil && [_delegate respondsToSelector:@selector(podcastManagerDidUpdateStatus:status:)]) {
            [_delegate podcastManagerDidUpdateStatus:self status:
                [NSString stringWithFormat:NSLocalizedString(@"%tu podcasts", @""), [podcasts count]]];
        }
    }];
}

#pragma mark - Episodes

- (void)selectShow:(Podcast *)podcast
{
    if (!podcast || [podcast feedURL] == nil) {
        return;
    }
    [_currentShow release];
    _currentShow = [podcast retain];
    NSUInteger attempt = ++_episodeFetchAttempt;

    NSArray *cached = [_episodeCache objectForKey:[podcast feedURL]];
    if (cached) {
        [_episodes release];
        _episodes = [cached retain];
        if (_delegate != nil && [_delegate respondsToSelector:@selector(podcastManager:didUpdateEpisodesForShow:episodes:error:)]) {
            [_delegate podcastManager:self didUpdateEpisodesForShow:podcast episodes:cached error:nil];
        }
        return;
    }

    if (_delegate != nil && [_delegate respondsToSelector:@selector(podcastManagerDidUpdateStatus:status:)]) {
        [_delegate podcastManagerDidUpdateStatus:self status:NSLocalizedString(@"Loading episodes...", @"")];
    }

    [PodcastFeedParser fetchEpisodesForFeedURL:[podcast feedURL] completion:^(NSArray *episodes, NSError *error) {
        if (attempt != self->_episodeFetchAttempt) {
            return;   // a different show was selected meanwhile
        }
        if (episodes) {
            [self->_episodeCache setObject:episodes forKey:[podcast feedURL]];
            [self->_episodes release];
            self->_episodes = [episodes retain];
        }
        if (_delegate != nil && [_delegate respondsToSelector:@selector(podcastManager:didUpdateEpisodesForShow:episodes:error:)]) {
            [_delegate podcastManager:self didUpdateEpisodesForShow:podcast episodes:episodes
                                  error:episodes ? nil : (error ? PodcastNetworkErrorText(error) : NSLocalizedString(@"Could not load episodes", @""))];
        }
    }];
}

- (void)clearSelectedShow
{
    ++_episodeFetchAttempt;
    [_currentShow release];
    _currentShow = nil;
    [_episodes release];
    _episodes = nil;
}

#pragma mark - Artwork

- (NSString *)keyForPodcast:(Podcast *)podcast
{
    return [podcast collectionId] ?: [podcast feedURL];
}

- (NSImage *)imageForPodcast:(Podcast *)podcast
{
    if (!podcast) return nil;
    NSString *key = [self keyForPodcast:podcast];
    if (!key) return nil;
    NSImage *image = [_artworkImages objectForKey:key];
    if (image) return image;
    return [self textPlaceholderForPodcast:podcast];
}

- (NSImage *)textPlaceholderForPodcast:(Podcast *)podcast
{
    NSString *name = [podcast name] ?: NSLocalizedString(@"Podcast", @"");
    NSSize size = NSMakeSize(200, 200);

    NSImage *image = [[NSImage alloc] initWithSize:size];
    [image lockFocus];

    [[NSColor colorWithCalibratedWhite:0.25 alpha:1.0] setFill];
    [NSBezierPath fillRect:NSMakeRect(0, 0, size.width, size.height)];

    NSMutableParagraphStyle *para = [[NSMutableParagraphStyle alloc] init];
    [para setAlignment:NSTextAlignmentCenter];
    [para setLineBreakMode:NSLineBreakByTruncatingTail];

    NSDictionary *attrs = @{
        NSFontAttributeName: [NSFont boldSystemFontOfSize:15.0],
        NSForegroundColorAttributeName: [NSColor whiteColor],
        NSParagraphStyleAttributeName: para
    };
    [para release];

    NSAttributedString *as = [[NSAttributedString alloc] initWithString:name attributes:attrs];
    NSRect textRect = NSMakeRect(12, size.height / 2.0 - 30, size.width - 24, 60);
    [as drawInRect:textRect];
    [as release];

    [image unlockFocus];
    [image autorelease];
    return image;
}

- (void)prefetchArtworkForPodcast:(Podcast *)podcast atIndex:(NSUInteger)index
{
    if (!podcast) return;
    NSString *key = [self keyForPodcast:podcast];
    if (!key) return;
    if ([_artworkImages objectForKey:key]) return;

    @synchronized(_downloadingArtworkKeys) {
        if ([_downloadingArtworkKeys containsObject:key]) return;
        [_downloadingArtworkKeys addObject:key];
    }

    NSString *urlString = [podcast artworkURL];
    if (!urlString || [urlString length] == 0) {
        @synchronized(_downloadingArtworkKeys) {
            [_downloadingArtworkKeys removeObject:key];
        }
        return;
    }

    [_artworkQueue addOperationWithBlock:^{
        @autoreleasepool {
            NSURL *url = [NSURL URLWithString:urlString];
            NSData *data = nil;
            if (url) {
                NSURLRequest *request = [NSURLRequest requestWithURL:url
                                                         cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                     timeoutInterval:15.0];
                data = PodcastHTTPGet(request, NULL, NULL);
            }

            PlayerRunOnMainThread(^{
                if (data) {
                    NSImage *image = [[NSImage alloc] initWithData:data];
                    if (image) {
                        [self->_artworkImages setObject:image forKey:key];
                        [image release];
                        if (self->_delegate != nil &&
                            [self->_delegate respondsToSelector:@selector(podcastManager:didLoadArtworkAtIndex:)]) {
                            [self->_delegate podcastManager:self didLoadArtworkAtIndex:index];
                        }
                    }
                }
                @synchronized(self->_downloadingArtworkKeys) {
                    [self->_downloadingArtworkKeys removeObject:key];
                }
            });
        }
    }];
}

#pragma mark - Played episodes

- (NSString *)identifierForEpisode:(PodcastEpisode *)episode
{
    return [episode identifier];
}

- (BOOL)isEpisodePlayed:(PodcastEpisode *)episode
{
    NSString *identifier = [self identifierForEpisode:episode];
    if (identifier == nil) {
        return NO;
    }
    if ([_playedEpisodeDates objectForKey:identifier]) {
        return YES;
    }
    // Marked before episodes were known within their show: the mark moves
    // to the first show's episode asked about
    NSString *legacy = [episode legacyIdentifier];
    NSDate *date = legacy && ![legacy isEqualToString:identifier] ? [_playedEpisodeDates objectForKey:legacy] : nil;
    if (date) {
        [_playedEpisodeDates setObject:date forKey:identifier];
        [_playedEpisodeDates removeObjectForKey:legacy];
        [self savePlayed];
        return YES;
    }
    return NO;
}

- (void)markEpisodePlayed:(PodcastEpisode *)episode
{
    NSString *identifier = [self identifierForEpisode:episode];
    if (identifier == nil || [_playedEpisodeDates objectForKey:identifier]) {
        return;
    }
    [_playedEpisodeDates setObject:[NSDate date] forKey:identifier];
    [self savePlayed];
}

- (void)markEpisodes:(NSArray *)episodes played:(BOOL)played
{
    BOOL changed = NO;
    for (PodcastEpisode *episode in episodes) {
        NSString *identifier = [self identifierForEpisode:episode];
        if (identifier == nil || ([_playedEpisodeDates objectForKey:identifier] != nil) == played) {
            continue;
        }
        if (played) {
            [_playedEpisodeDates setObject:[NSDate date] forKey:identifier];
        } else {
            [_playedEpisodeDates removeObjectForKey:identifier];
        }
        changed = YES;
    }
    if (changed) {
        [self savePlayed];
    }
}

@end
