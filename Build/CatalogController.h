/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class BWFilterFieldEditor;
@class BWIconLoader;
@class CatalogEntry;

@interface CatalogController : NSObject <NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate>
{
    NSWindow *_window;
    NSTableView *_tableView;
    NSTextField *_searchField;
    NSButton *_buildButton;
    NSButton *_copiesSourcesButton;
    NSButton *_sourcesOnlyButton;
    NSArray *_entries;
    NSArray *_filteredEntries;
    BOOL _catalogRefreshStarted;
    NSProgressIndicator *_spinner;
    NSTextField *_statusLabel;
    NSTextField *_emptyLabel;
    BWFilterFieldEditor *_searchFieldEditor;
    BWIconLoader *_iconLoader;
}

- (void)showWindow;

@end
