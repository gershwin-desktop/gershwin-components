/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLLayout_h
#define SLLayout_h

#import <AppKit/AppKit.h>
#import "AppearanceMetrics.h"

/**
 * Controls made and placed by the appearance metrics, shared by the
 * application's windows and dialogs.
 */

/// A push button METRICS_BUTTON_HEIGHT high, wide enough for its title
/// with METRICS_SPACE_24 on each side, and at least METRICS_BUTTON_MIN_WIDTH.
NSButton *SLMakePushButton(NSString *title, id target, SEL action);

/// Places push buttons in a row at the lower right of a view WIDTH wide,
/// METRICS_CONTENT_BOTTOM_MARGIN from its bottom (in unflipped
/// coordinates), METRICS_BUTTON_HORIZ_INTERSPACE apart.  BUTTONS run in
/// the preferred order: alternate, Cancel, default; the last is at the
/// right.
void SLPlaceButtonsAtLowerRight(NSArray *buttons, CGFloat width);

/// A label that cannot be edited or selected, in FONT (the system font
/// when nil), wrapping when it is given a width.
NSTextField *SLMakeLabel(NSString *text, NSFont *font);

/// The height LABEL needs to show all of its text WIDTH wide.
CGFloat SLLabelHeight(NSTextField *label, CGFloat width);

/// A checkbox (or radio button) METRICS_RADIO_BUTTON_SIZE high, its title
/// next to the box; rows of them go METRICS_RADIO_BUTTON_LINE_SPACING apart.
NSButton *SLMakeCheckbox(NSString *title, id target, SEL action);

/**
 * A pane laid out from the top down, one row under the other, such as a
 * tab of a settings window.  Rows start MARGIN from the left and keep
 * MARGIN free on the right; -finish makes the view as tall as its rows
 * plus MARGIN below them.
 */
/// Gives WINDOW a content area of SIZE, keeping its top left corner where
/// a remembered frame put it: the layout decides the size, not a frame
/// saved by an older layout.
void SLFitWindowKeepingPlace(NSWindow *window, NSSize size);

/// A pop-up button METRICS_BUTTON_HEIGHT high and WIDTH wide with TITLES.
NSPopUpButton *SLMakePopUp(NSArray *titles, CGFloat width, id target, SEL action);

/// Widens POPUP where its longest title would be cut, as German titles
/// can be; never narrows it.
void SLFitPopUpToTitles(NSPopUpButton *popUp);

/// A tab view whose tabs are titled TITLES and show PANES, sized so the
/// tallest and widest pane fits inside it.
NSTabView *SLMakeTabView(NSArray *titles, NSArray *panes);

@interface SLFormView : NSView

- (instancetype)initWithWidth:(CGFloat)width margin:(CGFloat)margin;

/// The width a row has between the margins.
@property (nonatomic, readonly) CGFloat rowWidth;
/// The top of the next row, from the top of the view.
@property (nonatomic) CGFloat y;
/// When not 0, the labels of -addLabel:controls: are right-aligned in a
/// column this wide, so the controls of several rows line up.
@property (nonatomic) CGFloat labelWidth;

/// Where VIEW starts, from the left margin, for lining rows up with it.
- (CGFloat)xOf:(NSView *)view;

/// Leaves SPACE free before the next row.
- (void)addSpace:(CGFloat)space;

/// Places VIEW at X from the left margin as the next row, at its own size.
- (void)addView:(NSView *)view x:(CGFloat)x;

/// A label and, METRICS_SPACE_8 to its right, CONTROLS
/// METRICS_SPACE_12 apart, centered on one line.  Returns the label.
- (NSTextField *)addLabel:(NSString *)text controls:(NSArray *)controls;

/// Informative text in the small system font under the row above, from X.
- (NSTextField *)addNote:(NSString *)text x:(CGFloat)x;

/// Sets the view's height to fit its rows; returns it.
- (CGFloat)finish;

@end

#endif /* SLLayout_h */
