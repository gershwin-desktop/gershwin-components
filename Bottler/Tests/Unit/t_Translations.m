/* t_Translations.m - every text of the program is there in every language, no
   language has one that is not used any more, and each takes the values of
   the English one in the same order.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"

/* From the folder of the test, where it is run. */
static NSString * const bottler = @"../..";
static NSString * const sharedLibrary = @"../../../Libraries/CatalogTaskUI";

static NSString *readText(NSString *path)
{
    return [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
}

static NSArray *sourcesIn(NSString *folder)
{
    NSMutableArray *sources = [NSMutableArray array];
    for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder error:NULL]) {
        if ([[name pathExtension] isEqual:@"m"]) {
            [sources addObject:[folder stringByAppendingPathComponent:name]];
        }
    }
    return sources;
}

/* The text of the literals at the scanner, which may be several in a row, or
   nil when there is something else. */
static NSString *scanLiterals(NSScanner *scanner)
{
    NSString *source = [scanner string];
    NSMutableString *text = nil;
    while ([scanner scanString:@"@\"" intoString:NULL]) {
        NSUInteger start = [scanner scanLocation];
        NSUInteger end = start;
        while ([source characterAtIndex:end] != '"') {
            end += [source characterAtIndex:end] == '\\' ? 2 : 1;
        }
        [scanner setScanLocation:end + 1];
        /* A property list knows the same escapes. */
        NSString *part = [[NSString stringWithFormat:@"\"%@\"",
            [source substringWithRange:NSMakeRange(start, end - start)]] propertyList];
        text = text ?: [NSMutableString string];
        [text appendString:part];
    }
    return text;
}

static NSSet *keysInSource(NSString *path)
{
    NSMutableSet *keys = [NSMutableSet set];
    NSScanner *scanner = [NSScanner scannerWithString:readText(path)];
    for (;;) {
        [scanner scanUpToString:@"NSLocalizedString(" intoString:NULL];
        if (![scanner scanString:@"NSLocalizedString(" intoString:NULL]) {
            return keys;
        }
        NSUInteger place = [scanner scanLocation];
        NSString *key = scanLiterals(scanner);
        PASS(key != nil, "%s, character %lu: a literal text, or nobody can find it", [[path lastPathComponent] UTF8String],
             (unsigned long)place);
        if (key != nil) {
            [keys addObject:key];
        }
    }
}

/* The names of the parts the person is asked about are in property lists. */
static void addTitles(NSMutableSet *keys, id list)
{
    if ([list isKindOfClass:[NSDictionary class]]) {
        if ([list objectForKey:@"Title"] != nil) {
            [keys addObject:[list objectForKey:@"Title"]];
        }
        list = [list allValues];
    }
    if ([list isKindOfClass:[NSArray class]]) {
        for (id item in list) {
            addTitles(keys, item);
        }
    }
}

/* "%@ %lld" for "%@ (%lld MB)". */
static NSString *valuesOf(NSString *format)
{
    NSMutableArray *values = [NSMutableArray array];
    NSCharacterSet *ends = [NSCharacterSet characterSetWithCharactersInString:@"@%dusifgxXc"];
    NSUInteger at = 0;
    while (at < [format length]) {
        NSUInteger start = at;
        at++;
        if ([format characterAtIndex:start] == '%') {
            while (at < [format length] && ![ends characterIsMember:[format characterAtIndex:at]]) {
                at++;
            }
            at = MIN(at + 1, [format length]);
            [values addObject:[format substringWithRange:NSMakeRange(start, at - start)]];
        }
    }
    return [values componentsJoinedByString:@" "];
}

static NSUInteger entriesIn(NSString *strings)
{
    NSUInteger count = 0;
    for (NSString *line in [strings componentsSeparatedByString:@"\n"]) {
        count += [line hasPrefix:@"\""];
    }
    return count;
}

static NSString *stringsPath(NSString *language, NSString *name)
{
    return [NSString stringWithFormat:@"%@/Resources/%@.lproj/%@.strings", bottler, language, name];
}

static NSString *listOf(NSArray *keys)
{
    return [[keys sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@"\n    "];
}

static void checkLanguage(NSString *language, NSSet *keys)
{
    const char *who = [language UTF8String];
    NSString *strings = readText(stringsPath(language, @"Localizable"));
    NSDictionary *texts = [strings propertyListFromStringsFileFormat];
    NSMutableArray *missing = [NSMutableArray array];
    NSMutableArray *unlike = [NSMutableArray array];
    for (NSString *key in keys) {
        NSString *text = [texts objectForKey:key];
        if ([text length] == 0) {
            [missing addObject:key];
        } else if ([language isEqual:@"English"] ? ![text isEqual:key] : ![valuesOf(text) isEqual:valuesOf(key)]) {
            [unlike addObject:key];
        }
    }
    NSMutableSet *unused = [NSMutableSet setWithArray:[texts allKeys]];
    [unused minusSet:keys];
    PASS([missing count] == 0, "%s: every text is translated %s", who, [listOf(missing) UTF8String]);
    PASS([unlike count] == 0, "%s: with the same values in the same order %s", who, [listOf(unlike) UTF8String]);
    PASS([unused count] == 0, "%s: and every translation is used %s", who, [listOf([unused allObjects]) UTF8String]);
    PASS(entriesIn(strings) == [texts count], "%s: nothing is there twice", who);
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSMutableSet *keys = [NSMutableSet set];
    for (NSString *folder in @[bottler, [bottler stringByAppendingPathComponent:@"Launcher"], sharedLibrary]) {
        NSArray *sources = sourcesIn(folder);
        PASS([sources count] > 0, "%s has sources", [folder UTF8String]);
        for (NSString *source in sources) {
            [keys unionSet:keysInSource(source)];
        }
    }
    for (NSString *name in @[@"PartRules.plist", @"TestedPrograms.plist"]) {
        NSUInteger before = [keys count];
        addTitles(keys, [readText([NSString stringWithFormat:@"%@/Resources/%@", bottler, name]) propertyList]);
        PASS([keys count] > before, "%s names parts", [name UTF8String]);
    }
    for (NSString *language in @[@"English", @"German", @"Japanese"]) {
        checkLanguage(language, keys);
    }
    /* English is what the program's own Info.plist has. */
    for (NSString *language in @[@"German", @"Japanese"]) {
        NSDictionary *info = [readText(stringsPath(language, @"InfoPlist")) propertyListFromStringsFileFormat];
        PASS([[info objectForKey:@"ApplicationDescription"] length] > 0
             && [[info objectForKey:@"CopyrightDescription"] length] > 0, "%s: what the About window says", [language UTF8String]);
    }
    [pool release];
    return 0;
}
