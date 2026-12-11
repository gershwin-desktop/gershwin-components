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

/* Toolbar glyphs that the system has no image for. */
typedef enum
{
  PVIconSidebar,
  PVIconRotate,
  PVIconSlideshow,
  PVIconExport
} PVIcon;

@interface PVStyle : NSObject
+ (NSColor *) bar;		/* the toolbar and the status bar */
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
/* A system image by name, nil when the system has none. */
+ (NSImage *) systemImage: (NSString *)name;

+ (NSFont *) fontOfSize: (CGFloat)size bold: (BOOL)bold;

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

/* Spacing in the Info, Export and password panels: the theme's
   AppearanceMetrics.h, so they line up with every other window. */
#define PVSideMargin 24.0	/* METRICS_CONTENT_SIDE_MARGIN */
#define PVTopMargin 15.0	/* METRICS_CONTENT_TOP_MARGIN */
#define PVBottomMargin 20.0	/* METRICS_CONTENT_BOTTOM_MARGIN */
#define PVPushWidth 100.0	/* METRICS_BUTTON_MIN_WIDTH */
#define PVPushHeight 20.0	/* METRICS_BUTTON_HEIGHT */
#define PVPushGap 12.0		/* METRICS_BUTTON_HORIZ_INTERSPACE */
#define PVFieldHeight 22.0	/* METRICS_TEXT_INPUT_FIELD_HEIGHT */
#define PVLabelGap 8.0		/* METRICS_SPACE_8: a control and its label */
#define PVStackGap 16.0		/* METRICS_SPACE_16: two controls stacked */
#define PVGroupGap 20.0		/* METRICS_SPACE_20: two groups */
#define PVAlertIcon 64.0	/* METRICS_ICON_SIDE */
#define PVAlertInset 24.0	/* METRICS_ICON_LEFT, METRICS_ICON_TOP */
#define PVAlertTextLeft 104.0	/* METRICS_TEXT_LEFT */
#define PVTextFontSize 13.0	/* METRICS_FONT_SYSTEM_REGULAR_13 */
#define PVSmallFontSize 11.0	/* METRICS_FONT_SYSTEM_REGULAR_11 */

#endif
