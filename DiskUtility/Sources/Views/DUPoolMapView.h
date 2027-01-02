/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class DUOperationLogView;
@class DUPoolMapView;
@class DUStorageManager;
@class DUStorageObject;
@class DUZFSAction;
@class DUZFSPool;
@class DUZFSVolume;

// One block of the bar: a volume, or the free space (identifier nil).
@interface DUPoolMapSegment : NSObject
@property (nonatomic, copy, readonly) NSString *identifier;
@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, readonly) unsigned long long ownBytes;
@property (nonatomic, readonly) unsigned long long snapshotBytes;
// Space set aside for the volume that it does not use yet.
@property (nonatomic, readonly) unsigned long long reserveBytes;
@property (nonatomic, readonly) NSRect rect;
@property (nonatomic, readonly) NSRect snapshotRect;
@property (nonatomic, readonly) NSRect reserveRect;
@end

@protocol DUPoolMapViewDelegate <NSObject>
- (void)poolMapView:(DUPoolMapView *)sender
    didSelectVolumeWithIdentifier:(NSString *)identifier;
@end

// How the volumes of a pool share its space.
@interface DUPoolMapView : NSView
@property (nonatomic, weak) id<DUPoolMapViewDelegate> delegate;
@property (nonatomic, strong) DUZFSPool *pool;
@property (nonatomic, copy) NSString *selectedIdentifier;
// Left to right; the rects always add up to the width of the bar.
- (NSArray<DUPoolMapSegment *> *)segments;
- (NSRect)barRect;
@end

// The volumes of a pool, nested ones after the one holding them, and how deep
// each one sits.
NSArray<DUZFSVolume *> *DUZFSVolumesOfObject(DUStorageObject *object);
NSUInteger DUZFSDepthOfVolume(DUZFSVolume *volume);

#pragma mark - Parts the ZFS tabs share

NSTextField *DUZFSLabel(NSString *text);
// Several lines, wrapped; DUZFSTextHeight measures them for a width.
NSTextField *DUZFSNote(NSString *text);
CGFloat DUZFSTextHeight(NSTextField *note, CGFloat width);
NSButton *DUZFSButton(NSString *title, id target, SEL action);
NSButton *DUZFSSmallButton(NSString *title, id target, SEL action);
// Sets a new title and keeps the button wide enough for it.
void DUZFSSetButtonTitle(NSButton *button, NSString *title);
NSString *DUZFSSize(unsigned long long bytes);
// An entry that stays one of its own even when two have the same title.
void DUZFSAddChoice(NSPopUpButton *popup, NSString *title);
// Each column: identifier, title, share of the width.
NSTableView *DUZFSTable(NSArray<NSArray *> *columns,
                        id<NSTableViewDataSource, NSTableViewDelegate> owner,
                        NSScrollView **scrollView);
void DUZFSFitColumns(NSTableView *table, NSArray<NSArray *> *columns);
// Lays buttons out from the bottom: `right` in the lower right corner, the
// `left` ones from the left, on rows above when they do not fit beside it.
// Returns the top of the highest row.
CGFloat DUZFSLayoutButtons(NSArray<NSButton *> *left, NSButton *right,
                           CGFloat width);
// YES only when the user chose `action`; Cancel is the default button.
BOOL DUZFSConfirm(NSString *title, NSString *message, NSString *action);

// Runs ZFS commands for one tab: log lines, busy state, error alerts.
@interface DUZFSRunner : NSObject
@property (nonatomic, readonly, getter=isRunning) BOOL running;
// Called whenever running changes.
@property (nonatomic, copy) void (^stateChanged)(void);
- (instancetype)initWithStorageManager:(DUStorageManager *)manager
                               logView:(DUOperationLogView *)logView;
- (void)run:(DUZFSAction *)action;
// handled returns YES when it dealt with the error itself, so no alert.
- (void)run:(DUZFSAction *)action
     handled:(BOOL (^)(NSError *error))handled
  completion:(void (^)(NSError *error))completion;
@end

typedef NS_ENUM(NSInteger, DUFormPanelResult) {
    DUFormPanelCancel = 0,
    DUFormPanelOK,
    DUFormPanelExtra,
};

// A small modal panel of labeled rows with Cancel and one default button.
@interface DUFormPanel : NSObject
- (instancetype)initWithTitle:(NSString *)title;
- (void)addNote:(NSString *)text;
- (NSTextField *)addFieldWithLabel:(NSString *)label value:(NSString *)value;
- (NSSecureTextField *)addSecureFieldWithLabel:(NSString *)label;
- (NSPopUpButton *)addPopUpWithLabel:(NSString *)label;
// A short number field with a popup of units beside it.
- (NSTextField *)addSizeFieldWithLabel:(NSString *)label
                                 bytes:(unsigned long long)bytes
                                 units:(NSPopUpButton **)units;
- (NSButton *)addCheckbox:(NSString *)title checked:(BOOL)checked;
// The radio buttons of one panel exclude each other.
- (NSButton *)addRadio:(NSString *)title;
@property (nonatomic, copy) void (^radioChanged)(void);
- (void)addExtraButton:(NSString *)title;
// A sentence about what is wrong keeps the panel open and shows it.
@property (nonatomic, copy) NSString *(^validate)(void);
- (DUFormPanelResult)runWithButton:(NSString *)title;
@end

// Bytes typed into a size field; NO when it is not a number. Empty is 0.
BOOL DUZFSBytesFromField(NSTextField *field, NSPopUpButton *units,
                         unsigned long long *bytes);
