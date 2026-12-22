/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "AppearanceMetrics.h"

/* Width of the forms of the item editor, the inspector and the password
 * panel: as wide as an alert, the width the theme builds every alert
 * from.  METRICS_WIN_MIN_WIDTH is no such width: it is only a few points,
 * so that a user can shrink any window. */
#define KC_FORM_WIDTH METRICS_ALERT_MIN_WIDTH

/* Label column width of the forms in the panels. */
extern const CGFloat KCFormLabelWidth;

/* Control factories shared by the windows and panels, so every one of them
 * gets the same fonts, heights and bezels. Frames are set by the caller's
 * layout code. */
NSTextField *KCMakeLabel(NSString *text);
NSTextField *KCMakeWrappingLabel(NSString *text);
NSTextField *KCMakeField(BOOL secure);
NSButton *KCMakeButton(NSString *title, id target, SEL action);
NSButton *KCMakeCheckbox(NSString *title, id target, SEL action);

/* Width for a push button: its title plus padding, never below the
 * HIG minimum. */
CGFloat KCButtonWidth(NSButton *button);

/* Places buttons right-aligned in a row, rightmost first in the array
 * order (default button first), and returns the leftmost x used. */
CGFloat KCLayoutButtonRow(NSArray *buttons, CGFloat right, CGFloat y);

/* Lays out form rows top-down starting below top: a right-aligned label
 * and a control that fills the rest of the width. rows holds pairs of
 * (label text, control). Returns the y of the lowest row's bottom edge. */
CGFloat KCLayoutFormRows(NSView *content, NSArray *rows, CGFloat top, CGFloat width);

/* Height KCLayoutFormRows uses for n rows. */
CGFloat KCFormHeight(NSUInteger rows);

/* Room an error line takes below a form while it is shown. */
extern const CGFloat KCFormErrorHeight;

/* Shows message in the form's error line, or hides the line for nil or an
 * empty message. The window grows at the bottom while the line is shown,
 * so a form without an error keeps the usual space above its buttons. The
 * label must start hidden, KCFormErrorHeight below the lowest field. */
void KCSetFormError(NSTextField *label, NSString *message);

/* Height a wrapping label needs at a given width. */
CGFloat KCWrappedHeight(NSTextField *label, CGFloat width);

/* Table that says in gray, centered in its visible area, why it is empty
 * (no keychain, keychain locked, nothing matches). */
@interface KCHintTableView : NSTableView
@property (nonatomic, copy) NSString *hint;
@end
