/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBMessageCatalog.h"

/* The file starts with this number in the byte order it was written in. */
static const uint32_t MBCatalogMagic = 0x950412de;
static const uint32_t MBCatalogMagicSwapped = 0xde120495;

static BOOL MBCatalogWord(const uint8_t *bytes, NSUInteger length, NSUInteger offset, BOOL swapped,
                          uint32_t *word)
{
    if (offset > length || length - offset < 4) {
        return NO;
    }
    uint32_t value;
    memcpy(&value, bytes + offset, 4);
    *word = swapped ? NSSwapInt(value) : value;
    return YES;
}

/* The string a table entry points at, up to its first NUL (a plural
   entry holds its forms one after another); nil when it leaves the data
   or is no UTF-8. */
static NSString *MBCatalogString(const uint8_t *bytes, NSUInteger length, NSUInteger table,
                                 uint32_t index, BOOL swapped)
{
    uint32_t size, offset;
    NSUInteger entry = table + (NSUInteger)index * 8;
    if (!MBCatalogWord(bytes, length, entry, swapped, &size)
        || !MBCatalogWord(bytes, length, entry + 4, swapped, &offset)
        || offset > length || length - offset < size) {
        return nil;
    }
    const uint8_t *start = bytes + offset;
    const uint8_t *end = memchr(start, 0, size);
    NSUInteger used = end != NULL ? (NSUInteger)(end - start) : size;
    return [[NSString alloc] initWithBytes:start length:used encoding:NSUTF8StringEncoding];
}

NSDictionary *MBMessageCatalogEntries(NSData *data, NSString *prefix)
{
    const uint8_t *bytes = [data bytes];
    NSUInteger length = [data length];
    uint32_t magic;
    if (bytes == NULL || !MBCatalogWord(bytes, length, 0, NO, &magic)
        || (magic != MBCatalogMagic && magic != MBCatalogMagicSwapped)) {
        return nil;
    }
    BOOL swapped = magic == MBCatalogMagicSwapped;
    uint32_t count, originals, translations;
    if (!MBCatalogWord(bytes, length, 8, swapped, &count)
        || !MBCatalogWord(bytes, length, 12, swapped, &originals)
        || !MBCatalogWord(bytes, length, 16, swapped, &translations)
        || (NSUInteger)count * 8 > length) {
        return nil;
    }
    NSMutableDictionary *entries = [NSMutableDictionary dictionary];
    NSString *start = prefix ?: @"";
    for (uint32_t i = 0; i < count; i++) {
        NSString *original = MBCatalogString(bytes, length, originals, i, swapped);
        if (original == nil) {
            return nil;
        }
        /* hasPrefix: answers NO for an empty prefix; the empty id is the
           catalog's header, never a message. */
        if (([start length] > 0 && ![original hasPrefix:start]) || [original length] == [start length]) {
            continue;
        }
        NSString *translation = MBCatalogString(bytes, length, translations, i, swapped);
        if (translation == nil) {
            return nil;
        }
        if ([translation length] > 0) {
            entries[[original substringFromIndex:[start length]]] = translation;
        }
    }
    return entries;
}

/* A locale name and the shorter names gettext falls back to. */
static void MBAddLanguageVariants(NSMutableArray *languages, NSString *name)
{
    if ([name length] == 0 || [name isEqualToString:@"C"] || [name isEqualToString:@"POSIX"]) {
        return;
    }
    NSString *modifier = @"";
    NSRange at = [name rangeOfString:@"@"];
    NSString *rest = name;
    if (at.location != NSNotFound) {
        modifier = [name substringFromIndex:at.location];
        rest = [name substringToIndex:at.location];
    }
    NSRange dot = [rest rangeOfString:@"."];
    NSString *territorial = dot.location != NSNotFound ? [rest substringToIndex:dot.location] : rest;
    NSRange underscore = [territorial rangeOfString:@"_"];
    NSString *language = underscore.location != NSNotFound
                             ? [territorial substringToIndex:underscore.location] : territorial;
    NSMutableArray *names = [NSMutableArray arrayWithObject:name];
    if ([modifier length] > 0) {
        [names addObject:[territorial stringByAppendingString:modifier]];
        [names addObject:[language stringByAppendingString:modifier]];
    }
    [names addObject:territorial];
    [names addObject:language];
    for (NSString *each in names) {
        if ([each length] > 0 && ![languages containsObject:each]) {
            [languages addObject:each];
        }
    }
}

NSArray *MBMessageCatalogLanguages(NSDictionary *environment)
{
    NSString *locale = nil;
    for (NSString *variable in @[ @"LC_ALL", @"LC_MESSAGES", @"LANG" ]) {
        id value = environment[variable];
        if ([value isKindOfClass:[NSString class]] && [value length] > 0) {
            locale = value;
            break;
        }
    }
    NSMutableArray *languages = [NSMutableArray array];
    if (locale == nil || [locale isEqualToString:@"C"] || [locale isEqualToString:@"POSIX"]) {
        return languages;
    }
    id list = environment[@"LANGUAGE"];
    if ([list isKindOfClass:[NSString class]]) {
        for (NSString *name in [list componentsSeparatedByString:@":"]) {
            MBAddLanguageVariants(languages, name);
        }
    }
    MBAddLanguageVariants(languages, locale);
    return languages;
}

NSString *MBMessageCatalogPath(NSString *directory, NSString *language, NSString *domain)
{
    return [NSString pathWithComponents:@[ directory, language, @"LC_MESSAGES",
                                           [domain stringByAppendingPathExtension:@"mo"] ]];
}
