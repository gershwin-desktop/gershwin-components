/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-or-later
 */

#ifndef MENU_BAR_GEOMETRY_H
#define MENU_BAR_GEOMETRY_H

#import <Foundation/Foundation.h>
#include <X11/Xlib.h>

/* Where the menu bar goes, decided from the primary monitor alone so that
 * the application menu on the left and the status items on the right always
 * share one monitor, whatever else is connected. */
typedef struct {
  /* The bar window, GNUstep screen coordinates, device pixels. */
  NSRect windowFrame;
  /* The bar's views, in points (the window's user space). */
  NSSize contentSize;
  /* _NET_WM_STRUT_PARTIAL; the first four values are _NET_WM_STRUT. */
  unsigned long strut[12];
} MenuBarGeometry;

/* primaryXRect and rootSize in X root coordinates (device pixels), as
 * PrimaryMonitorQuery() returns them; themeHeight is the theme's bar height
 * in points; scale is GSScaleFactor. */
MenuBarGeometry MenuBarGeometryForMonitor(NSRect primaryXRect, NSSize rootSize,
                                          CGFloat themeHeight, CGFloat scale);

/* The factor the toolkit draws the primary monitor at, so the bar's
 * content is laid out for the same scale its window is drawn at.  dpi is
 * the monitor's RandR output property "DPI" (0 when it has none); like
 * libs-back, 96 dpi is 1.0 and a monitor without one follows globalScale
 * (GSScaleFactor).  mixed says whether the monitors differ in scale, see
 * below: when they do not, the toolkit ignores the DPI and uses globalScale. */
CGFloat MenuBarScaleForMonitor(long dpi, CGFloat globalScale, BOOL mixed);

/* YES when at least two lit monitors have different scales (RandR "DPI" / 96,
 * a monitor without one counting as globalScale).  Only then does the toolkit
 * draw a monitor at its own factor; with one monitor, or all alike, it uses
 * GSScaleFactor whatever the output's DPI says. */
BOOL MenuBarMonitorsHaveMixedScales(Display *dpy, CGFloat globalScale);

/* The RandR "DPI" of the lit output whose CRTC is exactly xRect (X root
 * coordinates), 0 when no output matches or it has no such property. */
long MenuBarMonitorDPI(Display *dpy, NSRect xRect);

/* Top edge (GNUstep screen coordinates, device pixels) of the bar during
 * its slide-in from one bar height above finalTop, for progress 0..1
 * (eased out).  Whole pixels only: the X11 backend truncates a fractional
 * window position, and NSWindow treats the final exact frame as equal to
 * an almost-equal fractional one and skips it, so the bar stayed a pixel
 * too high once the backend reported the truncated position back. */
CGFloat MenuBarSlideInTop(CGFloat finalTop, CGFloat barHeight, CGFloat progress);

/* The toolkit puts the screen's top row of pixels at y = top, the top edge
 * of the bar window or view, which every hit test leaves out; but that row
 * is where a pointer thrown at the menu bar stops, so a press there must
 * open the menu under it.  A point of that row (top <= y < top + 1) comes
 * back half a pixel inside; any other point as it is. */
NSPoint MenuBarPointOffTopEdge(NSPoint point, CGFloat top);

/* The same for the screen's right edge: the status items end a margin short
 * of it, and a press between their right end and the edge (right <= x <
 * edge) comes back half a pixel inside, on the last item. */
NSPoint MenuBarPointOffRightEdge(NSPoint point, CGFloat right, CGFloat edge);

#endif
