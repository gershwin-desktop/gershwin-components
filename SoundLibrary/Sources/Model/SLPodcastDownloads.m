/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLPodcastDownloads.h"
#import "SLOrganizer.h"

@implementation SLPodcastDownloads
{
    NSString *_path;
    NSMutableDictionary *_files;
    NSMutableDictionary *_seen;
}

- (instancetype)initWithFile:(NSString *)path folder:(NSString *)folder
{
    if ((self = [super init])) {
        _path = [path copy];
        _folder = [folder copy];
        NSData *data = [NSData dataWithContentsOfFile:path];
        id plist = data ? [NSPropertyListSerialization propertyListWithData:data options:0
                                                                     format:NULL error:NULL] : nil;
        if (![plist isKindOfClass:[NSDictionary class]]) {
            plist = nil;
        }
        _files = [NSMutableDictionary dictionary];
        _seen = [NSMutableDictionary dictionary];
        NSDictionary *files = plist[@"Files"];
        if ([files isKindOfClass:[NSDictionary class]]) {
            [_files addEntriesFromDictionary:files];
        }
        NSDictionary *seen = plist[@"Seen"];
        if ([seen isKindOfClass:[NSDictionary class]]) {
            for (NSString *feed in seen) {
                if ([seen[feed] isKindOfClass:[NSArray class]]) {
                    _seen[feed] = [NSMutableSet setWithArray:seen[feed]];
                }
            }
        }
    }
    return self;
}

- (NSString *)fileOfEpisode:(NSString *)episodeID
{
    NSString *path = episodeID ? _files[episodeID] : nil;
    return path && [[NSFileManager defaultManager] fileExistsAtPath:path] ? path : nil;
}

- (void)setFile:(NSString *)path ofEpisode:(NSString *)episodeID
{
    if (episodeID && path) {
        _files[episodeID] = path;
    }
}

- (void)forgetEpisode:(NSString *)episodeID
{
    if (episodeID) {
        [_files removeObjectForKey:episodeID];
    }
}

- (NSDictionary *)files
{
    return [_files copy];
}

- (NSArray *)noteEpisodes:(NSArray *)episodeIDs ofFeed:(NSString *)feedURL limit:(NSUInteger)limit
{
    if (feedURL == nil || [episodeIDs count] == 0) {
        return @[];
    }
    NSMutableSet *seen = _seen[feedURL];
    NSMutableArray *fetch = [NSMutableArray array];
    if (seen == nil) {
        // A podcast just subscribed to: its latest episode, not its archive
        [fetch addObject:episodeIDs[0]];
        _seen[feedURL] = [NSMutableSet setWithArray:episodeIDs];
    } else {
        for (NSString *e in episodeIDs) {
            if (![seen containsObject:e] && [fetch count] < limit) {
                [fetch addObject:e];
            }
        }
        [seen addObjectsFromArray:episodeIDs];
    }
    return [fetch subarrayWithRange:NSMakeRange(0, MIN([fetch count], limit))];
}

- (NSString *)pathForEpisodeTitled:(NSString *)title show:(NSString *)show
                               URL:(NSString *)url mimeType:(NSString *)mimeType
{
    NSString *ext = [[[[NSURL URLWithString:url ?: @""] path] pathExtension] lowercaseString];
    if ([ext length] == 0 || [ext length] > 5) {
        NSDictionary *byType = @{@"audio/mpeg": @"mp3", @"audio/mp3": @"mp3", @"audio/mp4": @"m4a",
                                 @"audio/x-m4a": @"m4a", @"audio/aac": @"aac", @"audio/ogg": @"ogg",
                                 @"audio/opus": @"opus", @"audio/flac": @"flac", @"audio/wav": @"wav",
                                 @"audio/x-wav": @"wav", @"video/mp4": @"mp4"};
        ext = byType[[mimeType lowercaseString] ?: @""] ?: @"mp3";
    }
    NSString *dir = [_folder stringByAppendingPathComponent:SLSafeFileName(show, @"Podcast")];
    NSString *name = [SLSafeFileName(title, @"Episode") stringByAppendingPathExtension:ext];
    NSSet *taken = [NSSet setWithArray:[_files allValues]];
    return SLUniquePath([dir stringByAppendingPathComponent:name], ^BOOL(NSString *p) {
        return [taken containsObject:p] || [[NSFileManager defaultManager] fileExistsAtPath:p];
    });
}

- (BOOL)save
{
    NSMutableDictionary *seen = [NSMutableDictionary dictionary];
    for (NSString *feed in _seen) {
        seen[feed] = [[_seen[feed] allObjects] sortedArrayUsingSelector:@selector(compare:)];
    }
    NSDictionary *plist = @{@"Files": _files, @"Seen": seen};
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:plist
                                                              format:NSPropertyListBinaryFormat_v1_0
                                                             options:0 error:NULL];
    return data && [data writeToFile:_path atomically:YES];
}

