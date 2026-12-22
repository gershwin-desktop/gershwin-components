/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Storage's own measures, colors and icons.  Every measure is built
 * from the desktop's AppearanceMetrics.h so that Storage lines up with
 * the other applications; the few that are Storage's own (the size of
 * the window, the sidebar, a disk's row) are named here once.
 */

#import <AppKit/AppKit.h>
#import "AppearanceMetrics.h"
#include "STKind.h"

/* Storage's windows are sized from a width of five standard buttons, the
 * classic width of a small document window.  METRICS_WIN_MIN_WIDTH does
 * not give one: it is only a few points, so that a user can shrink any
 * window, and leaves the initial sizes and minima to each application. */
#define ST_WINDOW_UNIT (METRICS_BUTTON_MIN_WIDTH * 5.0f)

/* The window opens at a size that shows list, treemap and sidebar side
 * by side. */
#define ST_WINDOW_WIDTH (ST_WINDOW_UNIT * 2.0f)
#define ST_WINDOW_HEIGHT (ST_WINDOW_UNIT * 1.32f)
/* At its smallest the window still shows the sidebar and every column
 * of the list whole, with room for names. */
#define ST_NAME_COLUMN_MIN_WIDTH (METRICS_BUTTON_MIN_WIDTH * 1.5f)
#define ST_WINDOW_MIN_WIDTH                                                                                      \
    (ST_SIDEBAR_WIDTH + ST_NAME_COLUMN_MIN_WIDTH + ST_SIZE_COLUMN_WIDTH + ST_SHARE_COLUMN_WIDTH              \
     + ST_DATE_COLUMN_WIDTH + METRICS_SCROLLBAR_WIDTH + METRICS_SPACE_24)
#define ST_WINDOW_MIN_HEIGHT (ST_WINDOW_UNIT)

/* The sidebar is as wide as two and a half standard buttons. */
#define ST_SIDEBAR_WIDTH (METRICS_BUTTON_MIN_WIDTH * 2.5f)

/* The sidebar's contents keep the window's side margin toward the
 * window's edge, lining up with the controls of the bars above and
 * below, and a control's spacing toward the list beside it. */
#define ST_SIDEBAR_LEADING (METRICS_CONTENT_SIDE_MARGIN)
#define ST_SIDEBAR_TRAILING (METRICS_SPACE_12)
/* The sidebar's sizes are in the small font, so their column is
 * narrower than the list's. */
#define ST_SIDEBAR_SIZE_COLUMN_WIDTH (ST_SIZE_COLUMN_WIDTH * 0.8f)

/* Disk capacity bars: a little slimmer than a small button, and a whole
 * number of points on the 2 px grid the spacing rules keep, so their
 * edges and the hairline around them fall on pixels. */
#define ST_CAPACITY_BAR_HEIGHT (METRICS_SPACE_12)
#define ST_DISKS_WIDTH (ST_WINDOW_UNIT * 1.3f)

/* List rows hold a small file icon and one line of the system font. */
#define ST_ROW_HEIGHT (METRICS_BUTTON_HEIGHT)
#define ST_LIST_ICON_SIDE (METRICS_RADIO_BUTTON_SIZE - 2.0f)
#define ST_SHARE_BAR_HEIGHT (METRICS_SPACE_8)

/* List columns, in standard button widths. */
#define ST_SIZE_COLUMN_WIDTH (METRICS_BUTTON_MIN_WIDTH * 0.8f)
#define ST_SHARE_COLUMN_WIDTH (METRICS_BUTTON_MIN_WIDTH)
#define ST_DATE_COLUMN_WIDTH (METRICS_BUTTON_MIN_WIDTH * 1.3f)

/* Dividers between the panes are hairlines, like the list's grid. */
#define ST_DIVIDER_THICKNESS 1.0f
/* Bars and swatches are outlined with the same hairline. */
#define ST_OUTLINE_WIDTH (ST_DIVIDER_THICKNESS)
/* The arrows between the folders of the path are drawn with the stroke
 * of the window's own small glyphs. */
