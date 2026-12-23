/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTCatalog.h"
#import "BTDownloadSize.h"

@class BTSizeLookup;

/** Asks the servers; nil when the program cannot be looked up.  On any thread. */
typedef BTDownloadSize *(^BTSizeFinder)(BTCatalogEntry *entry);

@protocol BTSizeLookupDelegate <NSObject>
/** On the main thread; the wish may be for another program by now. */
- (void)sizeLookupDidFindSize:(BTSizeLookup *)lookup;
@end

/** Finds the download sizes of programs in the background, one at a time. */
@interface BTSizeLookup : NSObject
{
    BTSizeFinder _finder;
    NSMutableDictionary *_sizes;
    BTCatalogEntry *_wish;
    BOOL _isWorking;
    id<BTSizeLookupDelegate> _delegate;
}

- (id)initWithFinder:(BTSizeFinder)finder;
/** Not retained; set it on the main thread. */
@property (nonatomic, assign) id<BTSizeLookupDelegate> delegate;

/** nil when it is not known yet. */
- (BTDownloadSize *)sizeForEntry:(BTCatalogEntry *)entry;
/** Forgets the wish before, unless that is being looked up already; nil for none. */
- (void)wishForEntry:(BTCatalogEntry *)entry;
/** After an installation less is missing. */
- (void)forgetSizes;

@end
