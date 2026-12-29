/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BuildMonitorRuns.h"

NSString *BMRepositoryStatus(NSData *body, NSInteger httpStatus, BOOL *rateLimited)
{
    *rateLimited = NO;
    id answer = body != nil ? [NSJSONSerialization JSONObjectWithData:body options:0 error:NULL] : nil;
    if (![answer isKindOfClass:[NSDictionary class]]) {
        return @"error";
    }
    NSArray *runs = answer[@"workflow_runs"];
    if (![runs isKindOfClass:[NSArray class]]) {
        id message = answer[@"message"];
        *rateLimited = (httpStatus == 403 || httpStatus == 429) && [message isKindOfClass:[NSString class]]
                       && [message rangeOfString:@"rate limit"].location != NSNotFound;
        return @"error";
    }
    BOOL running = NO, failed = NO, passed = NO;
    NSMutableSet *workflows = [NSMutableSet set];
    for (NSDictionary *run in runs) {
        if (![run isKindOfClass:[NSDictionary class]]) {
            continue;
        }
        /* Newest first: only the newest run of each workflow counts, so a
           fixed build is not still shown failing. */
        id workflow = run[@"workflow_id"];
        if (workflow != nil) {
            if ([workflows containsObject:workflow]) {
                continue;
            }
            [workflows addObject:workflow];
        }
        id status = run[@"status"];
        id conclusion = run[@"conclusion"];
        if ([status isEqual:@"in_progress"] || [status isEqual:@"queued"]) {
            running = YES;
        } else if ([status isEqual:@"completed"]) {
            failed = failed || [conclusion isEqual:@"failure"];
            passed = passed || [conclusion isEqual:@"success"];
        }
    }
    return failed ? @"failure" : running ? @"running" : passed ? @"success" : @"unknown";
}

NSTimeInterval BMPollInterval(NSUInteger repositories, BOOL token)
{
    return MAX(60.0, repositories * 3600.0 / (token ? 5000.0 : 60.0));
}

NSString *BMIconName(NSArray *repositories, NSDictionary *states)
{
    NSArray *found = [states objectsForKeys:repositories notFoundMarker:@""];
    if ([repositories count] == 0 || [found containsObject:@"error"]) {
        return @"build-unknown";
    }
    if ([found containsObject:@"failure"]) {
        return @"build-failed";
    }
    return [found containsObject:@"running"] ? @"build-running" : @"build-passed";
}

NSArray *BMRepositoriesFromText(NSString *text)
{
    NSMutableArray *repositories = [NSMutableArray array];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSString *name = [line stringByTrimmingCharactersInSet:
                                   [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([name length] > 0) {
            [repositories addObject:name];
        }
    }
    return repositories;
}
