/* t_DownloadSize.m - what an installation downloads, and finding it out.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "ObjectTesting.h"
#import "BTSizeLookup.h"
#import "BTTestEntry.h"

static BTDownloadSize *sizeOf(long long program, long long support, long long parts)
{
    return [[[BTDownloadSize alloc] initWithProgram:program support:support parts:parts] autorelease];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    PASS_EQUAL([sizeOf(13000000, 198526663, 0) text],
               @"Download: at least 212 MB (program 13 MB, Windows support 199 MB)", "nothing is here yet");
    PASS_EQUAL([sizeOf(13000000, 0, 0) text], @"Download: at least 13 MB", "Windows support is here: only the program");
    PASS_EQUAL([sizeOf(13000000, 0, 889000000) text],
               @"Download: at least 902 MB (program 13 MB, required parts 889 MB)", "with a required part");
    PASS_EQUAL([sizeOf(-1, 198526663, 0) text], @"Download: size unknown (program unknown, Windows support 199 MB)",
               "never a sum that lacks something");
    PASS_EQUAL([sizeOf(13000000, 0, -1) text], @"Download: size unknown (program 13 MB, required parts unknown)",
               "a part whose size is not known");
    PASS_EQUAL([sizeOf(-1, 0, 0) text], @"Download: size unknown", "nothing is known");
    PASS_EQUAL([sizeOf(20000, 0, 0) text], @"Download: at least 1 MB", "a small program is not 0 MB");
    PASS([sizeOf(1, 2, 3) total] == 6 && [sizeOf(1, 2, -1) total] < 0, "the sum");

    BTCatalogEntry *entry = Entry(@"Maker.Alpha", @"Alpha", nil, nil);
    __block int asked = 0;
    BTSizeLookup *lookup = [[BTSizeLookup alloc] initWithFinder:^BTDownloadSize *(BTCatalogEntry *one) {
        (void)one;
        asked++;
        return nil;
    }];
    [lookup wishForEntry:entry];
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:20];
    while ([lookup sizeForEntry:entry] == nil && [end timeIntervalSinceNow] > 0) {
        [NSThread sleepForTimeInterval:0.02];
    }
    [lookup wishForEntry:entry];
    PASS([[lookup sizeForEntry:entry] total] < 0 && asked == 1, "what cannot be looked up is unknown, and asked for once");
    PASS([lookup sizeForEntry:nil] == nil, "nothing chosen, nothing known");
    [pool release];
    return 0;
}
