/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


//
// CLMGitHubAPI.m
// Create Live Media Assistant - GitHub API Client
//

#import "CLMGitHubAPI.h"
#import "CLMStreamOperation.h"

@implementation CLMRelease

@synthesize tagName, name, body, htmlURL, updatedAt, prerelease, assets;

@end

@implementation CLMAsset

@synthesize name, browserDownloadURL, size, updatedAt;

@end

NSString * const CLMGitHubAPIErrorDomain = @"io.github.gershwin-desktop.CreateLiveMediaAssistant.GitHubAPI";

static NSError *CLMGitHubAPIMakeError(CLMGitHubAPIError code)
{
    NSString *reason = nil;
    switch (code) {
        case CLMGitHubAPIErrorUnreachable:
            reason = NSLocalizedString(@"The image server could not be reached. Check the network connection.", @"");
            break;
        case CLMGitHubAPIErrorBusy:
            reason = NSLocalizedString(@"The image server is busy. Try again in a few minutes.", @"");
            break;
        case CLMGitHubAPIErrorUnexpected:
            reason = NSLocalizedString(@"The image server sent an answer that could not be read.", @"");
            break;
    }
    return [NSError errorWithDomain:CLMGitHubAPIErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: reason}];
}

@implementation CLMGitHubAPI

+ (NSArray *)fetchReleasesFromRepository:(NSString *)repoURL
                      includePrereleases:(BOOL)includePrereleases
                                   error:(NSError **)error
{
    NSDebugLLog(@"gwcomp", @"CLMGitHubAPI: fetchReleasesFromRepository: %@", repoURL);

    NSURL *url = [NSURL URLWithString:repoURL];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    [request setValue:@"application/vnd.github.v3+json" forHTTPHeaderField:@"Accept"];
    [request setValue:@"CreateLiveMediaAssistant/1.0" forHTTPHeaderField:@"User-Agent"];
    [request setTimeoutInterval:30.0];

    NSHTTPURLResponse *response = nil;
    NSError *connectionError = nil;
    NSData *data = [NSURLConnection sendSynchronousRequest:request
                                         returningResponse:&response
                                                     error:&connectionError];
    if (connectionError || !response) {
        NSLog(@"CLMGitHubAPI: Connection error for %@: %@", repoURL, [connectionError localizedDescription]);
        if (error) {
            *error = CLMGitHubAPIMakeError(CLMGitHubAPIErrorUnreachable);
        }
        return nil;
    }
    return [self releasesFromResponseData:data
                               statusCode:[response statusCode]
                       includePrereleases:includePrereleases
                                    error:error];
}

+ (NSArray *)releasesFromResponseData:(NSData *)data
                           statusCode:(NSInteger)statusCode
                   includePrereleases:(BOOL)includePrereleases
                                error:(NSError **)error
{
    /* The API answers 403 or 429 once the hourly allowance for this address
     * is used up; that passes by itself, so it is told apart from a broken
     * answer. */
    if (statusCode == 403 || statusCode == 429) {
        NSLog(@"CLMGitHubAPI: HTTP %ld, requests refused for now", (long)statusCode);
        if (error) {
            *error = CLMGitHubAPIMakeError(CLMGitHubAPIErrorBusy);
        }
        return nil;
    }

    id jsonResult = nil;
    if (statusCode == 200 && [data length] > 0) {
        jsonResult = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    }
    if (![jsonResult isKindOfClass:[NSArray class]]) {
        NSLog(@"CLMGitHubAPI: HTTP %ld without a release list", (long)statusCode);
        if (error) {
            *error = CLMGitHubAPIMakeError(CLMGitHubAPIErrorUnexpected);
        }
        return nil;
    }

    NSMutableArray *releases = [NSMutableArray array];
    NSArray *jsonReleases = (NSArray *)jsonResult;
    NSLog(@"CLMGitHubAPI: Found %lu releases in JSON", (unsigned long)[jsonReleases count]);
    
    // Convert JSON to CLMRelease objects
    for (NSDictionary *releaseDict in jsonReleases) {
        if (![releaseDict isKindOfClass:[NSDictionary class]]) {
            NSLog(@"CLMGitHubAPI: Skipping non-dictionary entry in releases array");
            continue;
        }
        
        CLMRelease *release = [[CLMRelease alloc] init];
        
        release.tagName = [releaseDict objectForKey:@"tag_name"];
        release.name = [releaseDict objectForKey:@"name"];
        release.body = [releaseDict objectForKey:@"body"];
        release.htmlURL = [releaseDict objectForKey:@"html_url"];
        release.prerelease = [[releaseDict objectForKey:@"prerelease"] boolValue];
        
        // Parse date
        NSString *dateString = [releaseDict objectForKey:@"published_at"];
        if (dateString) {
            NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
            [formatter setDateFormat:@"yyyy-MM-dd'T'HH:mm:ss'Z'"];
            [formatter setTimeZone:[NSTimeZone timeZoneWithName:@"UTC"]];
            release.updatedAt = [formatter dateFromString:dateString];
        }
        
        NSLog(@"CLMGitHubAPI: Release: tag=%@ name=%@ prerelease=%d published=%@",
              release.tagName, release.name, release.prerelease, dateString);
        
        // Parse assets
        NSArray *assetsArray = [releaseDict objectForKey:@"assets"];
        if (assetsArray && [assetsArray isKindOfClass:[NSArray class]]) {
            NSLog(@"CLMGitHubAPI:   assets count: %lu", (unsigned long)[assetsArray count]);
            NSMutableArray *assetObjects = [NSMutableArray array];
            
            for (NSDictionary *assetDict in assetsArray) {
                if (![assetDict isKindOfClass:[NSDictionary class]]) continue;
                
                CLMAsset *asset = [[CLMAsset alloc] init];
                asset.name = [assetDict objectForKey:@"name"];
                asset.browserDownloadURL = [assetDict objectForKey:@"browser_download_url"];
                asset.size = [[assetDict objectForKey:@"size"] longLongValue];
                
                // Parse asset date
                NSString *assetDateString = [assetDict objectForKey:@"updated_at"];
                if (assetDateString) {
                    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
                    [formatter setDateFormat:@"yyyy-MM-dd'T'HH:mm:ss'Z'"];
                    [formatter setTimeZone:[NSTimeZone timeZoneWithName:@"UTC"]];
                    asset.updatedAt = [formatter dateFromString:assetDateString];
                }
                
                NSLog(@"CLMGitHubAPI:   asset: name=%@ size=%lld url=%@",
                      asset.name, asset.size, asset.browserDownloadURL);
                [assetObjects addObject:asset];
            }
            
            release.assets = assetObjects;
        }
        else {
            NSLog(@"CLMGitHubAPI:   no assets array or not an array");
        }
        
        // Filter by prerelease preference
        if (!release.prerelease || includePrereleases) {
            [releases addObject:release];
        } else {
            NSLog(@"CLMGitHubAPI:   skipping prerelease (includePrereleases=NO)");
        }
    }
    
    NSLog(@"CLMGitHubAPI: Fetched %lu releases total", (unsigned long)[releases count]);
    return releases;
}

