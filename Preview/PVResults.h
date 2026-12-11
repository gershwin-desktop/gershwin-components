/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * PVResultsView: the matches of a search in a PDF, listed in the sidebar
 * while the search lasts, each with its page and the words around it,
 * so the person can see which match is the one wanted before going
 * there.
 */

#ifndef _PV_RESULTS_H_
#define _PV_RESULTS_H_

#import <AppKit/AppKit.h>

@protocol PVResultsOwner
- (NSUInteger) resultsCount;
- (NSString *) resultsPageLabel: (NSUInteger)index;
/* The words around the match, and where the match is in them. Asked
   only for the rows drawn, since finding them reads the page's text. */
- (NSString *) resultsContext: (NSUInteger)index match: (NSRange *)match;
- (void) resultsChose: (NSUInteger)index;
@end

@interface PVResultsView : NSView
- (id) initWithFrame: (NSRect)frame owner: (id<PVResultsOwner>)owner;
/* The matches changed, or the view changed size. */
- (void) reload;
/* Marks the match shown, -1 for none. */
- (void) setCurrent: (NSInteger)index;
@end

#endif
