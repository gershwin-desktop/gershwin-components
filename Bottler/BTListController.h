/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "BTCatalog.h"

@class BTListController;

@protocol BTListControllerDelegate <NSObject>
/** Return, a double-click or the Install button. */
- (void)listController:(BTListController *)controller install:(BTCatalogEntry *)entry;
/** The Open... button. */
- (void)listControllerOpenFile:(BTListController *)controller;
/** The person closed the window. */
- (void)listControllerDidClose:(BTListController *)controller;
@end

/** The window with the programs that can be installed; typing filters them. */
@interface BTListController : NSObject <NSWindowDelegate>
{
    id<BTListControllerDelegate> _delegate;
}

/** Not retained. */
@property (nonatomic, assign) id<BTListControllerDelegate> delegate;

/** Shows the list that is there already and gets the newest in the background. */
- (void)showWindow;

@end
