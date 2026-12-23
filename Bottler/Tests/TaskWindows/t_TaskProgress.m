/* t_TaskProgress.m - which reports of a task change the progress row.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "Testing.h"
#import "BTTaskProgress.h"

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    const long long total = 200000000;
    BTTaskProgress *progress = [[BTTaskProgress new] autorelease];
    BTTaskPicture *picture = [progress pictureForStatus:@"Downloading Pad..."];
    PASS([[picture status] isEqual:@"Downloading Pad..."] && [picture fraction] < 0 && ![picture offersInstallerEnd],
         "a step begins without telling how much is left");
    PASS([progress pictureForDownload:0 of:0 atTime:100] == nil, "waiting for another task is no download");
    picture = [progress pictureForDownload:0 of:total atTime:100];
    PASS([[picture status] isEqual:@"0 MB of 200 MB downloaded"] && [picture fraction] == 0,
         "a download shows its size at once");
    PASS([progress pictureForDownload:5000000 of:total atTime:100.1] == nil, "too soon to be seen");
    picture = [progress pictureForDownload:20000000 of:total atTime:101];
    PASS_EQUAL([picture status], @"20 MB of 200 MB downloaded", "the time left needs a while");
    PASS([picture fraction] > 0.095 && [picture fraction] <= 0.101, "the bar");
    PASS([progress pictureForDownload:20000100 of:total atTime:101.5] == nil, "nothing that could be seen has changed");

    NSUInteger pictures = 0;
    for (int i = 1; i <= 10000; i++) {
        /* Ten seconds of a download that reports a thousand times a second. */
        pictures += [progress pictureForDownload:20000100 + i * 10000LL of:total atTime:102 + i / 1000.0] != nil;
    }
    PASS(pictures >= 25 && pictures <= 50, "10000 reports in ten seconds make few pictures (%lu)", (unsigned long)pictures);
    picture = [progress pictureForDownload:125000000 of:total atTime:113];
    PASS([[picture status] rangeOfString:@"125 MB of 200 MB downloaded - About "].length > 0, "with the time left");
    picture = [progress pictureForDownload:total of:total atTime:113.01];
    PASS([[picture status] isEqual:@"Checking what was downloaded..."] && [picture fraction] < 0,
         "the end is never left out");
    PASS([progress pictureForDownload:total of:total atTime:114] == nil, "and told once");

    [progress pictureForStatus:@"Next..."];
    picture = [progress pictureForDownload:1000000 of:4000000 atTime:114.01];
    PASS([[picture status] isEqual:@"1.0 MB of 4.0 MB downloaded"] && [picture fraction] == 0.25,
         "the next download starts anew");
    picture = [progress pictureForDownload:5000000 of:4000000 atTime:115];
    PASS([[picture status] isEqual:@"5.0 MB downloaded"] && [picture fraction] < 0, "more than all: the size was wrong");
    [progress pictureForStatus:@"Next..."];
    picture = [progress pictureForDownload:12000000 of:0 atTime:116];
    PASS([[picture status] isEqual:@"12 MB downloaded"] && [picture fraction] < 0, "a size nobody knows");

    [progress pictureForStatus:@"Installing the program..."];
    picture = [progress pictureForInstallerShown:YES];
    PASS([[picture status] isEqual:@"Follow the steps in the installer's window."] && [picture offersInstallerEnd],
         "an installer with windows of its own");
    picture = [progress pictureForInstallerShown:NO];
    PASS([[picture status] isEqual:@"Installing the program..."] && ![picture offersInstallerEnd], "until it ends");
    [pool release];
    return 0;
}
