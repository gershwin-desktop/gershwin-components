/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLLayout_h
#define SLLayout_h

#import <AppKit/AppKit.h>
#import "AppearanceMetrics.h"

// SoundLibrary's own metrics: values the rules of AppearanceMetrics.h imply
// but do not name.  They are kept here, so that the copy of that file
// stays the theme's unchanged.
//
// Where a checkbox's or radio button's title starts, from the left of
// the control: the box and the gap the cell leaves after it.  Notes under
// a checkbox line up with its title.
static const float METRICS_CHECKBOX_TITLE_INDENT = 20.0;
// Between a control and the informative text under it, set in the small
// system font, which belongs to the control rather than to the next group
static const float METRICS_NOTE_GAP = 2.0;
// Sliders and the pop-up buttons beside push buttons share their height
static const float METRICS_SLIDER_HEIGHT = 20.0;
// Bevel buttons showing an icon, as in a window's bottom bar: as high as
// a text field, a little wider than high, and the icon they show
static const float METRICS_BEVEL_BUTTON_HEIGHT = 22.0;
static const float METRICS_BEVEL_BUTTON_WIDTH = 28.0;
static const float METRICS_BEVEL_ICON_SIDE = 14.0;
// Rows of lists and tables: in the small system font, and in the system font
static const float METRICS_SMALL_ROW_HEIGHT = 17.0;
static const float METRICS_ROW_HEIGHT = 20.0;
// The label font, emphasized: headings of groups in a source list, and
// names under pictures where little room is left
#define METRICS_FONT_LABEL_BOLD_10 ([NSFont boldSystemFontOfSize: 10])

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
