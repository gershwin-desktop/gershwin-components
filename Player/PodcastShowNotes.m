/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PodcastShowNotes.h"

@implementation PodcastNoteLink

@synthesize range = _range;
@synthesize URL = _URL;

- (void)dealloc
{
    [_URL release];
    [super dealloc];
}

@end

/// Tags that start a paragraph of their own
static BOOL isBlockTag(NSString *name)
{
    static NSSet *blocks = nil;
    if (blocks == nil) {
        blocks = [[NSSet alloc] initWithObjects:@"p", @"div", @"h1", @"h2", @"h3", @"h4", @"h5", @"h6",
                  @"blockquote", @"ul", @"ol", @"dl", @"table", @"pre", @"section", @"article",
                  @"header", @"footer", @"hr", @"figure", @"address", nil];
    }
    return [blocks containsObject:name];
}

/// Tags whose content is never text to read
static BOOL isHiddenTag(NSString *name)
{
    return [name isEqualToString:@"script"] || [name isEqualToString:@"style"]
        || [name isEqualToString:@"head"] || [name isEqualToString:@"title"]
        || [name isEqualToString:@"iframe"] || [name isEqualToString:@"object"]
        || [name isEqualToString:@"noscript"] || [name isEqualToString:@"template"];
}

static BOOL isSafeLink(NSString *url)
{
    NSString *lower = [url lowercaseString];
    return [lower hasPrefix:@"https://"] || [lower hasPrefix:@"http://"] || [lower hasPrefix:@"mailto:"];
}

static NSString *decodeEntities(NSString *s)
{
    if ([s rangeOfString:@"&"].location == NSNotFound) {
        return s;
    }
    static NSDictionary *named = nil;
    if (named == nil) {
        named = [[NSDictionary alloc] initWithObjectsAndKeys:
                 @"&", @"amp", @"<", @"lt", @">", @"gt", @"\"", @"quot", @"'", @"apos",
                 @"\u00a0", @"nbsp", @"\u00e9", @"eacute", @"\u00e8", @"egrave", @"\u00e0", @"agrave",
                 @"\u00e4", @"auml", @"\u00f6", @"ouml", @"\u00fc", @"uuml", @"\u00c4", @"Auml",
                 @"\u00d6", @"Ouml", @"\u00dc", @"Uuml", @"\u00df", @"szlig", @"\u00e7", @"ccedil",
                 @"\u00f1", @"ntilde", @"\u00a9", @"copy", @"\u00ae", @"reg", @"\u2122", @"trade",
                 @"\u2013", @"ndash", @"\u2014", @"mdash", @"\u2018", @"lsquo", @"\u2019", @"rsquo",
                 @"\u201c", @"ldquo", @"\u201d", @"rdquo", @"\u2026", @"hellip", @"\u2022", @"bull",
                 @"\u00b7", @"middot", @"\u20ac", @"euro", @"\u00a3", @"pound", nil];
    }
    NSMutableString *out = [NSMutableString stringWithCapacity:[s length]];
    NSUInteger length = [s length];
    NSUInteger i = 0;
    while (i < length) {
        unichar c = [s characterAtIndex:i];
        if (c != '&') {
            [out appendFormat:@"%C", c];
            i++;
            continue;
        }
        NSRange semi = [s rangeOfString:@";" options:0 range:NSMakeRange(i + 1, MIN((NSUInteger)10, length - i - 1))];
        NSString *replacement = nil;
        if (semi.location != NSNotFound) {
            NSString *name = [s substringWithRange:NSMakeRange(i + 1, semi.location - i - 1)];
            if ([name hasPrefix:@"#"] && [name length] > 1) {
                unsigned value = 0;
                BOOL hex = [name characterAtIndex:1] == 'x' || [name characterAtIndex:1] == 'X';
                NSScanner *scanner = [NSScanner scannerWithString:[name substringFromIndex:hex ? 2 : 1]];
                BOOL ok = hex ? [scanner scanHexInt:&value] : [scanner scanInt:(int *)&value];
                if (ok && [scanner isAtEnd] && value > 0 && value <= 0x10FFFF
                    && !(value >= 0xD800 && value <= 0xDFFF)) {
                    if (value > 0xFFFF) {
                        unichar pair[2];
                        value -= 0x10000;
                        pair[0] = (unichar)(0xD800 + (value >> 10));
                        pair[1] = (unichar)(0xDC00 + (value & 0x3FF));
                        replacement = [NSString stringWithCharacters:pair length:2];
                    } else {
                        unichar one = (unichar)value;
                        replacement = [NSString stringWithCharacters:&one length:1];
                    }
                }
            } else {
                replacement = [named objectForKey:name];
            }
        }
        if (replacement) {
            [out appendString:replacement];
            i = semi.location + 1;
        } else {
            [out appendString:@"&"];
            i++;
        }
    }
    return out;
}

