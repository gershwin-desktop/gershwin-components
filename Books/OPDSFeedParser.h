/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "OPDSEntry.h"

// Fetches and parses an OPDS catalog feed. The work runs on a background
// queue; the completion block is delivered on the main queue.
@interface OPDSFeedParser : NSObject

- (void)fetchFeedAtURL:(NSURL *)url
             searchFor:(NSString *)query
            completion:(void (^)(NSArray<OPDSEntry *> *entries,
                                 NSString *feedTitle,
                                 NSError *error))completion;

// Resolve EPUB download URLs for entries that only have a subsection link.
// Entries without a subsection link or EPUB are removed from the result.
// completion is called on the main queue.
- (void)resolveEPUBLinksForEntries:(NSArray<OPDSEntry *> *)entries
                        completion:(void (^)(NSArray<OPDSEntry *> *resolved))completion;

// Parses an OPDS (Atom) feed. title, when not NULL, receives the feed's
// own title. Runs on the calling thread.
+ (NSArray<OPDSEntry *> *)entriesInFeedData:(NSData *)data
                                      title:(NSString **)title;

// Fills in what a list entry lacks (author, summary, cover) from the entries
// of the book's own feed.
+ (void)completeEntry:(OPDSEntry *)entry
          fromDetails:(NSArray<OPDSEntry *> *)details;

// "Austen, Jane" reads "Jane Austen"; a name with more or fewer commas is
// returned as it is, since its order cannot be told.
+ (NSString *)displayNameForAuthor:(NSString *)name;

// Download an EPUB to a temporary file and return its path via the main queue.
- (void)downloadEPUBAtURL:(NSURL *)url
               completion:(void (^)(NSString *path, NSError *error))completion;

@end