#define ST_PATH_ARROW_STROKE (METRICS_TITLEBAR_ICON_STROKE)

/* A button's title keeps this much room on each side inside the pill:
 * the theme's METRICS_BUTTON_TITLE_MIN_MARGIN, which the copy of the
 * metrics Storage builds with does not have yet. */
#define ST_BUTTON_TITLE_MARGIN (METRICS_SPACE_16)

/* The bars above and below the results hold one row of controls with
 * the window's margins toward its edges (16 px at the top, the topmost
 * controls' space on the 2 px grid, 20 px at the bottom, 24 px at the
 * sides) and the space between controls toward the panes. */
#define ST_TOP_BAR_HEIGHT (METRICS_SPACE_16 + METRICS_BUTTON_HEIGHT + METRICS_SPACE_12)
#define ST_BOTTOM_BAR_HEIGHT (METRICS_SPACE_12 + METRICS_BUTTON_HEIGHT + METRICS_CONTENT_BOTTOM_MARGIN)
/* Buttons that act on different things stand apart as groups, by space
 * rather than by a line. */
#define ST_BUTTON_GROUP_GAP (METRICS_SPACE_24)

/* Treemap tiles smaller than this many square points are not divided. */
#define ST_TREEMAP_MIN_AREA (METRICS_SPACE_8 * METRICS_SPACE_8)
/* The selected tile is ringed in the selection color, as thick as the
 * focus ring around a text field, so it reads as the one item chosen;
 * the tile under the pointer gets only a hairline. */
#define ST_TREEMAP_SELECTION_WIDTH (METRICS_TEXT_INPUT_FOCUS_RING_WIDTH_SIDES)
#define ST_TREEMAP_HOVER_WIDTH (ST_DIVIDER_THICKNESS)

/* How often the window looks at a running scan, in seconds. */
#define ST_PROGRESS_INTERVAL 0.25
/* How many files the "Largest Files" list shows. */
#define ST_LARGEST_COUNT 50

/// The calm color of a kind, as red, green, blue in 0..1.
void STKindRGB(st_kind kind, double rgb[3]);
NSColor *STKindColor(st_kind kind);
NSString *STKindName(st_kind kind);
/// The color of folders in the share bars and of disks' used space.
NSColor *STFolderColor(void);
/// Free space in a capacity bar: nearly white, set apart only by the
/// bar's outline, as on the classic disk usage bars.
NSColor *STFreeColor(void);
/// Used space that no part of a bar accounts for.
NSColor *STRestColor(void);
/// The empty track behind a share bar, and the outline of every bar.
NSColor *STBarTrackColor(void);
NSColor *STBarEdgeColor(void);
/// The soft light along the top of a bar's used part.
NSColor *STBarShineColor(void);
/// The hairline around the treemap tile under the pointer.
NSColor *STTreemapHoverColor(void);

/// A soft, friendly backdrop for the disks page and the sidebar.
NSColor *STSidebarColor(void);
/// The cards of the disks page: nearly white on the backdrop, with a
/// faint outline.
NSColor *STCardColor(void);
NSColor *STCardEdgeColor(void);
NSColor *STQuietTextColor(void);
/// The hairline between panes.
NSColor *STDividerColor(void);

/// The icon of a disk, the home folder or a folder.
NSImage *STDiskIcon(void);
NSImage *STHomeIcon(void);
/// The Trash, at list size.
NSImage *STTrashIcon(void);
/// The icon for a list row, cached by kind of file.
NSImage *STIconForItem(NSString *name, BOOL isFolder);

/// A label in the given font, not editable, without bezel.
NSTextField *STLabel(NSString *text, NSFont *font);
/// A push button of the standard height and at least the standard width,
/// its title ST_BUTTON_TITLE_MARGIN from the ends of the pill.
NSButton *STButton(NSString *title, id target, SEL action);
