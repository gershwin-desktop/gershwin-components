/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class AGCatalog;
@class AGApp;

// Answers "what matches what the user just typed", scoped to one category.
// Deliberately a linear scan, but over texts prepared once: folding them for
// every key costs far more than the search, with a large catalog too much to
// type fluently. Preparing takes a moment, so build the index of a large
// catalog on a background thread. A description that arrives after that
// (AGAppDidGetDetailsNotification) is not searched.
@interface AGSearchIndex : NSObject

- (instancetype)initWithCatalog:(AGCatalog *)catalog;

// The category is either the raw feed name ("Game") or the display name the
// sidebar shows ("Games"); nil searches the whole catalog. An empty query
// returns that scope in catalog order, and so are matches of the same rank:
// first those with every term at the start of a word of the name, then those
// with every term in the name, then the others. Applications of an
// AGAppSource follow after all matches of the catalog's own.
- (NSArray<AGApp *> *)appsMatchingQuery:(NSString *)query inCategory:(NSString *)categoryOrNil;

@end
