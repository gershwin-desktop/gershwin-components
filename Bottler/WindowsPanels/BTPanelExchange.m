/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTPanelExchange.h"
#import "../Launcher/BTMenuTitle.h"

/* Nil unless every text is UTF-8 and ends with its zero byte. */
static NSArray *textsInData(NSData *data)
{
    const char *bytes = [data bytes];
    NSUInteger length = [data length];
    if (length == 0 || bytes[length - 1] != 0) {
        return nil;
    }
    NSMutableArray *texts = [NSMutableArray array];
    for (NSUInteger start = 0; start < length; start += strlen(bytes + start) + 1) {
        NSString *text = [NSString stringWithUTF8String:bytes + start];
        if (text == nil) {
            return nil;
        }
        [texts addObject:text];
    }
    return texts;
}

static NSArray *patternsInText(NSString *text)
{
    NSMutableArray *patterns = [NSMutableArray array];
    for (NSString *part in [text componentsSeparatedByString:@";"]) {
        NSString *pattern = [part stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if ([pattern length] > 0) {
            /* On Windows this includes names without a dot. */
            [patterns addObject:[pattern isEqualToString:@"*.*"] ? @"*" : pattern];
        }
    }
    return patterns;
}

static void append(NSMutableData *data, NSString *name, NSString *value)
{
    for (NSString *text in @[name, value]) {
        [data appendData:[text dataUsingEncoding:NSUTF8StringEncoding]];
        [data appendBytes:"" length:1];
    }
}

@implementation BTPanelExchange

- (id)initWithData:(NSData *)data
{
    self = [super init];
    if (self == nil) {
        return nil;
    }
    NSArray *texts = textsInData(data);
    _values = [[NSMutableDictionary alloc] init];
    _filters = [[NSMutableArray alloc] init];
    NSString *filterName = nil;
    for (NSUInteger i = 0; i + 1 < [texts count]; i += 2) {
        NSString *name = [texts objectAtIndex:i];
        NSString *value = [texts objectAtIndex:i + 1];
        if ([name isEqualToString:@"FilterName"]) {
            filterName = value;
        } else if ([name isEqualToString:@"FilterPatterns"]) {
            [_filters addObject:@{ @"Name": filterName ?: @"", @"Patterns": patternsInText(value) }];
        } else {
            [_values setObject:value forKey:name];
        }
    }
    NSArray *modes = @[@"Open", @"Save", @"ChooseFolder"];
    if ([texts count] % 2 != 0 || ![modes containsObject:[_values objectForKey:@"Mode"] ?: @""]) {
        [self release];
        return nil;
    }
    return self;
}

- (void)dealloc
{
    [_values release];
    [_filters release];
    [super dealloc];
}

- (BOOL)isSaving
{
    return [[_values objectForKey:@"Mode"] isEqualToString:@"Save"];
}

- (NSDictionary *)requestWithIdentifier:(NSString *)identifier processIdentifier:(int)pid
{
    NSMutableDictionary *request = [NSMutableDictionary dictionaryWithDictionary:
        @{ @"RequestID": identifier, @"PID": @(pid), @"Mode": [_values objectForKey:@"Mode"],
           @"AllowsMultiple": @([[_values objectForKey:@"Multiple"] boolValue]) }];
    for (NSString *name in @[@"Title", @"Folder"]) {
        NSString *value = [_values objectForKey:name];
        if ([value length] > 0) {
            [request setObject:value forKey:name];
        }
    }
    NSString *prompt = BTMenuTitle([_values objectForKey:@"Prompt"] ?: @"");
    if ([prompt length] > 0) {
        [request setObject:prompt forKey:@"Prompt"];
    }
    /* Programs also put a pattern there to have only those files listed. */
    NSString *file = [_values objectForKey:@"File"];
    NSCharacterSet *wildcards = [NSCharacterSet characterSetWithCharactersInString:@"*?"];
    if ([file length] > 0 && [file rangeOfCharacterFromSet:wildcards].location == NSNotFound) {
        [request setObject:file forKey:@"Name"];
    }
    if ([self isSaving]) {
        [request setObject:@([[_values objectForKey:@"Overwrite"] boolValue]) forKey:@"ConfirmOverwrite"];
    }
    if ([_filters count] > 0) {
        [request setObject:_filters forKey:@"Filters"];
        NSInteger index = [[_values objectForKey:@"FilterIndex"] integerValue];
        if (index > 0 && index <= (NSInteger)[_filters count]) {
            [request setObject:@(index - 1) forKey:@"CurrentFilter"];
        }
    }
    long long window = [[_values objectForKey:@"Window"] longLongValue];
    if (window > 0) {
        [request setObject:@(window) forKey:@"ParentWindow"];
    }
    return request;
}

- (NSData *)dataForAnswer:(NSDictionary *)answer
{
    NSMutableData *data = [NSMutableData data];
    NSArray *paths = [answer objectForKey:@"Paths"];
    if (answer == nil) {
        append(data, @"Result", @"Unavailable");
    } else if (![[answer objectForKey:@"Result"] isEqual:@"OK"] || [paths count] == 0) {
        append(data, @"Result", @"Cancel");
    } else {
        append(data, @"Result", @"OK");
        NSNumber *filter = [answer objectForKey:@"CurrentFilter"];
        if (filter != nil && [filter integerValue] >= 0) {
            append(data, @"FilterIndex", [NSString stringWithFormat:@"%ld", (long)[filter integerValue] + 1]);
        }
        NSString *extension = [_values objectForKey:@"DefaultExtension"];
        for (NSString *path in paths) {
            BOOL completed = [self isSaving] && [extension length] > 0 && [[path pathExtension] length] == 0;
            NSString *full = completed ? [path stringByAppendingFormat:@".%@", extension] : path;
            append(data, @"Path", full);
            if (completed && [[_values objectForKey:@"Overwrite"] boolValue]
                && [[NSFileManager defaultManager] fileExistsAtPath:full]) {
                append(data, @"Exists", @"1");
            }
        }
    }
    append(data, @"End", @"");
    return data;
}

@end
