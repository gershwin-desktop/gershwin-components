/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AUUpdateSource.h"
#import "AUError.h"
#include <fnmatch.h>

@implementation AUUpdateSource

static NSError *unsupported(void)
{
    return AUMakeError(AUErrorUnsupportedUpdateInformation,
                       NSLocalizedString(@"This application cannot be updated.", @""),
                       NSLocalizedString(@"It names a way of updating that is not supported. "
                                         @"Download the new version from its publisher.", @""));
}

static NSError *noRelease(void)
{
    return AUMakeError(AUErrorServer,
                       NSLocalizedString(@"No update was found.", @""),
                       NSLocalizedString(@"The publisher's page has no matching download. "
                                         @"Look for a new version there.", @""));
}

static BOOL matches(NSString *pattern, NSString *name)
{
    return fnmatch([pattern UTF8String], [name UTF8String], 0) == 0;
}

+ (NSString *)zsyncURLForUpdateInformation:(NSString *)information
                                     fetch:(AUFetch)fetch
                                     error:(NSError **)error
{
    NSArray *parts = [information componentsSeparatedByString:@"|"];
    NSString *kind = [parts objectAtIndex:0];
    NSError *failure = nil;
    NSString *result = nil;

    if ([kind isEqualToString:@"zsync"] && [parts count] == 2) {
        result = [parts objectAtIndex:1];
    } else if ([kind isEqualToString:@"gh-releases-zsync"] && [parts count] == 5) {
        result = [self gitHubURLForParts:parts fetch:fetch error:&failure];
    } else if ([kind isEqualToString:@"pling-v1-zsync"] && [parts count] == 3) {
        result = [self plingURLForParts:parts fetch:fetch error:&failure];
    } else {
        failure = unsupported();
    }
    if (result != nil && ![result hasPrefix:@"http://"] && ![result hasPrefix:@"https://"]) {
        result = nil;
        failure = unsupported();
    }
    if (result == nil && error != NULL) {
        *error = failure;
    }
    return result;
}

+ (NSString *)gitHubURLForParts:(NSArray *)parts fetch:(AUFetch)fetch error:(NSError **)error
{
    NSString *tag = [parts objectAtIndex:3];
    NSString *api = [NSString stringWithFormat:@"https://api.github.com/repos/%@/%@/releases",
                                               [parts objectAtIndex:1], [parts objectAtIndex:2]];
    BOOL list = [tag isEqualToString:@"latest-pre"] || [tag isEqualToString:@"latest-all"];
    if ([tag isEqualToString:@"latest"]) {
        api = [api stringByAppendingString:@"/latest"];
    } else if (!list) {
        api = [api stringByAppendingFormat:@"/tags/%@",
                   [tag stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]];
    }

    NSData *data = fetch(api, error);
    if (data == nil) {
        return nil;
    }
    id answer = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    NSArray *releases = list ? ([answer isKindOfClass:[NSArray class]] ? answer : nil)
                             : ([answer isKindOfClass:[NSDictionary class]] ? @[ answer ] : nil);
    NSString *pattern = [@"*" stringByAppendingString:[parts objectAtIndex:4]];

    for (NSDictionary *release in releases) {
        if (![release isKindOfClass:[NSDictionary class]]
            || ([tag isEqualToString:@"latest-pre"]
                && ![[release objectForKey:@"prerelease"] boolValue])) {
            continue;
        }
        NSMutableArray *urls = [NSMutableArray array];
        for (NSDictionary *asset in [release objectForKey:@"assets"]) {
            NSString *name = [asset objectForKey:@"name"];
            NSString *url = [asset objectForKey:@"browser_download_url"];
            if (name != nil && url != nil && matches(pattern, name)) {
                [urls addObject:url];
            }
        }
        if ([urls count] > 0) {
            /* The newest version sorts last, as upstream's tool assumes. */
            [urls sortUsingSelector:@selector(compare:)];
            return [urls lastObject];
        }
        /* Only the first release of the kind asked for counts. */
        break;
    }
    if (error != NULL) {
        *error = noRelease();
    }
    return nil;
}

+ (NSString *)plingURLForParts:(NSArray *)parts fetch:(AUFetch)fetch error:(NSError **)error
{
    NSString *api = [NSString stringWithFormat:@"https://api.pling.com/ocs/v1/content/data/%@",
                                               [parts objectAtIndex:1]];
    NSData *data = fetch(api, error);
    if (data == nil) {
        return nil;
    }
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSRegularExpression *links = [NSRegularExpression
        regularExpressionWithPattern:@"<downloadlink[0-9]+>([^<]+)</downloadlink[0-9]+>"
                             options:0
                               error:NULL];
    for (NSTextCheckingResult *found in [links matchesInString:text
                                                       options:0
                                                         range:NSMakeRange(0, [text length])]) {
        NSString *url = [text substringWithRange:[found rangeAtIndex:1]];
        url = [url stringByReplacingOccurrencesOfString:@"&amp;" withString:@"&"];
        NSString *name = [[[url componentsSeparatedByString:@"?"] objectAtIndex:0] lastPathComponent];
        if (matches([parts objectAtIndex:2], name)) {
            return [url stringByAppendingString:@".zsync"];
        }
    }
    if (error != NULL) {
        *error = noRelease();
    }
    return nil;
}

@end
