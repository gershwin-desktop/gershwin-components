/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NotificationText.h"

@implementation GWNotificationText

+ (NSString *)plainTextFromMarkup:(NSString *)markup
{
    if (markup == nil) {
        return @"";
    }
    NSMutableString *out = [NSMutableString string];
    NSUInteger length = [markup length];
    BOOL inTag = NO;
    for (NSUInteger i = 0; i < length; i++) {
        unichar c = [markup characterAtIndex:i];
        if (inTag) {
            if (c == '>') {
                inTag = NO;
            }
        } else if (c == '<') {
            /* A line break is the one tag that has to leave something
               behind, or the lines it separates run together. */
            NSString *rest = [[markup substringFromIndex:i] lowercaseString];
            if ([rest hasPrefix:@"<br"]) {
                [out appendString:@"\n"];
            }
            inTag = YES;
        } else {
            [out appendFormat:@"%C", c];
        }
    }
    /* &amp; last, so that "&amp;lt;" ends up as "&lt;" and not as "<". */
    NSArray *entities = @[ @"&lt;", @"<", @"&gt;", @">", @"&quot;", @"\"",
                           @"&apos;", @"'", @"&amp;", @"&" ];
    for (NSUInteger i = 0; i < [entities count]; i += 2) {
        [out replaceOccurrencesOfString:[entities objectAtIndex:i]
                             withString:[entities objectAtIndex:i + 1]
                                options:0
                                  range:NSMakeRange(0, [out length])];
    }
    return out;
}

@end
