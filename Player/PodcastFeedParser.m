/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PodcastFeedParser.h"
#import "PlayerAsync.h"
#import "PodcastEpisode.h"
#import "PodcastChapter.h"
#import "PodcastHTTP.h"

@interface PodcastFeedParser ()
{
@private
    NSMutableArray *_episodes;
    PodcastEpisode *_currentEpisode;
    NSMutableString *_currentText;
    NSString *_currentElement;
    BOOL _inItem;
    NSMutableArray *_currentChapters;   // Podlove Simple Chapters for _currentEpisode
    NSInteger _notesRank;               // how rich _currentEpisode's notes are
    NSString *_rootElement;
    BOOL _inChannelImage;
    PodcastFeed *_feed;                 // the channel's own details
    NSString *_imageElementURL;         // <image><url>, if no itunes:image
    BOOL _wellFormed;                   // the XML parsed to its end
}
@end

@implementation PodcastFeed

@synthesize title = _title;
@synthesize author = _author;
@synthesize imageURL = _imageURL;
@synthesize summary = _summary;
@synthesize link = _link;
@synthesize episodes = _episodes;

- (void)dealloc
{
    [_title release];
    [_author release];
    [_imageURL release];
    [_summary release];
    [_link release];
    [_episodes release];
    [super dealloc];
}

@end

@implementation PodcastFeedFetch

@synthesize outcome = _outcome;
@synthesize feed = _feed;
@synthesize etag = _etag;
@synthesize lastModified = _lastModified;
@synthesize errorText = _errorText;

- (void)dealloc
{
    [_feed release];
    [_etag release];
    [_lastModified release];
    [_errorText release];
    [super dealloc];
}

@end

