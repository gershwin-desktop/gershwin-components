/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PodcastOPML.h"
#import "Podcast.h"
#import "PodcastFeedParser.h"

@interface PodcastOPMLReader : NSObject <NSXMLParserDelegate>
{
@public
    BOOL isOPML;
    BOOL sawRoot;
    NSMutableArray *shows;
    NSMutableSet *feeds;
}
@end

@implementation PodcastOPMLReader

- (instancetype)init
{
    if ((self = [super init])) {
        shows = [[NSMutableArray alloc] init];
        feeds = [[NSMutableSet alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [shows release];
    [feeds release];
    [super dealloc];
}

/// Attribute names differ in case between programs
static NSString *attribute(NSDictionary *attributes, NSString *name)
{
    for (NSString *key in attributes) {
        if ([key caseInsensitiveCompare:name] == NSOrderedSame) {
            NSString *value = [[attributes objectForKey:key] stringByTrimmingCharactersInSet:
                               [NSCharacterSet whitespaceAndNewlineCharacterSet]];
            return [value length] > 0 ? value : nil;
        }
    }
    return nil;
}

- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)element namespaceURI:(NSString *)ns
 qualifiedName:(NSString *)qName attributes:(NSDictionary *)attributes
{
    if (!sawRoot) {
        sawRoot = YES;
        isOPML = [[element lowercaseString] isEqualToString:@"opml"];
        if (!isOPML) {
            [parser abortParsing];
        }
        return;
    }
    if (![[element lowercaseString] isEqualToString:@"outline"]) {
        return;
    }
    // Only addresses a feed can be read from, written as a subscription is
    NSString *feed = PodcastFeedAddress(attribute(attributes, @"xmlUrl"));
    if (feed == nil || [feeds containsObject:feed]) {
        return;
    }
    [feeds addObject:feed];
    NSString *name = attribute(attributes, @"text") ?: attribute(attributes, @"title") ?: feed;
    Podcast *show = [[Podcast alloc] init];
    [show setName:name];
    [show setFeedURL:feed];
    [shows addObject:show];
    [show release];
}

@end

@implementation PodcastOPML

+ (NSArray *)podcastsInData:(NSData *)data
{
    if ([data length] == 0) {
        return nil;
    }
    NSXMLParser *parser = [[NSXMLParser alloc] initWithData:data];
    PodcastOPMLReader *reader = [[PodcastOPMLReader alloc] init];
    [parser setDelegate:reader];
    // A file cut off would give the outlines up to where it breaks, named
    // by whatever half an outline said
    BOOL whole = [parser parse];
    NSArray *result = reader->isOPML && whole ? [[reader->shows copy] autorelease] : nil;
    [parser release];
    [reader release];
    return result;
}

static NSString *escaped(NSString *s)
{
    NSMutableString *out = [NSMutableString stringWithString:s ?: @""];
    [out replaceOccurrencesOfString:@"&" withString:@"&amp;" options:0 range:NSMakeRange(0, [out length])];
    [out replaceOccurrencesOfString:@"<" withString:@"&lt;" options:0 range:NSMakeRange(0, [out length])];
    [out replaceOccurrencesOfString:@">" withString:@"&gt;" options:0 range:NSMakeRange(0, [out length])];
    [out replaceOccurrencesOfString:@"\"" withString:@"&quot;" options:0 range:NSMakeRange(0, [out length])];
    // Line breaks in an attribute would be read back as spaces
    [out replaceOccurrencesOfString:@"\n" withString:@"&#10;" options:0 range:NSMakeRange(0, [out length])];
    return out;
}

+ (NSData *)dataWithPodcasts:(NSArray *)podcasts title:(NSString *)title
{
    NSMutableString *xml = [NSMutableString string];
    [xml appendString:@"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<opml version=\"2.0\">\n"];
    [xml appendFormat:@"  <head>\n    <title>%@</title>\n  </head>\n  <body>\n", escaped(title)];
    for (Podcast *show in podcasts) {
        if ([[show feedURL] length] == 0) {
            continue;
        }
        NSString *name = [[show name] length] > 0 ? [show name] : [show feedURL];
        [xml appendFormat:@"    <outline type=\"rss\" text=\"%@\" title=\"%@\" xmlUrl=\"%@\"/>\n",
         escaped(name), escaped(name), escaped([show feedURL])];
    }
    [xml appendString:@"  </body>\n</opml>\n"];
    return [xml dataUsingEncoding:NSUTF8StringEncoding];
}

@end
