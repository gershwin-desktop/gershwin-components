/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "AUError.h"
#import "AUUpdateSource.h"

static NSString *asked = nil;

static NSString *source(NSString *information, NSString *answer, NSError **error)
{
    DESTROY(asked);
    return [AUUpdateSource zsyncURLForUpdateInformation:information
                                                  fetch:^NSData *(NSString *url, NSError **why) {
                                                      /* without ARC the URL is gone
                                                         with the block unless kept */
                                                      ASSIGNCOPY(asked, url);
                                                      return [answer dataUsingEncoding:NSUTF8StringEncoding];
                                                  }
                                                  error:error];
}

#define ASSET(n) @"{\"name\": \"" n @"\", \"browser_download_url\": \"https://dl/" n @"\"}"

int main(void)
{
    @autoreleasepool {
        START_SET("update sources")
        NSError *error = nil;
        PASS_EQUAL(source(@"zsync|https://x/a.zsync", nil, &error), @"https://x/a.zsync", "direct URL");
        PASS(asked == nil, "nothing is asked for a direct URL");
        PASS(source(@"zsync|ftp://x/a.zsync", nil, &error) == nil, "only http and https");

        NSString *release = @"{\"assets\": [" ASSET(@"App-1-x86_64.AppImage.zsync") @","
            ASSET(@"App-2-x86_64.AppImage.zsync") @"," ASSET(@"App-2-arm.AppImage.zsync") @"]}";
        PASS_EQUAL(source(@"gh-releases-zsync|o|r|latest|App-*-x86_64.AppImage.zsync", release, &error),
                   @"https://dl/App-2-x86_64.AppImage.zsync", "newest matching asset");
        PASS_EQUAL(asked, @"https://api.github.com/repos/o/r/releases/latest", "latest release");
        source(@"gh-releases-zsync|o|r|v1.0|*.zsync", release, &error);
        PASS_EQUAL(asked, @"https://api.github.com/repos/o/r/releases/tags/v1.0", "tagged release");

        NSString *list = @"[{\"prerelease\": false, \"assets\": [" ASSET(@"old.zsync") @"]},"
            @"{\"prerelease\": true, \"assets\": [" ASSET(@"pre.zsync") @"]}]";
        PASS_EQUAL(source(@"gh-releases-zsync|o|r|latest-pre|*.zsync", list, &error),
                   @"https://dl/pre.zsync", "newest pre-release");
        PASS_EQUAL(source(@"gh-releases-zsync|o|r|latest-all|*.zsync", list, &error),
                   @"https://dl/old.zsync", "newest release of any kind");

        error = nil;
        PASS(source(@"gh-releases-zsync|o|r|latest|*.nothing", release, &error) == nil
             && [error code] == AUErrorServer, "no matching asset");
        NSString *pling = @"<ocs><downloadlink1>https://p/x/Other.AppImage</downloadlink1>"
            @"<downloadlink2>https://p/x/App.AppImage?a=1&amp;b=2</downloadlink2></ocs>";
        PASS_EQUAL(source(@"pling-v1-zsync|77|App*.AppImage", pling, &error),
                   @"https://p/x/App.AppImage?a=1&b=2.zsync", "pling");
        error = nil;
        PASS(source(@"bintray-zsync|a|b|c|d", nil, &error) == nil
             && [error code] == AUErrorUnsupportedUpdateInformation, "unsupported kind");
        END_SET("update sources")
    }
    return 0;
}