NSString *PodcastFeedAddress(NSString *typed)
{
    NSString *s = [typed stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([s length] == 0) {
        return nil;
    }
    // Subscribe links on web pages name the feed with schemes of their own
    NSString *lower = [s lowercaseString];
    NSArray *prefixes = [NSArray arrayWithObjects:@"feed:", @"itpc:", @"pcast:", @"podcast:", nil];
    for (NSString *prefix in prefixes) {
        if ([lower hasPrefix:prefix]) {
            NSString *rest = [s substringFromIndex:[prefix length]];
            NSString *restLower = [rest lowercaseString];
            if ([restLower hasPrefix:@"http://"] || [restLower hasPrefix:@"https://"]) {
                s = rest;
            } else if ([rest hasPrefix:@"//"]) {
                s = [@"http:" stringByAppendingString:rest];
            } else {
                s = [@"http://" stringByAppendingString:rest];
            }
            lower = [s lowercaseString];
            break;
        }
    }
    if ([s rangeOfString:@"://"].location == NSNotFound) {
        s = [@"https://" stringByAppendingString:s];
        lower = [s lowercaseString];
    }
    NSURL *url = [NSURL URLWithString:s];
    if (url == nil || [s rangeOfString:@" "].location != NSNotFound) {
        return nil;
    }
    if ([lower hasPrefix:@"file:"]) {
        return [[url path] length] > 0 ? s : nil;
    }
    if (![lower hasPrefix:@"http://"] && ![lower hasPrefix:@"https://"]) {
        return nil;
    }
    return [[url host] length] > 0 ? s : nil;
}

@implementation PodcastFeedParser

+ (void)fetchEpisodesForFeedURL:(NSString *)feedURL
                      completion:(void(^)(NSArray *episodes, NSError *error))completion
{
    NSURL *url = [NSURL URLWithString:feedURL ?: @""];
    if (!url) {
        if (completion) completion(nil, nil);
        return;
    }

    __block void(^savedCompletion)(NSArray *, NSError *) = [completion copy];

    PlayerRunInBackground(^{
        @autoreleasepool {
            NSURLRequest *request = [NSURLRequest requestWithURL:url
                                                     cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                 timeoutInterval:20.0];
            NSError *connectionError = nil;
            NSURLResponse *response = nil;
            NSData *data = PodcastHTTPGet(request, &response, &connectionError);

            NSArray *episodes = nil;
            if (data && !connectionError) {
                episodes = [[[PodcastFeedParser feedWithData:data baseURL:[response URL] ?: url] episodes] retain];
            }

            PlayerRunOnMainThread(^{
                @autoreleasepool {
                    if (savedCompletion) {
                        savedCompletion(episodes ?: @[], episodes ? nil : (connectionError ?: [NSError errorWithDomain:PodcastErrorDomain code:1
                            userInfo:[NSDictionary dictionaryWithObject:NSLocalizedString(@"This is not a podcast feed.", @"")
                                                                 forKey:NSLocalizedDescriptionKey]]));
                        [savedCompletion release];
                        savedCompletion = nil;
                    }
                    [episodes release];
                }
            });
        }
    });
}

+ (PodcastFeed *)feedWithData:(NSData *)data
{
    return [self feedWithData:data baseURL:nil];
}

/// ADDRESS made whole against BASE: feeds write enclosures and pictures
/// as "../media/1.mp3" or "/art.png" at times
static NSString *wholeAddress(NSString *address, NSURL *base)
{
    if ([address length] == 0 || base == nil) {
        return address;
    }
    NSURL *url = [NSURL URLWithString:address];
    if (url != nil && [[url scheme] length] > 0) {
        return address;
    }
    NSURL *resolved = [NSURL URLWithString:address relativeToURL:base];
    // The base library leaves the "../" in an address it resolves
    NSString *whole = [[[resolved absoluteURL] standardizedURL] absoluteString];
    return [whole length] > 0 ? whole : address;
}

+ (PodcastFeed *)feedWithData:(NSData *)data baseURL:(NSURL *)base
{
    return [self feedWithData:data baseURL:base damaged:NULL];
}

/// DAMAGED says whether data that is no feed was a feed broken off or
/// written wrong, rather than something else (a web page)
+ (PodcastFeed *)feedWithData:(NSData *)data baseURL:(NSURL *)base damaged:(BOOL *)damaged
{
    if (damaged) {
        *damaged = NO;
    }
    if ([data length] == 0) {
        return nil;
    }
    PodcastFeedParser *parser = [[PodcastFeedParser alloc] init];
    NSArray *episodes = [parser parseFeedData:data];
    PodcastFeed *feed = nil;
    NSString *root = parser->_rootElement;
    BOOL feedLike = [root isEqualToString:@"rss"] || [root hasSuffix:@"RDF"];
    // A feed cut off or written wrong would be taken in with what it had
    // up to there, as a show of no or of too few episodes
    if (feedLike && !parser->_wellFormed) {
        if (damaged) {
            *damaged = YES;
        }
        feedLike = NO;
    }
    // A web page or an error page parses as XML at times; only RSS is a feed
    if (feedLike) {
        feed = [[parser->_feed retain] autorelease];
        if ([feed imageURL] == nil) {
            [feed setImageURL:parser->_imageElementURL];
        }
        [feed setImageURL:wholeAddress([feed imageURL], base)];
        [feed setLink:wholeAddress([feed link], base)];
        for (PodcastEpisode *e in episodes) {
            [e setStreamURL:wholeAddress([e streamURL], base)];
            [e setChaptersURL:wholeAddress([e chaptersURL], base)];
            [e setLink:wholeAddress([e link], base)];
        }
        [feed setEpisodes:episodes];
    }
    [parser release];
    return feed;
}

+ (NSURLRequest *)requestForFeedURL:(NSString *)feedURL etag:(NSString *)etag
                       lastModified:(NSString *)lastModified
{
    NSURL *url = [NSURL URLWithString:feedURL ?: @""];
    if (url == nil) {
        return nil;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
                                                           cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                       timeoutInterval:30.0];
    if ([etag length] > 0) {
        [request setValue:etag forHTTPHeaderField:@"If-None-Match"];
    }
    if ([lastModified length] > 0) {
        [request setValue:lastModified forHTTPHeaderField:@"If-Modified-Since"];
    }
    return request;
}

static NSString *headerNamed(NSDictionary *headers, NSString *name)
{
    // Servers do not agree on the case of header names
    for (NSString *key in headers) {
        if ([key caseInsensitiveCompare:name] == NSOrderedSame) {
            id value = [headers objectForKey:key];
            return [value isKindOfClass:[NSString class]] && [value length] > 0 ? value : nil;
        }
    }
    return nil;
}

+ (PodcastFeedFetch *)fetchResultWithData:(NSData *)data response:(NSURLResponse *)response
                                    error:(NSError *)error
{
    PodcastFeedFetch *result = [[[PodcastFeedFetch alloc] init] autorelease];
    NSInteger status = 0;
    if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
        NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
        status = [http statusCode];
        [result setEtag:headerNamed([http allHeaderFields], @"ETag")];
        [result setLastModified:headerNamed([http allHeaderFields], @"Last-Modified")];
    }
    if (status == 304) {
        [result setOutcome:PodcastFetchUnchanged];
        return result;
    }
    if (status >= 400) {
        [result setOutcome:PodcastFetchFailed];
        [result setErrorText:[NSString stringWithFormat:NSLocalizedString(@"The server answered with error %ld.", @""),
                                                        (long)status]];
        return result;
    }
    if ([data length] == 0) {
        [result setOutcome:PodcastFetchFailed];
        [result setErrorText:error ? PodcastNetworkErrorText(error) : NSLocalizedString(@"The feed could not be read.", @"")];
        return result;
    }
    BOOL damaged = NO;
    PodcastFeed *feed = [self feedWithData:data baseURL:[response URL] damaged:&damaged];
    if (feed == nil) {
        [result setOutcome:PodcastFetchFailed];
        [result setErrorText:damaged ? NSLocalizedString(@"The feed is damaged and cannot be read.", @"")
                                     : NSLocalizedString(@"This is not a podcast feed.", @"")];
        return result;
    }
    [result setOutcome:PodcastFetchRead];
    [result setFeed:feed];
    return result;
}

