/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLCardImportPane_h
#define PLCardImportPane_h

#import <AppKit/AppKit.h>

@class PLCardImportPane;
@class PLCameraCard;
@class PLThumbnailCache;

@protocol PLCardImportPaneDelegate <NSObject>
/// PATHS (photos) are to be imported, into an event named NAME when it
/// is not empty; VIDEOS videos were chosen too, which stay on the card.
- (void)cardPane:(PLCardImportPane *)pane importPaths:(NSArray *)paths videos:(NSUInteger)videos
       eventName:(NSString *)name;
- (void)cardPaneEject:(PLCardImportPane *)pane;
/// What is chosen or shown changed: the status line follows.
- (void)cardPaneDidChange:(PLCardImportPane *)pane;
@end

/**
 * The import view of a card: its name and Eject above, its photos and
 * videos in a grid (those in the library faded and marked), and below
 * them the event name and the import buttons.
 */
@interface PLCardImportPane : NSObject

- (instancetype)initWithThumbnails:(PLThumbnailCache *)thumbnails;

@property (nonatomic, weak) id<PLCardImportPaneDelegate> delegate;
@property (nonatomic, readonly) NSView *view;
@property (nonatomic, readonly) PLCameraCard *card;
/// Above the photos: the card's title in the source list.
@property (nonatomic, copy) NSString *title;
@property (nonatomic, assign) CGFloat thumbnailSize;
/// Eject is offered (the card can be ejected on this computer).
@property (nonatomic, assign) BOOL ejectEnabled;
/// An import runs: the buttons wait.
@property (nonatomic, assign) BOOL importing;

/// An import of IMPORTED photos ended: the buttons are back and the
/// event name is cleared for the next import.
- (void)importDidFinishWithCount:(NSUInteger)imported;
/// Shows CARD, read again; KNOWN holds the duplicate keys of the
/// library's photos.  The same card read again keeps its pictures.
- (void)showCard:(PLCameraCard *)card known:(NSSet *)known;
/// The same, running DONE once the card is read and shown.
- (void)showCard:(PLCameraCard *)card known:(NSSet *)known then:(void (^)(void))done;
- (NSUInteger)itemCount;
- (NSUInteger)selectionCount;
- (NSString *)statusLine;
- (void)layoutInRect:(NSRect)rect;

@end

#endif /* PLCardImportPane_h */