+ (NSArray *)extractISOAssetsFromReleases:(NSArray *)releases includePrereleases:(BOOL)includePrereleases
{
    NSDebugLLog(@"gwcomp", @"CLMGitHubAPI: extractISOAssetsFromReleases");
    
    NSMutableArray *isoAssets = [NSMutableArray array];
    
    for (CLMRelease *release in releases) {
        NSLog(@"CLMGitHubAPI: extractISO: considering release tag=%@ prerelease=%d assets=%lu",
              release.tagName, release.prerelease, (unsigned long)[release.assets count]);
        
        if (!includePrereleases && release.prerelease) {
            NSLog(@"CLMGitHubAPI: extractISO:   skipped (prerelease, not included)");
            continue;
        }
        
        // Skip prereleases older than 6 months
        if (release.prerelease && release.updatedAt) {
            NSTimeInterval sixMonthsAgo = -6 * 30 * 24 * 60 * 60; // Approximate 6 months in seconds
            NSDate *cutoffDate = [NSDate dateWithTimeIntervalSinceNow:sixMonthsAgo];
            if ([release.updatedAt compare:cutoffDate] == NSOrderedAscending) {
                NSLog(@"CLMGitHubAPI: extractISO:   skipped (prerelease older than 6 months, updatedAt=%@, cutoff=%@)",
                      release.updatedAt, cutoffDate);
                continue;
            }
        }
        
        for (CLMAsset *asset in release.assets) {
            BOOL isImage = [CLMStreamOperation isImageAssetName:asset.browserDownloadURL];
            NSLog(@"CLMGitHubAPI: extractISO:   asset name=%@ isImage=%d", asset.name, isImage);
            if (isImage) {
                // Create a composite object with both release and asset info
                NSMutableDictionary *assetInfo = [NSMutableDictionary dictionary];
                [assetInfo setObject:asset.name forKey:@"name"];
                [assetInfo setObject:asset.browserDownloadURL forKey:@"url"];
                [assetInfo setObject:[NSNumber numberWithLongLong:asset.size] forKey:@"size"];
                [assetInfo setObject:release.tagName forKey:@"version"];
                [assetInfo setObject:release.htmlURL forKey:@"htmlURL"];
                [assetInfo setObject:[NSNumber numberWithBool:release.prerelease] forKey:@"prerelease"];
                
                if (asset.updatedAt) {
                    [assetInfo setObject:asset.updatedAt forKey:@"updatedAt"];
                }
                if (release.body) {
                    [assetInfo setObject:release.body forKey:@"description"];
                }
                
                [isoAssets addObject:assetInfo];
            }
        }
    }
    
    NSLog(@"CLMGitHubAPI: Found %lu ISO assets total", (unsigned long)[isoAssets count]);
    // The server lists releases by tag, not by when the images were built
    [isoAssets sortUsingDescriptors:@[
        [NSSortDescriptor sortDescriptorWithKey:@"updatedAt" ascending:NO]]];
    return isoAssets;
}

@end
