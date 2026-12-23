/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTRegistryText.h"

/* The text between the quotes that start at the given place, with Wine's
   escapes resolved; end is set behind the closing quote.  Nil when the line
   is malformed. */
static NSString *quotedText(NSString *line, NSUInteger start, NSUInteger *end)
{
    NSMutableString *text = [NSMutableString string];
    NSUInteger length = [line length];
    if (start >= length || [line characterAtIndex:start] != '"') {
        return nil;
    }
    for (NSUInteger i = start + 1; i < length; i++) {
        unichar c = [line characterAtIndex:i];
        if (c == '"') {
            *end = i + 1;
            return text;
        }
        if (c == '\\' && i + 1 < length) {
            c = [line characterAtIndex:++i];
            if (c == 'x') {
                /* Up to four hexadecimal digits of one UTF-16 unit. */
                NSUInteger digits = 0;
                c = 0;
                while (digits < 4 && i + 1 < length) {
                    unichar h = [line characterAtIndex:i + 1];
                    int value = (h >= '0' && h <= '9') ? h - '0'
                        : (h >= 'a' && h <= 'f') ? h - 'a' + 10
                        : (h >= 'A' && h <= 'F') ? h - 'A' + 10 : -1;
                    if (value < 0) {
                        break;
                    }
                    c = (unichar)(c * 16 + value);
                    digits++;
                    i++;
                }
            } else if (c == 'n') {
                c = '\n';
            } else if (c == 'r') {
                c = '\r';
            } else if (c == 't') {
                c = '\t';
            } else if (c == '0') {
                continue;
            }
        }
        [text appendString:[NSString stringWithCharacters:&c length:1]];
    }
    return nil;
}

/* The key a "[...]" line names, with single backslashes. */
static NSString *keyOfLine(NSString *line)
{
    NSRange close = [line rangeOfString:@"]" options:NSBackwardsSearch];
    if (![line hasPrefix:@"["] || close.location == NSNotFound) {
        return nil;
    }
    NSString *quoted = [NSString stringWithFormat:@"\"%@\"",
                        [line substringWithRange:NSMakeRange(1, close.location - 1)]];
    NSUInteger end = 0;
    return quotedText(quoted, 0, &end);
}

static BOOL sameName(NSString *one, NSString *other)
{
    return one != nil && [one caseInsensitiveCompare:other] == NSOrderedSame;
}

@implementation BTRegistryText

+ (NSString *)text:(NSString *)text
  bySettingNumber:(unsigned int)number
          forName:(NSString *)name
              key:(NSString *)key
{
    NSMutableArray *lines = [[[text componentsSeparatedByString:@"\n"] mutableCopy] autorelease];
    NSString *wanted = [NSString stringWithFormat:@"\"%@\"=dword:%08x", name, number];
    NSUInteger place = NSNotFound;
    for (NSUInteger i = 0; i < [lines count]; i++) {
        NSString *line = [lines objectAtIndex:i];
        if (place == NSNotFound) {
            if (sameName(keyOfLine(line), key)) {
                place = i + 1;
            }
        } else if ([line hasPrefix:@"["]) {
            break;
        } else {
            NSUInteger end = 0;
            NSString *present = quotedText(line, 0, &end);
            if (present != nil && sameName(present, name)) {
                [lines replaceObjectAtIndex:i withObject:wanted];
                return [lines componentsJoinedByString:@"\n"];
            }
            if ([line hasPrefix:@"#"]) {
                /* The key's own time comes before its values. */
                place = i + 1;
            }
        }
    }
    if (place != NSNotFound) {
        [lines insertObject:wanted atIndex:place];
        return [lines componentsJoinedByString:@"\n"];
    }
    NSString *escaped = [key stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"];
    return [text stringByAppendingFormat:@"\n[%@]\n%@\n", escaped, wanted];
}

+ (NSDictionary *)valuesInText:(NSString *)text belowKey:(NSString *)prefix
{
    return [self valuesInText:text ofKeys:^NSString *(NSString *key) {
        return [key length] >= [prefix length] && sameName([key substringToIndex:[prefix length]], prefix)
            ? [key substringFromIndex:[prefix length]] : nil;
    }];
}

+ (NSDictionary *)valuesInText:(NSString *)text ofKeysEndingWith:(NSString *)suffix
{
    return [self valuesInText:text ofKeys:^NSString *(NSString *key) {
        NSUInteger rest = [key length] >= [suffix length] ? [key length] - [suffix length] : NSNotFound;
        return rest != NSNotFound && sameName([key substringFromIndex:rest], suffix) ? [key substringToIndex:rest] : nil;
    }];
}

/* The block says by which name a key is wanted, nil for not at all. */
+ (NSDictionary *)valuesInText:(NSString *)text ofKeys:(NSString *(^)(NSString *key))nameOfKey
{
    NSMutableDictionary *keys = [NSMutableDictionary dictionary];
    NSMutableDictionary *values = nil;
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        if ([line hasPrefix:@"["]) {
            NSString *name = nameOfKey(keyOfLine(line));
            values = nil;
            if (name != nil) {
                values = [NSMutableDictionary dictionary];
                [keys setObject:values forKey:name];
            }
            continue;
        }
        if (values == nil) {
            continue;
        }
        NSUInteger end = 0;
        NSString *name = [line hasPrefix:@"@="] ? @"" : quotedText(line, 0, &end);
        if ([line hasPrefix:@"@="]) {
            end = 1;
        }
        if (name == nil || end >= [line length] || [line characterAtIndex:end] != '=') {
            continue;
        }
        NSString *rest = [line substringFromIndex:end + 1];
        if ([rest hasPrefix:@"dword:"]) {
            unsigned long number = strtoul([[rest substringFromIndex:6] UTF8String], NULL, 16);
            [values setObject:@(number) forKey:[name lowercaseString]];
            continue;
        }
        if ([rest hasPrefix:@"str("]) {
            /* str(2):"..." is a string with variables such as %ProgramFiles%. */
            NSRange colon = [rest rangeOfString:@":"];
            rest = colon.location == NSNotFound ? @"" : [rest substringFromIndex:NSMaxRange(colon)];
        }
        NSString *value = quotedText(rest, 0, &end);
        [values setObject:value ?: (id)[NSNull null] forKey:[name lowercaseString]];
    }
    return keys;
}

@end