/// The value of an attribute in the text of a start tag
static NSString *attributeValue(NSString *tag, NSString *attribute)
{
    NSString *lower = [tag lowercaseString];
    NSUInteger length = [lower length];
    NSRange search = NSMakeRange(0, length);
    while (search.length > 0) {
        NSRange r = [lower rangeOfString:attribute options:0 range:search];
        if (r.location == NSNotFound) {
            return nil;
        }
        NSUInteger i = NSMaxRange(r);
        search = NSMakeRange(i, length - i);
        // A whole attribute name, not the end of another one
        unichar before = r.location > 0 ? [lower characterAtIndex:r.location - 1] : ' ';
        if (!(before == ' ' || before == '\t' || before == '\n' || before == '\r')) {
            continue;
        }
        while (i < length && [lower characterAtIndex:i] == ' ') {
            i++;
        }
        if (i >= length || [lower characterAtIndex:i] != '=') {
            continue;
        }
        i++;
        while (i < length && [lower characterAtIndex:i] == ' ') {
            i++;
        }
        if (i >= length) {
            return nil;
        }
        unichar quote = [tag characterAtIndex:i];
        NSUInteger start = i;
        NSUInteger end;
        if (quote == '"' || quote == '\'') {
            start = i + 1;
            end = start;
            while (end < length && [tag characterAtIndex:end] != quote) {
                end++;
            }
        } else {
            end = start;
            while (end < length && [tag characterAtIndex:end] != ' ' && [tag characterAtIndex:end] != '>') {
                end++;
            }
        }
        NSString *value = [tag substringWithRange:NSMakeRange(start, end - start)];
        return [decodeEntities(value) stringByTrimmingCharactersInSet:
                [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }
    return nil;
}

/// Builds the text: spaces folded, breaks asked for only written before
/// the next text, so no notes start or end with empty lines
@interface PodcastNotesWriter : NSObject
{
@public
    NSMutableString *out;
    NSUInteger pendingBreaks;
    BOOL keepNewlines;
}
@end

@implementation PodcastNotesWriter

- (instancetype)init
{
    if ((self = [super init])) {
        out = [[NSMutableString alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [out release];
    [super dealloc];
}

- (void)breakLines:(NSUInteger)count
{
    pendingBreaks = MAX(pendingBreaks, count);
}

- (BOOL)endsInSpace
{
    if ([out length] == 0) {
        return YES;
    }
    unichar last = [out characterAtIndex:[out length] - 1];
    return last == ' ' || last == '\n';
}

- (void)writeBreaks
{
    if (pendingBreaks == 0) {
        return;
    }
    if ([out length] > 0) {
        while ([out hasSuffix:@" "]) {
            [out deleteCharactersInRange:NSMakeRange([out length] - 1, 1)];
        }
        NSUInteger have = 0;
        while (have < [out length] && [out characterAtIndex:[out length] - 1 - have] == '\n') {
            have++;
        }
        for (NSUInteger i = have; i < pendingBreaks; i++) {
            [out appendString:@"\n"];
        }
    }
    pendingBreaks = 0;
}

- (void)writeText:(NSString *)text
{
    NSUInteger length = [text length];
    NSUInteger newlines = 0;
    for (NSUInteger i = 0; i < length; i++) {
        unichar c = [text characterAtIndex:i];
        BOOL space = c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f';
        if (space) {
            if (keepNewlines && c == '\n') {
                newlines++;
                [self breakLines:MIN(newlines, (NSUInteger)2)];
            } else if (pendingBreaks == 0 && ![self endsInSpace]) {
                [out appendString:@" "];
            }
            continue;
        }
        newlines = 0;
        [self writeBreaks];
        [out appendFormat:@"%C", c];
    }
}

/// Text written as is, after any break asked for
- (void)writeWord:(NSString *)word
{
    [self writeBreaks];
    [out appendString:word];
}

@end

@implementation PodcastShowNotes

@synthesize text = _text;
@synthesize links = _links;
@synthesize boldRanges = _boldRanges;
@synthesize italicRanges = _italicRanges;

- (void)dealloc
{
    [_text release];
    [_links release];
    [_boldRanges release];
    [_italicRanges release];
    [super dealloc];
}

+ (instancetype)notesWithHTML:(NSString *)html
{
    PodcastShowNotes *notes = [[[self alloc] init] autorelease];
    PodcastNotesWriter *w = [[PodcastNotesWriter alloc] init];
    NSMutableArray *links = [NSMutableArray array];
    NSString *source = [html stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"] ?: @"";
    NSUInteger length = [source length];
    // Text without a single tag is plain text, whose lines are meant
    NSRange anyTag = [source rangeOfString:@"<[a-zA-Z/!]" options:NSRegularExpressionSearch];
    w->keepNewlines = anyTag.location == NSNotFound;

    NSString *openHref = nil;
    NSUInteger linkStart = 0;
    // Emphasis nests (<b><strong>..</strong></b>): one place per outermost
    NSMutableArray *emphasis[2] = { [NSMutableArray array], [NSMutableArray array] };
    NSUInteger depth[2] = { 0, 0 };
    NSUInteger emphasisStart[2] = { 0, 0 };
    NSUInteger i = 0;
    while (i < length) {
        NSRange lt = [source rangeOfString:@"<" options:0 range:NSMakeRange(i, length - i)];
        NSUInteger textEnd = lt.location == NSNotFound ? length : lt.location;
        if (textEnd > i) {
            [w writeText:decodeEntities([source substringWithRange:NSMakeRange(i, textEnd - i)])];
        }
        if (lt.location == NSNotFound) {
            break;
        }
        i = lt.location;
        if ([source length] > i + 3 && [[source substringWithRange:NSMakeRange(i, 4)] isEqualToString:@"<!--"]) {
            NSRange close = [source rangeOfString:@"-->" options:0 range:NSMakeRange(i + 4, length - i - 4)];
            i = close.location == NSNotFound ? length : NSMaxRange(close);
            continue;
        }
        unichar next = i + 1 < length ? [source characterAtIndex:i + 1] : ' ';
        BOOL letter = (next >= 'a' && next <= 'z') || (next >= 'A' && next <= 'Z');
        if (!letter && next != '/' && next != '!' && next != '?') {
            // A lone "<" is text
            [w writeText:@"<"];
            i++;
            continue;
        }
        NSRange gt = [source rangeOfString:@">" options:0 range:NSMakeRange(i, length - i)];
        if (gt.location == NSNotFound) {
            break;
        }
        NSString *tag = [source substringWithRange:NSMakeRange(i + 1, gt.location - i - 1)];
        i = NSMaxRange(gt);
        BOOL closing = [tag hasPrefix:@"/"];
        NSString *body = closing ? [tag substringFromIndex:1] : tag;
        NSUInteger nameEnd = 0;
        while (nameEnd < [body length]) {
            unichar c = [body characterAtIndex:nameEnd];
            if (c == ' ' || c == '\t' || c == '\n' || c == '/' || c == '\r') {
                break;
            }
            nameEnd++;
        }
        NSString *name = [[body substringToIndex:nameEnd] lowercaseString];
        if (!closing && isHiddenTag(name)) {
            NSString *end = [NSString stringWithFormat:@"</%@", name];
            NSRange close = [source rangeOfString:end options:NSCaseInsensitiveSearch range:NSMakeRange(i, length - i)];
            if (close.location == NSNotFound) {
                break;
            }
            NSRange closeEnd = [source rangeOfString:@">" options:0 range:NSMakeRange(close.location, length - close.location)];
            i = closeEnd.location == NSNotFound ? length : NSMaxRange(closeEnd);
            continue;
        }
        if ([name isEqualToString:@"br"]) {
            [w breakLines:1];
        } else if ([name isEqualToString:@"li"]) {
            if (!closing) {
                [w breakLines:1];
                [w writeWord:@"\u2022 "];
            } else {
                [w breakLines:1];
            }
        } else if ([name isEqualToString:@"tr"] || [name isEqualToString:@"dt"] || [name isEqualToString:@"dd"]) {
            [w breakLines:1];
        } else if (isBlockTag(name)) {
            [w breakLines:2];
        } else if ([name isEqualToString:@"b"] || [name isEqualToString:@"strong"]
                   || [name isEqualToString:@"i"] || [name isEqualToString:@"em"]) {
            int kind = [name isEqualToString:@"b"] || [name isEqualToString:@"strong"] ? 0 : 1;
            if (!closing) {
                if (depth[kind]++ == 0) {
                    [w writeBreaks];
                    emphasisStart[kind] = [w->out length];
                }
            } else if (depth[kind] > 0 && --depth[kind] == 0) {
                NSRange r = NSMakeRange(emphasisStart[kind], [w->out length] - emphasisStart[kind]);
                [emphasis[kind] addObject:[NSValue valueWithRange:r]];
            }
        } else if ([name isEqualToString:@"a"]) {
            if (!closing) {
                NSString *href = attributeValue(body, @"href");
                [openHref release];
                openHref = isSafeLink(href) ? [href copy] : nil;
                [w writeBreaks];
                linkStart = [w->out length];
            } else if (openHref) {
                NSUInteger end = [w->out length];
                if (end <= linkStart) {
                    [w writeWord:openHref];
                    end = [w->out length];
                }
                PodcastNoteLink *link = [[PodcastNoteLink alloc] init];
                [link setRange:NSMakeRange(linkStart, end - linkStart)];
                [link setURL:openHref];
                [links addObject:link];
                [link release];
                [openHref release];
                openHref = nil;
            }
        }
    }
    [openHref release];
    for (int kind = 0; kind < 2; kind++) {
        if (depth[kind] > 0) {
            NSRange r = NSMakeRange(emphasisStart[kind], [w->out length] - emphasisStart[kind]);
            [emphasis[kind] addObject:[NSValue valueWithRange:r]];
        }
    }

    NSMutableString *text = w->out;
    while ([text hasSuffix:@" "] || [text hasSuffix:@"\n"]) {
        [text deleteCharactersInRange:NSMakeRange([text length] - 1, 1)];
    }
    // A written link may have lost the space it ended with
    for (PodcastNoteLink *link in links) {
        NSRange r = [link range];
        if (NSMaxRange(r) > [text length]) {
            r.length = r.location < [text length] ? [text length] - r.location : 0;
        }
        while (r.length > 0 && [text characterAtIndex:NSMaxRange(r) - 1] == ' ') {
            r.length--;
        }
        [link setRange:r];
    }
    for (NSUInteger k = [links count]; k > 0; k--) {
        if ([[links objectAtIndex:k - 1] range].length == 0) {
            [links removeObjectAtIndex:k - 1];
        }
    }

    // Emphasis, like links, ends where its words do
    for (int kind = 0; kind < 2; kind++) {
        NSMutableArray *kept = [NSMutableArray array];
        for (NSValue *v in emphasis[kind]) {
            NSRange r = [v rangeValue];
            if (r.location >= [text length]) {
                continue;
            }
            r.length = MIN(r.length, [text length] - r.location);
            while (r.length > 0 && [[NSCharacterSet whitespaceAndNewlineCharacterSet]
                                       characterIsMember:[text characterAtIndex:NSMaxRange(r) - 1]]) {
                r.length--;
            }
            if (r.length > 0) {
                [kept addObject:[NSValue valueWithRange:r]];
            }
        }
        emphasis[kind] = kept;
    }
    notes->_boldRanges = [emphasis[0] copy];
    notes->_italicRanges = [emphasis[1] copy];

    [self addBareLinksIn:text to:links];
    [links sortUsingComparator:^NSComparisonResult(PodcastNoteLink *a, PodcastNoteLink *b) {
        NSUInteger x = [a range].location;
        NSUInteger y = [b range].location;
        return x < y ? NSOrderedAscending : x > y ? NSOrderedDescending : NSOrderedSame;
    }];
    notes->_text = [text copy];
    notes->_links = [links copy];
    [w release];
    return notes;
}

/// Web addresses written as text, outside the links already known
+ (void)addBareLinksIn:(NSString *)text to:(NSMutableArray *)links
{
    NSUInteger length = [text length];
    NSRange search = NSMakeRange(0, length);
    NSCharacterSet *trailing = [NSCharacterSet characterSetWithCharactersInString:@".,;:!?)]}'\""];
    while (search.length > 0) {
        NSRange http = [text rangeOfString:@"http" options:NSCaseInsensitiveSearch range:search];
        if (http.location == NSNotFound) {
            break;
        }
        NSUInteger end = http.location;
        while (end < length) {
            unichar c = [text characterAtIndex:end];
            if (c == ' ' || c == '\n' || c == '\t' || c == '<' || c == '>' || c == '"' || c == 0xa0) {
                break;
            }
            end++;
        }
        while (end > http.location && [trailing characterIsMember:[text characterAtIndex:end - 1]]) {
            end--;
        }
        NSRange r = NSMakeRange(http.location, end - http.location);
        NSString *url = [text substringWithRange:r];
        BOOL inside = NO;
        for (PodcastNoteLink *link in links) {
            if (NSIntersectionRange([link range], r).length > 0) {
                inside = YES;
                break;
            }
        }
        BOOL wordStart = r.location == 0 || ![[NSCharacterSet alphanumericCharacterSet]
                                               characterIsMember:[text characterAtIndex:r.location - 1]];
        if (!inside && wordStart && isSafeLink(url) && [url length] > 8) {
            PodcastNoteLink *link = [[PodcastNoteLink alloc] init];
            [link setRange:r];
            [link setURL:url];
            [links addObject:link];
            [link release];
        }
        NSUInteger next = MAX(NSMaxRange(r), http.location + 4);
        search = NSMakeRange(next, length - next);
    }
}

@end
