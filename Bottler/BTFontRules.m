/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTFontRules.h"

static BOOL isListOfNames(id list)
{
    if (![list isKindOfClass:[NSArray class]] || [list count] == 0) {
        return NO;
    }
    NSCharacterSet *special = [NSCharacterSet characterSetWithCharactersInString:@"\"\\\r\n"];
    for (id name in list) {
        if (![name isKindOfClass:[NSString class]] || [name length] == 0
            || [name rangeOfCharacterFromSet:special].length > 0) {
            return NO;
        }
    }
    return YES;
}

@implementation BTFontRules

+ (NSString *)registryTextWithRules:(NSArray *)rules error:(NSError **)error
{
    NSMutableString *text = [NSMutableString stringWithString:@"\n[Software\\\\Wine\\\\Fonts\\\\Replacements]\n"];
    NSMutableSet *known = [NSMutableSet set];
    BOOL isRight = [rules isKindOfClass:[NSArray class]] && [rules count] > 0;
    for (NSDictionary *rule in isRight ? rules : nil) {
        if (![rule isKindOfClass:[NSDictionary class]] || !isListOfNames([rule objectForKey:@"Fonts"])
            || !isListOfNames([rule objectForKey:@"InsteadOf"]) || [[rule objectForKey:@"Reason"] length] == 0) {
            isRight = NO;
            break;
        }
        NSString *fonts = [[rule objectForKey:@"Fonts"] componentsJoinedByString:@"\\0"];
        for (NSString *name in [rule objectForKey:@"InsteadOf"]) {
            if ([known containsObject:name]) {
                isRight = NO;
            }
            [known addObject:name];
            /* A list of texts, the kind a setting with several fonts has. */
            [text appendFormat:@"\"%@\"=str(7):\"%@\\0\"\n", name, fonts];
        }
    }
    if (!isRight) {
        if (error != NULL) {
            *error = [NSError errorWithDomain:@"io.github.gershwin-desktop.Bottler.FontRules" code:1 userInfo:@{
                NSLocalizedDescriptionKey: NSLocalizedString(@"The list of fonts cannot be read.", @"Error")}];
        }
        return nil;
    }
    return text;
}

@end
