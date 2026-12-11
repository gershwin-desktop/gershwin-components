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
