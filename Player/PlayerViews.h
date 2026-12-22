/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PlayerViews_h
#define PlayerViews_h

#import <AppKit/AppKit.h>

/**
 * What the player window's content view hands to its controller: dropped
 * files and the keys that work anywhere in the window.
 */
@protocol PlayerContentViewController <NSObject>
- (void)handleDroppedFiles:(NSArray *)paths;
/// Returns NO if the key is not one of the player's keys.
- (BOOL)handleKeyDown:(NSEvent *)event;
- (void)contentViewDragEntered:(BOOL)entered;
@end

/// Content view of the player window: accepts dropped files and the
/// player's keys (Space, arrows, Escape) wherever the focus is.
@interface PlayerContentView : NSView
{
    id<PlayerContentViewController> _controller;   // not retained
    BOOL _blackBackground;
}
/// Black behind the picture in full screen instead of the window colour.
- (void)setBlackBackground:(BOOL)black;
- (instancetype)initWithFrame:(NSRect)frame
                   controller:(id<PlayerContentViewController>)controller;
@end

/// Shows decoded RGBA video frames, scaled to fit with black bars.
@interface VideoRenderView : NSView
{
    NSBitmapImageRep *_rep;
}
- (void)setFrameData:(NSData *)data width:(int)width height:(int)height;
- (void)clear;
@end


/// A one-line label that shortens text too long for it in the middle, so
/// the start and the end of a title stay readable.
NSTextField *PlayerMakeLabel(NSFont *font);

/// The height LABEL needs to show all of its text, wrapped, WIDTH wide;
/// even, so what follows it stays on the 2 px grid.
CGFloat PlayerLabelHeight(NSTextField *label, CGFloat width);

/// A push button METRICS_BUTTON_HEIGHT high, its title METRICS_SPACE_24
/// from each side and at least METRICS_BUTTON_MIN_WIDTH wide.
NSButton *PlayerMakePushButton(NSString *title);

/// Makes a pop-up button wide enough for its longest item, and at least
/// MINWIDTH, METRICS_BUTTON_HEIGHT high.
void PlayerFitPopUp(NSPopUpButton *popUp, CGFloat minWidth);

/// Puts a dialog where an alert comes down: centered on OVER (the screen
/// without it), a little below its top.
void PlayerPlaceDialog(NSWindow *dialog, NSWindow *over);

/// A seek bar: a track with a playhead at the current time and small tick
/// marks for chapters. Click or drag anywhere to scrub; -action fires once
/// the mouse goes up, the same "seek once, not while dragging" rule
/// PlayerController's plain time slider uses.
///
/// Plain NSView, not NSControl: a bare NSControl subclass gets a plain
/// NSCell by default, which does not support target/action and raises
/// NSInternalInconsistencyException ("attempt to set a target in an
/// NSCell") the moment -setTarget: is called - nothing else here uses a
/// cell, so target/action/enabled are just ivars.
@interface PlayerTimelineView : NSView
{
    NSTimeInterval _duration;
    NSTimeInterval _currentTime;
    NSArray *_chapterTimes;    // NSNumber seconds, ascending, parallel to _chapterTitles
    NSArray *_chapterTitles;   // NSString, parallel to _chapterTimes
    id _target;
    SEL _action;
    BOOL _enabled;
}
@property (nonatomic, assign) id target;
@property (nonatomic, assign) SEL action;
@property (nonatomic, assign, getter=isEnabled) BOOL enabled;
@property (nonatomic, readonly) NSTimeInterval currentTime;
- (void)setDuration:(NSTimeInterval)duration;
- (void)setCurrentTime:(NSTimeInterval)seconds;
/// Chapter tick marks; times (seconds) and titles (shown as a tooltip when
/// hovering a mark) in the same order. Either nil, or both the same
/// length; nil/empty draws no marks.
- (void)setChapterTimes:(NSArray *)times titles:(NSArray *)titles;
@end

/// A table whose context menu acts on the row right-clicked: that row is
/// chosen and kept in -menuRow; no menu shows below the rows.
@interface PlayerContextTableView : NSTableView
{
    NSInteger _menuRow;
    NSInteger _pendingRow;     // to show once the list has a size
}
/// The row of the last context menu, -1 if none.
@property (nonatomic, readonly) NSInteger menuRow;
/// Scrolls so that the whole row is in view, none of it under the header
/// or past the edge; asked before the list is laid out, once it is.
- (void)showRowFully:(NSInteger)row;
@end

/// Text with a thin bar below it of how much of something is done, such as
/// the time left of an audiobook and how much of it is heard.
@interface PlayerProgressCell : NSTextFieldCell
{
    double _progress;
    BOOL _onSelection;
}
/// 0 to 1.
@property (nonatomic, assign) double progress;
/// Drawn on a selected row: the bar is drawn light, as the text is.
@property (nonatomic, assign) BOOL onSelection;
/// Where the bar goes in a cell of this frame.
- (NSRect)barRectForFrame:(NSRect)frame flipped:(BOOL)flipped;
@end

/// Lays out the Volume: label, the volume slider and the Mute checkbox as
/// one group centered on midX, the slider's top at y + its height.
void PlayerLayoutVolumeRow(NSTextField *label, NSSlider *slider, NSButton *mute,
                           CGFloat sliderWidth, CGFloat midX, CGFloat y);

/// The frame for a view drawn in an X subwindow of its own, such as the
/// carousel's: X refuses a window of no size, so one hidden or of no size
/// is parked as a single pixel outside the window instead.
NSRect PlayerSubwindowFrame(NSRect frame, BOOL hidden);

/// Asks the window manager to show the window full screen (above the menu
/// bar and the Dock, without titlebar) or to bring it back; the window
/// manager restores the previous frame itself.
void PlayerSetWindowFullScreen(NSWindow *window, BOOL fullScreen);

/// _WM_SHAPE_PATH value (32-bit integers) for a window whose bottom edge
/// curves down towards the middle, `depth` pixels higher at the sides, with
/// the bottom corners rounded by `radius` pixels.
NSData *PlayerBottomCurveShapePath(CGFloat depth, CGFloat radius);




/// Asks the window manager for this outline on the window (nil: none).
/// Does nothing when the window manager does not draw outlines.
void PlayerSetWindowShapePath(NSWindow *window, NSData *path);

/// The player window: its bottom edge curves down towards the middle, drawn
/// by the window manager when it supports window outlines (_WM_SHAPE_PATH).
/// Its saved frame includes the toolbar, which comes and goes with the
/// screen inside the same frame.
@interface PlayerWindow : NSWindow
{
    CGFloat _bottomCurveDepth;
    CGFloat _bottomCornerRadius;
}
/// How much higher the bottom edge is at the sides than in the middle, and
/// how round its corners are, in points; depth 0 makes the window a plain
/// rectangle.
- (void)setBottomCurveDepth:(CGFloat)depth cornerRadius:(CGFloat)radius;
@end

#endif /* PlayerViews_h */
