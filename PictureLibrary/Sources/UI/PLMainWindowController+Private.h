/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLMainWindowController_Private_h
#define PLMainWindowController_Private_h

#import "PLMainWindowController.h"
#import "PLViewState.h"
#import "PLPhotoGridView.h"
#import "PLViewerView.h"
#import "PLImporter.h"
#import "PLInfoPanel.h"
#import "PLAdjustPanel.h"
#import "PLCardImportPane.h"

@class PLPhoto;
@class PLEvent;
@class PLAlbum;
@class PLEdits;
@class PLBarView;
@class PLExporter;
@class PLSlideshow;
@class PLCameraCard;
@class PLCardWatcher;

/// A row of the source list.
@interface PLSourceItem : NSObject
@property (nonatomic, assign) PLSourceKind kind;
@property (nonatomic, copy) NSString *title;
/// A heading (LIBRARY, RECENT, ALBUMS), not a source.
@property (nonatomic, assign) BOOL group;
@property (nonatomic, strong) NSMutableArray *children;
/// Albums, smart albums and folders.
@property (nonatomic, strong) PLAlbum *album;
/// A card under DEVICES.
@property (nonatomic, strong) PLCameraCard *card;
@end

/// The source list; Delete and Backspace delete the chosen album.
@interface PLSourceListView : NSOutlineView
@end

/// A view whose origin is at the top left, for the panes.
@interface PLFlippedView : NSView
@end

@interface PLMainWindowController () <PLPhotoGridDataSource, PLPhotoGridDelegate, PLImporterDelegate,
    NSSplitViewDelegate, NSTextFieldDelegate, PLCardImportPaneDelegate>

@property (nonatomic, strong) PLLibrary *library;
@property (nonatomic, strong) PLLibraryFolder *folder;
@property (nonatomic, strong) PLThumbnailCache *thumbnails;
@property (nonatomic, strong) PLImporter *importer;
@property (nonatomic, strong) PLExporter *exporter;
@property (nonatomic, strong) NSWindow *window;

// Toolbar
@property (nonatomic, strong) NSSegmentedControl *importControl;
@property (nonatomic, strong) NSSegmentedControl *rotateControl;
@property (nonatomic, strong) NSSegmentedControl *editControl;
@property (nonatomic, strong) NSSegmentedControl *infoControl;
@property (nonatomic, strong) NSSegmentedControl *slideshowControl;
@property (nonatomic, strong) NSSegmentedControl *exportControl;
@property (nonatomic, strong) NSSearchField *searchField;

// Sources
@property (nonatomic, strong) NSSplitView *splitView;
@property (nonatomic, strong) NSView *sourcePane;
@property (nonatomic, strong) NSView *contentPane;
@property (nonatomic, strong) PLSourceListView *sourceList;
@property (nonatomic, strong) NSScrollView *sourceScroll;
/// The headings: LIBRARY, RECENT, ALBUMS, and DEVICES while a card is in.
@property (nonatomic, strong) NSMutableArray *sourceItems;
@property (nonatomic, strong) PLSourceItem *devicesGroup;
@property (nonatomic, strong) PLSourceItem *selectedSource;
@property (nonatomic, strong) NSMutableSet *openFolders;

// The open event's bar
@property (nonatomic, strong) PLBarView *eventBar;
@property (nonatomic, strong) NSButton *eventBackButton;
@property (nonatomic, strong) NSTextField *eventTitleLabel;

// The grid
@property (nonatomic, strong) NSScrollView *gridScroll;
@property (nonatomic, strong) PLPhotoGridView *grid;

// One photo large, and its tools
@property (nonatomic, strong) PLViewerView *viewer;
@property (nonatomic, strong) PLBarView *editBar;
@property (nonatomic, strong) NSButton *previousButton;
@property (nonatomic, strong) NSButton *nextButton;
@property (nonatomic, strong) NSTextField *viewerTitleLabel;
@property (nonatomic, strong) NSButton *rotateLeftButton;
@property (nonatomic, strong) NSButton *rotateRightButton;
@property (nonatomic, strong) NSButton *cropButton;
@property (nonatomic, strong) NSImageView *straightenIcon;
@property (nonatomic, strong) NSSlider *straightenSlider;
@property (nonatomic, strong) NSButton *adjustButton;
@property (nonatomic, strong) NSButton *revertButton;
@property (nonatomic, strong) NSButton *doneButton;
@property (nonatomic, strong) NSPopUpButton *cropAspectPopUp;
@property (nonatomic, strong) NSButton *cropCancelButton;
@property (nonatomic, strong) NSButton *cropApplyButton;

