/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "BTCatalog.h"
#import "BTCatalogStore.h"
#import "BTProgramDescriptions.h"
#import "BTSizeLookup.h"

@class BTListController;
@class BTListFilter;
@class BTListNames;
@class BTNativePrograms;
@class BWFilterFieldEditor;

@protocol BTListControllerDelegate <NSObject>
/** Return, a double-click or the Install button. */
- (void)listController:(BTListController *)controller install:(BTCatalogEntry *)entry;
/** The Open... button. */
- (void)listControllerOpenFile:(BTListController *)controller;
/** The person closed the window. */
- (void)listControllerDidClose:(BTListController *)controller;
@end

/** The window with the programs that can be installed; typing filters them. */
@interface BTListController : NSObject <NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate,
    BTProgramDescriptionsDelegate, BTSizeLookupDelegate>
{
    id<BTListControllerDelegate> _delegate;
    BTCatalogStore *_store;
    BTProgramDescriptions *_descriptions;
    BTSizeLookup *_sizes;
    NSArray *_failedIdentifiers;
    BTListFilter *_filter;
    BTListNames *_names;
    BTNativePrograms *_natives;
    NSString *_nativePath;
    /* What the table shows, and the text it was filtered with. */
    NSArray *_shown;
    NSString *_filterText;
    /* Why there is no newer list, or nil. */
    NSError *_problem;
    BOOL _isLoading;
    BOOL _hasAppGarden;

    NSWindow *_window;
    NSTextField *_filterField;
    BWFilterFieldEditor *_filterEditor;
    NSTableView *_table;
    NSTextField *_messageTitle;
    NSTextField *_messageText;
    NSProgressIndicator *_spinner;
    NSTextField *_statusLabel;
    NSTextField *_sizeLabel;
    NSButton *_retryButton;
    NSButton *_openButton;
    NSButton *_installButton;
}

/** The list in the user's Library/Caches/Bottler; the finder may be nil. */
- (id)initWithSizeFinder:(BTSizeFinder)finder;
/** Another list and folder, for tests; hasAppGarden: whether to name it. */
- (id)initWithStore:(BTCatalogStore *)store descriptionsPath:(NSString *)path
         nativePath:(NSString *)nativePath hasAppGarden:(BOOL)hasAppGarden sizeFinder:(BTSizeFinder)finder;

/** Not retained. */
@property (nonatomic, assign) id<BTListControllerDelegate> delegate;

/** Shows the list that is there already and gets the newest in the background. */
- (void)showWindow;
/** Programs that did not work in our tests; the line below the list says so. */
@property (nonatomic, copy) NSArray *failedIdentifiers;
/** After an installation: less has to be downloaded for the next one. */
- (void)forgetSizes;

@end
