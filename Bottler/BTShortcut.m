/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTShortcut.h"

#include <stdint.h>
#include <string.h>

/* Shortcuts come out of installers, so every place read is checked first. */
typedef struct {
    const uint8_t *bytes;
    NSUInteger length;
} BTBytes;

static BOOL inside(BTBytes data, NSUInteger place, NSUInteger size)
{
    return place <= data.length && size <= data.length - place;
}

static uint32_t number(BTBytes data, NSUInteger place, int size)
{
    uint32_t value = 0;
    if (inside(data, place, (NSUInteger)size)) {
        for (int i = size - 1; i >= 0; i--) {
            value = value << 8 | data.bytes[place + (NSUInteger)i];
        }
    }
    return value;
}

static NSString *narrowText(const uint8_t *bytes, NSUInteger length)
{
    return [[[NSString alloc] initWithBytes:bytes length:length
                                   encoding:NSWindowsCP1252StringEncoding] autorelease];
}

static NSString *wideText(const uint8_t *bytes, NSUInteger units)
{
    return [[[NSString alloc] initWithBytes:bytes length:units * 2
                                   encoding:NSUTF16LittleEndianStringEncoding] autorelease];
}

/* Text that ends with a zero, or nil when none comes before the limit. */
static NSString *endedText(BTBytes data, NSUInteger place, NSUInteger limit, BOOL wide)
{
    limit = MIN(limit, data.length);
    NSUInteger step = wide ? 2 : 1;
    for (NSUInteger at = place; at < limit && limit - at >= step; at += step) {
        if (number(data, at, (int)step) == 0) {
            NSUInteger length = (at - place) / step;
            return wide ? wideText(data.bytes + place, length) : narrowText(data.bytes + place, length);
        }
    }
    return nil;
}

static NSString *present(NSString *text)
{
    /* Wine counts the zero at the end as part of the text. */
    NSMutableCharacterSet *empty = [[[NSCharacterSet whitespaceCharacterSet] mutableCopy] autorelease];
    [empty addCharactersInRange:NSMakeRange(0, 1)];
    text = [text stringByTrimmingCharactersInSet:empty];
    return [text length] > 0 ? text : nil;
}

@implementation BTShortcut

@synthesize target = _target;
@synthesize arguments = _arguments;
@synthesize workingFolder = _workingFolder;
@synthesize iconPath = _iconPath;
@synthesize iconIndex = _iconIndex;

- (void)dealloc
{
    [_target release];
    [_arguments release];
    [_workingFolder release];
    [_iconPath release];
    [super dealloc];
}

/* The place described by the link information that starts at the given one. */
static NSString *localPath(BTBytes data, NSUInteger start)
{
    NSUInteger end = start + number(data, start, 4);
    uint32_t header = number(data, start + 4, 4);
    if ((number(data, start + 8, 4) & 1) == 0) {
        return nil;
    }
    if (header >= 0x24) {
        NSString *path = endedText(data, start + number(data, start + 28, 4), end, YES);
        if ([path length] > 0) {
            return path;
        }
    }
    return endedText(data, start + number(data, start + 16, 4), end, NO);
}

+ (instancetype)shortcutWithData:(NSData *)content
{
    static const uint8_t head[20] = { 0x4c, 0, 0, 0, 0x01, 0x14, 0x02, 0, 0, 0, 0, 0, 0xc0, 0, 0, 0, 0, 0, 0, 0x46 };
    BTBytes data = { [content bytes], [content length] };
    if (data.length < 76 || memcmp(data.bytes, head, sizeof(head)) != 0) {
        return nil;
    }
    uint32_t flags = number(data, 20, 4);
    NSUInteger place = 76;
    if ((flags & 0x01) != 0) {
        place += 2 + number(data, place, 2);
    }
    BTShortcut *shortcut = [[[self alloc] init] autorelease];
    if ((flags & 0x02) != 0) {
        uint32_t size = number(data, place, 4);
        if (size < 0x1c || !inside(data, place, size)) {
            return nil;
        }
        shortcut->_target = [present(localPath(data, place)) copy];
        place += size;
    }
    /* Description, relative path, folder, arguments and icon, each only when
       its flag is set. */
    NSString *texts[5] = { nil, nil, nil, nil, nil };
    for (int i = 0; i < 5; i++) {
        if ((flags & (0x04u << i)) == 0) {
            continue;
        }
        NSUInteger count = number(data, place, 2);
        BOOL wide = (flags & 0x80) != 0;
        NSUInteger size = wide ? count * 2 : count;
        if (!inside(data, place, 2) || !inside(data, place + 2, size)) {
            return nil;
        }
        texts[i] = wide ? wideText(data.bytes + place + 2, count) : narrowText(data.bytes + place + 2, count);
        place += 2 + size;
    }
    shortcut->_workingFolder = [present(texts[2]) copy];
    shortcut->_arguments = [present(texts[3]) copy];
    shortcut->_iconPath = [present(texts[4]) copy];
    shortcut->_iconIndex = (int)(int32_t)number(data, 56, 4);
    while (shortcut->_target == nil && inside(data, place, 8)) {
        uint32_t size = number(data, place, 4);
        if (size < 8 || !inside(data, place, size)) {
            break;
        }
        /* The target with variables in it, given instead of a plain one. */
        if (number(data, place + 4, 4) == 0xa0000001 && size >= 0x314) {
            shortcut->_target = [present(endedText(data, place + 268, place + 788, YES)) copy];
        }
        place += size;
    }
    return shortcut;
}

+ (NSArray *)argumentsInText:(NSString *)text
{
    NSMutableArray *arguments = [NSMutableArray array];
    NSMutableString *current = nil;
    BOOL quoted = NO;
    NSUInteger length = [text length];
    for (NSUInteger i = 0; i < length; i++) {
        unichar c = [text characterAtIndex:i];
        if (!quoted && (c == ' ' || c == '\t')) {
            if (current != nil) {
                [arguments addObject:current];
                current = nil;
            }
            continue;
        }
        if (current == nil) {
            current = [NSMutableString string];
        }
        NSUInteger slashes = 0;
        while (i + slashes < length && [text characterAtIndex:i + slashes] == '\\') {
            slashes++;
        }
        BOOL beforeQuote = i + slashes < length && [text characterAtIndex:i + slashes] == '"';
        if (slashes > 0) {
            /* Only in front of a quotation mark do two stand for one. */
            NSUInteger kept = beforeQuote ? slashes / 2 : slashes;
            for (NSUInteger n = 0; n < kept; n++) {
                [current appendString:@"\\"];
            }
            i += slashes - 1;
            if (beforeQuote && slashes % 2 == 1) {
                [current appendString:@"\""];
                i++;
            }
        } else if (c == '"') {
            quoted = !quoted;
        } else {
            [current appendFormat:@"%C", c];
        }
    }
    if (current != nil) {
        [arguments addObject:current];
    }
    return arguments;
}

@end
