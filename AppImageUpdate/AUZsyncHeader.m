/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AUZsyncHeader.h"
#import "AUError.h"

/* A header longer than this is not one. */
static const NSUInteger AUMaximumHeaderLength = 64 * 1024;

@implementation AUZsyncHeader
{
    NSString *_filename;
    NSString *_sha1;
    long long _length;
    NSString *_URLString;
}

@synthesize filename = _filename;
@synthesize sha1 = _sha1;
@synthesize length = _length;
@synthesize URLString = _URLString;

static NSError *badFile(void)
{
    return AUMakeError(AUErrorBadControlFile,
                       NSLocalizedString(@"The update description is damaged.", @""),
                       NSLocalizedString(@"The .zsync file does not say what it describes. "
                                         @"Ask the publisher of the application for a new one.", @""));
}

+ (instancetype)headerWithData:(NSData *)data error:(NSError **)error
{
    AUZsyncHeader *header = [[self alloc] init];
    const char *bytes = [data bytes];
    NSUInteger end = MIN([data length], AUMaximumHeaderLength);
    NSUInteger start = 0;
    BOOL sawEmptyLine = NO;

    while (start < end && !sawEmptyLine) {
        NSUInteger stop = start;
        while (stop < end && bytes[stop] != '\n') {
            stop++;
        }
        if (stop == end) {
            break;
        }
        NSString *line = [[NSString alloc] initWithBytes:bytes + start
                                                  length:stop - start
                                                encoding:NSUTF8StringEncoding];
        line = [line stringByTrimmingCharactersInSet:
                   [NSCharacterSet characterSetWithCharactersInString:@"\r"]];
        start = stop + 1;
        if (line != nil && [line length] == 0) {
            sawEmptyLine = YES;
            continue;
        }
        NSRange colon = [line rangeOfString:@": "];
        if (line == nil || colon.location == NSNotFound) {
            break;
        }
        [header takeValue:[line substringFromIndex:NSMaxRange(colon)]
                   forTag:[line substringToIndex:colon.location]];
    }

    if (!sawEmptyLine || header->_filename == nil || header->_sha1 == nil
        || header->_length <= 0 || header->_URLString == nil) {
        if (error != NULL) {
            *error = badFile();
        }
        return nil;
    }
    return header;
}

- (void)takeValue:(NSString *)value forTag:(NSString *)tag
{
    if ([tag isEqualToString:@"Filename"]) {
        /* A path would let a control file write anywhere. */
        if ([value rangeOfString:@"/"].location == NSNotFound
            && ![value hasPrefix:@"."] && [value length] > 0) {
            _filename = [value copy];
        }
    } else if ([tag isEqualToString:@"SHA-1"]) {
        NSCharacterSet *notHex = [[NSCharacterSet characterSetWithCharactersInString:
                                                      @"0123456789abcdefABCDEF"] invertedSet];
        if ([value length] == 40 && [value rangeOfCharacterFromSet:notHex].location == NSNotFound) {
            _sha1 = [[value lowercaseString] copy];
        }
    } else if ([tag isEqualToString:@"Length"]) {
        _length = [value longLongValue];
    } else if ([tag isEqualToString:@"URL"] && _URLString == nil && [value length] > 0) {
        _URLString = [value copy];
    }
}

@end
