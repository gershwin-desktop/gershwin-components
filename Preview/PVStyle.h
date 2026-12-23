/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * PVStyle: where Preview's colors, fonts and glyphs come from. The theme
 * draws the window and the standard controls; the views Preview draws
 * itself (the sidebar, the status bar, the area behind the pages) take
 * the system's colors, so they follow the theme like every other
 * window. Only the area behind the pages is a fixed neutral gray, the
 * classic backdrop that lets white pages stand out.
 */

#ifndef _PV_STYLE_H_
#define _PV_STYLE_H_

#import <AppKit/AppKit.h>
#import "AppearanceMetrics.h"

// Preview's own metrics, so that its layouts take every number from a
// name.  They are kept here, so that the copy of AppearanceMetrics.h
// stays the theme's unchanged.
//
// Pop-up buttons shall be 20px high, like push buttons.
static const float METRICS_POPUP_BUTTON_HEIGHT = 20.0;
// Sliders shall be 20px high, so they line up with push and pop-up buttons.
static const float METRICS_SLIDER_HEIGHT = 20.0;
// Fields for a short number (a page number) shall be 64px wide.
static const float METRICS_NUMBER_FIELD_WIDTH = 64.0;
// Rows of read-only label and value pairs (an Info window) shall be spaced
// 20px baseline to baseline, as checkboxes and radio buttons are.
static const float METRICS_INFO_ROW_SPACING = 20.0;
// Toolbar: the window's NSToolbar, drawn by the theme. Its controls are
// text-field high (22px); the toolbar itself puts 20px between items and
// 10px between them and the window sides. A text that belongs to a control
// (the zoom, the match count) shares its item, 8px from it. The toolbar is
// 41px high, which the first size of a window allows for.
static const float METRICS_TOOLBAR_HEIGHT = 41.0;
// Each segment of a toolbar segmented control shall be 30px wide.
static const float METRICS_TOOLBAR_SEGMENT_WIDTH = 30.0;
// A toolbar search field shall be 180px wide, and no narrower than 120px
// when the window is.
static const float METRICS_TOOLBAR_SEARCH_WIDTH = 180.0;
static const float METRICS_TOOLBAR_SEARCH_MIN_WIDTH = 120.0;
// A count beside its control (the matches found) shall keep at least 40px.
static const float METRICS_TOOLBAR_COUNT_MIN_WIDTH = 40.0;
// A viewer window shall be no narrower than its default toolbar items with
// the search field at its narrowest (measured: 700px) and no lower than
// 360px.
static const float METRICS_VIEWER_MIN_WIDTH = 700.0;
static const float METRICS_VIEWER_MIN_HEIGHT = 360.0;

/* Toolbar glyphs, all drawn here in one color so the toolbar is
   monochrome: the system's own images (the blue info badge, the arrows)
   come in colors and styles of their own. */
typedef enum
{
  PVIconSidebar,
  PVIconRotate,
  PVIconSlideshow,
  PVIconExport,
  PVIconInfo,
  PVIconZoomOut,
  PVIconZoomIn,
  PVIconPrevious,
  PVIconNext
} PVIcon;

@interface PVStyle : NSObject
+ (NSColor *) bar;		/* the status bar */
+ (NSColor *) sidebar;
+ (NSColor *) backdrop;		/* behind the picture or the pages */
+ (NSColor *) line;
+ (NSColor *) text;
+ (NSColor *) dim;
+ (NSColor *) faint;
/* A chosen row: the theme's selection while the list has the keyboard
   in the key window (active), its gray one otherwise. */
+ (NSColor *) selectionActive: (BOOL)active;
+ (NSColor *) selectedTextActive: (BOOL)active;
/* Over a page: chosen text, and search matches. */
+ (NSColor *) textSelection;
+ (NSColor *) match: (BOOL)current;

/* 16 x 16, in the control text color. */
+ (NSImage *) icon: (PVIcon)icon;

/* Text in a flipped view, its top left at point. */
+ (void) drawText: (NSString *)s at: (NSPoint)point font: (NSFont *)font
            color: (NSColor *)color;
+ (NSSize) sizeOfText: (NSString *)s font: (NSFont *)font;
/* Text cut with an ellipsis to fit width. */
+ (NSString *) text: (NSString *)s fitting: (CGFloat)width
               font: (NSFont *)font;

/* Draws image into rect the right way up in a flipped view. */
+ (void) drawImage: (NSImage *)image inRect: (NSRect)rect;

/* "Zero KB", "412 KB", "3.8 MB". */
+ (NSString *) sizeString: (long long)bytes;
@end

/* Dialog layout. Every size and gap comes from AppearanceMetrics.h; these
   only measure text and place the standard controls by its rules. */
@interface PVStyle (Layout)
/* How tall a one-line label in font is. */
+ (CGFloat) lineHeight: (NSFont *)font;
/* How wide the widest of the strings is in font. */
+ (CGFloat) widthOfWidest: (NSArray *)strings font: (NSFont *)font;
/* A read-only label. */
+ (NSTextField *) label: (NSString *)s font: (NSFont *)font
                  color: (NSColor *)color
              alignment: (NSTextAlignment)alignment;
/* A push button: 20 high and at least 100 wide, wider when its title
   needs it. */
+ (NSButton *) pushButton: (NSString *)title target: (id)target
                   action: (SEL)action key: (NSString *)key;
/* Places push buttons at the lower right of view, default first and
   then leftward (Cancel, then any alternate), 12 apart. */
+ (void) placeButtons: (NSArray *)buttons inView: (NSView *)view;
/* What the buttons need across, margins included. */
+ (CGFloat) widthOfButtons: (NSArray *)buttons;
@end

#endif