+ (void)fetchFeedURL:(NSString *)feedURL etag:(NSString *)etag lastModified:(NSString *)lastModified
          completion:(void(^)(PodcastFeedFetch *result))completion
{
    NSURLRequest *request = [[self requestForFeedURL:feedURL etag:etag lastModified:lastModified] retain];
    __block void(^savedCompletion)(PodcastFeedFetch *) = [completion copy];
    PlayerRunInBackground(^{
        @autoreleasepool {
            PodcastFeedFetch *result = nil;
            if (request == nil) {
                result = [[PodcastFeedFetch alloc] init];
                [result setErrorText:NSLocalizedString(@"This is not a podcast feed.", @"")];
            } else {
                NSURLResponse *response = nil;
                NSError *error = nil;
                NSData *data = PodcastHTTPGet(request, &response, &error);
                result = [[PodcastFeedParser fetchResultWithData:data response:response error:error] retain];
            }
            [request release];
            PlayerRunOnMainThread(^{
                if (savedCompletion) {
                    savedCompletion(result);
                    [savedCompletion release];
                    savedCompletion = nil;
                }
                [result release];
            });
        }
    });
}

- (void)dealloc
{
    [_rootElement release];
    [_feed release];
    [_imageElementURL release];
    [_episodes release];
    [_currentEpisode release];
    [_currentText release];
    [_currentElement release];
    [_currentChapters release];
    [super dealloc];
}

- (NSArray *)parseFeedData:(NSData *)data
{
    [_episodes release];
    _episodes = [[NSMutableArray alloc] init];
    [_feed release];
    _feed = [[PodcastFeed alloc] init];
    NSXMLParser *parser = [[NSXMLParser alloc] initWithData:data];
    [parser setDelegate:self];
    _wellFormed = [parser parse];
    [parser release];
    return [[_episodes copy] autorelease];
}

#pragma mark - NSXMLParserDelegate

- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)elementName
  namespaceURI:(NSString *)namespaceURI qualifiedName:(NSString *)qualifiedName
     attributes:(NSDictionary *)attributeDict
{
    if (_rootElement == nil) {
        _rootElement = [elementName copy];
    }
    if ([elementName isEqualToString:@"item"]) {
        _inItem = YES;
        _notesRank = 0;
        [_currentText release];
        _currentText = nil;
        [_currentEpisode release];
        _currentEpisode = [[PodcastEpisode alloc] init];
        [_currentChapters release];
        _currentChapters = [[NSMutableArray alloc] init];
        return;
    }
    if (!_inItem) {
        // The channel's own details, outside every item
        if ([elementName isEqualToString:@"itunes:image"]) {
            NSString *href = [attributeDict objectForKey:@"href"];
            if ([_feed imageURL] == nil && [href length] > 0) {
                [_feed setImageURL:href];
            }
            return;
        }
        if ([elementName isEqualToString:@"image"]) {
            _inChannelImage = YES;
        }
        [_currentElement release];
        _currentElement = [elementName copy];
        [_currentText release];
        _currentText = [[NSMutableString alloc] init];
        return;
    }
    if ([elementName isEqualToString:@"enclosure"]) {
        [_currentEpisode setStreamURL:[attributeDict objectForKey:@"url"]];
        [_currentEpisode setMimeType:[attributeDict objectForKey:@"type"]];
        [_currentEpisode setEnclosureLength:[[attributeDict objectForKey:@"length"] longLongValue]];
        return;
    }
    // Podlove Simple Chapters: inline, one self-closing element per chapter
    if ([elementName isEqualToString:@"psc:chapter"]) {
        NSTimeInterval start = [PodcastChapter
            secondsFromPSCTimeString:[attributeDict objectForKey:@"start"]];
        NSString *title = [attributeDict objectForKey:@"title"] ?: @"";
        PodcastChapter *chapter = [[PodcastChapter alloc] initWithTitle:title startTime:start];
        [_currentChapters addObject:chapter];
        [chapter release];
        return;
    }
    // Podcast Namespace: a URL to a separate chapters JSON file, fetched
    // lazily (only when the feed has no inline psc:chapters) when the
    // episode is actually played
    if ([elementName isEqualToString:@"podcast:chapters"]) {
        [_currentEpisode setChaptersURL:[attributeDict objectForKey:@"url"]];
        return;
    }
    [_currentElement release];
    _currentElement = [elementName copy];
    [_currentText release];
    _currentText = [[NSMutableString alloc] init];
}

- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)string
{
    if (_currentText) {
        [_currentText appendString:string];
    }
}

// Feeds commonly wrap <description>/<itunes:summary> in <![CDATA[...]]> -
// NSXMLParser delivers that through this callback instead of
// -foundCharacters:, as raw bytes, not through -foundCharacters: at all.
- (void)parser:(NSXMLParser *)parser foundCDATA:(NSData *)CDATABlock
{
    if (!_currentText) {
        return;
    }
    NSString *text = [[NSString alloc] initWithData:CDATABlock encoding:NSUTF8StringEncoding];
    if (text) {
        [_currentText appendString:text];
        [text release];
    }
}

- (void)parser:(NSXMLParser *)parser didEndElement:(NSString *)elementName
  namespaceURI:(NSString *)namespaceURI qualifiedName:(NSString *)qualifiedName
{
    if ([elementName isEqualToString:@"item"]) {
        if ([_currentChapters count] > 0) {
            // Chapters must stay in time order regardless of how the feed
            // wrote them
            [_currentChapters sortUsingComparator:^NSComparisonResult(PodcastChapter *a, PodcastChapter *b) {
                if ([a startTime] < [b startTime]) return NSOrderedAscending;
                if ([a startTime] > [b startTime]) return NSOrderedDescending;
                return NSOrderedSame;
            }];
            [_currentEpisode setChapters:_currentChapters];
        }
        [_currentChapters release];
        _currentChapters = nil;
        if ([_currentEpisode notesHTML] == nil) {
            [_currentEpisode setNotesHTML:[_currentEpisode summary]];
        }
        if ([_currentEpisode streamURL] != nil) {
            [_episodes addObject:_currentEpisode];
        }
        [_currentEpisode release];
        _currentEpisode = nil;
        _inItem = NO;
        return;
    }
    if (!_inItem) {
        [self endChannelElement:elementName];
        return;
    }
    if (_currentText == nil) {
        return;
    }

    NSString *text = [_currentText stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];

    if ([elementName isEqualToString:@"title"]) {
        [_currentEpisode setTitle:text];
    } else if ([elementName isEqualToString:@"pubDate"]) {
        [_currentEpisode setPubDateString:text];
        [_currentEpisode setPubDate:[self dateFromRFC2822String:text]];
    } else if ([elementName isEqualToString:@"guid"]) {
        [_currentEpisode setGuid:text];
    } else if ([elementName isEqualToString:@"itunes:duration"]) {
        [_currentEpisode setDurationString:text];
    } else if ([elementName isEqualToString:@"itunes:summary"]) {
        [_currentEpisode setSummary:text];
        [self noteNotes:text rank:1];
    } else if ([elementName isEqualToString:@"description"]) {
        if ([[_currentEpisode summary] length] == 0) {
            [_currentEpisode setSummary:text];
        }
        [self noteNotes:text rank:2];
    } else if ([elementName isEqualToString:@"content:encoded"]) {
        [self noteNotes:text rank:3];
    } else if ([elementName isEqualToString:@"link"] && [text length] > 0) {
        [_currentEpisode setLink:text];
    }

    [_currentElement release];
    _currentElement = nil;
    [_currentText release];
    _currentText = nil;
}

