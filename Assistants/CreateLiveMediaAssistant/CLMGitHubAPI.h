/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


//
// CLMGitHubAPI.h
// Create Live Media Assistant - GitHub API Client
//

#import <Foundation/Foundation.h>

@interface CLMRelease : NSObject
@property (nonatomic, retain) NSString *tagName;
@property (nonatomic, retain) NSString *name;
@property (nonatomic, retain) NSString *body;
@property (nonatomic, retain) NSString *htmlURL;
@property (nonatomic, retain) NSDate *updatedAt;
@property (nonatomic, assign) BOOL prerelease;
@property (nonatomic, retain) NSArray *assets;
@end

@interface CLMAsset : NSObject
@property (nonatomic, retain) NSString *name;
@property (nonatomic, retain) NSString *browserDownloadURL;
@property (nonatomic, assign) long long size;
@property (nonatomic, retain) NSDate *updatedAt;
@end

FOUNDATION_EXPORT NSString * const CLMGitHubAPIErrorDomain;

typedef NS_ENUM(NSInteger, CLMGitHubAPIError) {
    CLMGitHubAPIErrorUnreachable = 1, // no answer from the server at all
    CLMGitHubAPIErrorBusy,            // the server refuses requests for now
    CLMGitHubAPIErrorUnexpected       // an answer that is not a release list
};

@interface CLMGitHubAPI : NSObject

/* Blocking; call it off the main thread.  Returns nil and sets error, whose
 * localized description can be shown to the user, when there is no list. */
+ (NSArray *)fetchReleasesFromRepository:(NSString *)repoURL
                      includePrereleases:(BOOL)includePrereleases
                                   error:(NSError **)error;
/* Turns one answer of the releases API into CLMRelease objects */
+ (NSArray *)releasesFromResponseData:(NSData *)data
                           statusCode:(NSInteger)statusCode
                   includePrereleases:(BOOL)includePrereleases
                                error:(NSError **)error;
+ (NSArray *)extractISOAssetsFromReleases:(NSArray *)releases includePrereleases:(BOOL)includePrereleases;

@end