@end

/// Collects the text of the first title outside any item
@interface SLFeedTitleReader : NSObject <NSXMLParserDelegate>
@property (nonatomic, strong) NSMutableString *text;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, assign) NSInteger itemDepth;
@end

@implementation SLFeedTitleReader

- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)name namespaceURI:(NSString *)uri
 qualifiedName:(NSString *)qName attributes:(NSDictionary *)attributes
{
    if ([name isEqual:@"item"] || [name isEqual:@"entry"] || [name isEqual:@"image"]) {
        _itemDepth++;
    } else if ([name isEqual:@"title"] && _itemDepth == 0 && _title == nil) {
        _text = [NSMutableString string];
    }
}

- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)string
{
    [_text appendString:string];
}

- (void)parser:(NSXMLParser *)parser foundCDATA:(NSData *)block
{
    NSString *string = [[NSString alloc] initWithData:block encoding:NSUTF8StringEncoding];
    if (string) {
        [_text appendString:string];
    }
}

- (void)parser:(NSXMLParser *)parser didEndElement:(NSString *)name namespaceURI:(NSString *)uri
 qualifiedName:(NSString *)qName
{
    if ([name isEqual:@"item"] || [name isEqual:@"entry"] || [name isEqual:@"image"]) {
        _itemDepth--;
    } else if ([name isEqual:@"title"] && _text) {
        NSString *title = [_text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        _text = nil;
        if ([title length] > 0) {
            _title = title;
            [parser abortParsing];
        }
    }
}

@end

NSString *SLFeedTitle(NSData *feed)
{
    if ([feed length] == 0) {
        return nil;
    }
    NSXMLParser *parser = [[NSXMLParser alloc] initWithData:feed];
    SLFeedTitleReader *reader = [[SLFeedTitleReader alloc] init];
    [parser setDelegate:reader];
    [parser parse];
    return reader.title;
}

/// Finds the channel's picture outside any item: an itunes:image's href
/// wins over the url inside an image element
@interface SLFeedImageReader : NSObject <NSXMLParserDelegate>
@property (nonatomic, strong) NSMutableString *text;
@property (nonatomic, copy) NSString *href;
@property (nonatomic, copy) NSString *url;
@property (nonatomic, assign) NSInteger itemDepth;
@property (nonatomic, assign) BOOL inImage;
@end

@implementation SLFeedImageReader

- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)name namespaceURI:(NSString *)uri
 qualifiedName:(NSString *)qName attributes:(NSDictionary *)attributes
{
    if ([name isEqual:@"item"] || [name isEqual:@"entry"]) {
        _itemDepth++;
    } else if (_itemDepth > 0) {
        return;
    } else if ([name isEqual:@"itunes:image"] || [qName isEqual:@"itunes:image"]
               || ([name isEqual:@"image"] && attributes[@"href"])) {
        if (_href == nil && [attributes[@"href"] length] > 0) {
            _href = attributes[@"href"];
            [parser abortParsing];
        }
    } else if ([name isEqual:@"image"]) {
        _inImage = YES;
    } else if (_inImage && [name isEqual:@"url"] && _url == nil) {
        _text = [NSMutableString string];
    }
}

- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)string
{
    [_text appendString:string];
}

- (void)parser:(NSXMLParser *)parser didEndElement:(NSString *)name namespaceURI:(NSString *)uri
 qualifiedName:(NSString *)qName
{
    if ([name isEqual:@"item"] || [name isEqual:@"entry"]) {
        _itemDepth--;
    } else if ([name isEqual:@"image"]) {
        _inImage = NO;
    } else if ([name isEqual:@"url"] && _text) {
        NSString *url = [_text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        _text = nil;
        if ([url length] > 0) {
            _url = url;
        }
    }
}

@end

NSString *SLFeedImageURL(NSData *feed)
{
    if ([feed length] == 0) {
        return nil;
    }
    NSXMLParser *parser = [[NSXMLParser alloc] initWithData:feed];
    SLFeedImageReader *reader = [[SLFeedImageReader alloc] init];
    [parser setDelegate:reader];
    [parser parse];
    return reader.href ?: reader.url;
}

NSString *SLPodcastArtworkFileName(NSString *feedURL)
{
    // FNV-1a over the address: short, stable and safe as a file name
    const char *bytes = [feedURL ?: @"" UTF8String];
    unsigned long long hash = 1469598103934665603ULL;
    for (; *bytes; bytes++) {
        hash ^= (unsigned char)*bytes;
        hash *= 1099511628211ULL;
    }
    return [NSString stringWithFormat:@"%016llx.image", hash];
}

NSUInteger SLUnplayedCount(NSArray *episodeIDs, BOOL (^played)(NSString *episodeID))
{
    NSUInteger count = 0;
    for (NSString *e in episodeIDs) {
        if (!played(e)) {
            count++;
        }
    }
    return count;
}