// Feeds write the same notes up to three times, plain and rich; the
// richest wins whatever order they come in
- (void)noteNotes:(NSString *)text rank:(NSInteger)rank
{
    if ([text length] > 0 && rank > _notesRank) {
        _notesRank = rank;
        [_currentEpisode setNotesHTML:text];
    }
}

- (void)endChannelElement:(NSString *)elementName
{
    if ([elementName isEqualToString:@"image"]) {
        _inChannelImage = NO;
    }
    if (_currentText == nil) {
        return;
    }
    NSString *text = [_currentText stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([text length] > 0) {
        if (_inChannelImage) {
            // The image's own title and link are not the show's
            if ([elementName isEqualToString:@"url"] && _imageElementURL == nil) {
                _imageElementURL = [text copy];
            }
        } else if ([elementName isEqualToString:@"title"] && [_feed title] == nil) {
            [_feed setTitle:text];
        } else if (([elementName isEqualToString:@"itunes:author"]
                    || ([elementName isEqualToString:@"author"] && [_feed author] == nil))) {
            [_feed setAuthor:text];
        } else if ([elementName isEqualToString:@"description"]
                   || ([elementName isEqualToString:@"itunes:summary"] && [_feed summary] == nil)) {
            [_feed setSummary:text];
        } else if ([elementName isEqualToString:@"link"] && [_feed link] == nil) {
            [_feed setLink:text];
        }
    }
    [_currentElement release];
    _currentElement = nil;
    [_currentText release];
    _currentText = nil;
}

// Feeds write pubDate as RFC 2822 ("Tue, 01 Oct 2024 12:00:00 +0000" or
// "... GMT"); try the numeric-offset form first, then the zone-name form.
- (NSDate *)dateFromRFC2822String:(NSString *)string
{
    if ([string length] == 0) {
        return nil;
    }
    // Shared by every feed being read, and feeds are read on several
    // threads at once: a date formatter is not safe to use from two
    // threads, so one is used at a time
    static NSDateFormatter *numericOffsetFormatter = nil;
    static NSDateFormatter *zoneNameFormatter = nil;
    NSDate *date = nil;
    @synchronized([PodcastFeedParser class]) {
        if (!numericOffsetFormatter) {
            numericOffsetFormatter = [[NSDateFormatter alloc] init];
            [numericOffsetFormatter setLocale:[[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"] autorelease]];
            [numericOffsetFormatter setDateFormat:@"EEE, dd MMM yyyy HH:mm:ss ZZZ"];

            zoneNameFormatter = [[NSDateFormatter alloc] init];
            [zoneNameFormatter setLocale:[[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"] autorelease]];
            [zoneNameFormatter setDateFormat:@"EEE, dd MMM yyyy HH:mm:ss zzz"];
        }
        date = [numericOffsetFormatter dateFromString:string];
        if (!date) {
            date = [zoneNameFormatter dateFromString:string];
        }
        // Kept beyond the lock by whoever asked
        [[date retain] autorelease];
    }
    return date;
}

@end