// Importing from cards
@property (nonatomic, strong) PLCardWatcher *cardWatcher;
@property (nonatomic, strong) PLCardImportPane *cardPane;
/// The import running is from a card: its event name and the videos
/// chosen with it, for the notice at the end.
@property (nonatomic, assign) BOOL cardImport;
@property (nonatomic, copy) NSString *cardEventName;
@property (nonatomic, assign) NSUInteger cardVideos;
/// udisksctl, when this computer has it.
@property (nonatomic, copy) NSString *ejectTool;

// The bottom bar
@property (nonatomic, strong) PLBarView *bottomBar;
@property (nonatomic, strong) NSButton *addButton;
@property (nonatomic, strong) NSButton *infoButton;
@property (nonatomic, strong) NSButton *slideshowButton;
@property (nonatomic, strong) NSTextField *statusLabel;
@property (nonatomic, strong) NSImageView *smallIcon;
@property (nonatomic, strong) NSSlider *sizeSlider;
@property (nonatomic, strong) NSImageView *largeIcon;

// What is shown
/// The source's photos before the search.
@property (nonatomic, copy) NSArray *sourcePhotos;
/// After the search: photos, or the events with photos left.
@property (nonatomic, copy) NSArray *shownPhotos;
@property (nonatomic, copy) NSArray *shownEvents;
/// Event ID -> its photos, for skimming.
@property (nonatomic, strong) NSMutableDictionary *eventPhotos;
/// Photo ID -> the grid item showing it (a photo's, or its event's).
@property (nonatomic, strong) NSMutableDictionary *itemOfPhotoID;
/// In the events source: the event whose photos are shown.
@property (nonatomic, strong) PLEvent *openEvent;
@property (nonatomic, copy) NSString *appliedSearch;

// The large view
@property (nonatomic, assign) BOOL viewing;
@property (nonatomic, copy) NSArray *viewerPhotos;
@property (nonatomic, assign) NSUInteger viewerIndex;
@property (nonatomic, assign) BOOL cropping;
/// The edits shown while straightening, adjusting or cropping, before
/// they are kept.
@property (nonatomic, strong) PLEdits *workingEdits;

// Work going on
@property (nonatomic, assign) NSUInteger importDone;
@property (nonatomic, assign) NSUInteger importTotal;
/// Replaces the status line while exporting.
@property (nonatomic, copy) NSString *progressText;

@property (nonatomic, strong) PLViewState *state;
@property (nonatomic, strong) PLInfoPanel *infoPanel;
@property (nonatomic, strong) PLAdjustPanel *adjustPanel;
@property (nonatomic, strong) PLSlideshow *slideshow;

/// The library's change notifications are gathered into one update.
@property (nonatomic, assign) BOOL reloadPending;

- (void)updateView;
- (void)reloadPhotos;
- (void)layoutContent;
/// The photos the commands act on: the one shown large, or those chosen
/// (an event's stand for its photos).
- (NSArray *)targetPhotos;
- (NSArray *)selectedPhotos;
- (NSArray *)selectedEvents;
- (PLAlbum *)selectedAlbum;
/// udisksctl is here and the card has a block device to eject.
- (BOOL)canEjectCard:(PLCameraCard *)card;

@end

@interface PLMainWindowController (Toolbar)
- (void)buildToolbarControls;
- (NSToolbar *)makeToolbar;
@end

@interface PLMainWindowController (Sources)
- (void)buildSourceList;
- (void)reloadSources;
- (void)selectSourceItem:(PLSourceItem *)item;
- (void)selectSourceKind:(PLSourceKind)kind;
- (PLSourceItem *)itemForAlbum:(PLAlbum *)album;
- (NSMenu *)sourceListMenu;
/// The cards mounted changed: DEVICES follows.
- (void)reloadDevices:(NSArray *)cards;
/// The duplicate keys of the library's photos, for importing.
- (NSSet *)knownPhotoKeys;
@end

@interface PLMainWindowController (Viewer) <PLViewerViewDelegate, PLAdjustPanelDelegate>
- (void)buildViewerIn:(NSView *)pane;
- (void)openViewerWithPhotos:(NSArray *)photos index:(NSUInteger)index;
- (void)closeViewer;
- (void)showViewerPhoto;
- (void)viewerPhotosDidChange;
- (PLPhoto *)viewerPhoto;
- (void)updateEditBar;
- (void)layoutViewerIn:(NSRect)rect;
@end

@interface PLMainWindowController (Actions)
- (void)deletePhotos:(NSArray *)photos;
- (void)editPhoto:(id)sender;
- (void)delete:(id)sender;
- (BOOL)addPhotoIDs:(NSArray *)ids toAlbum:(PLAlbum *)album;
@end

#endif /* PLMainWindowController_Private_h */
