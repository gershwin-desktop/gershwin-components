/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLPanZoom_h
#define PLPanZoom_h

#import <Foundation/Foundation.h>

/**
 * The slow pan and zoom over each photo of a slideshow (the Ken Burns
 * effect), as plain numbers, so the screen and the tests agree on it.
 *
 * A window is the part of the photo the screen shows, in fractions of
 * the photo from its top left.  It always has the screen's shape.  Along
 * an axis where it is at most 1 long it lies inside the photo, so no
 * frame shows past the photo's edge; where it is longer the photo is
 * narrower than the screen there and is centered on black.
 */
typedef struct {
    double x;
    double y;
    double width;
    double height;
} PLPanZoomRect;

typedef struct {
    PLPanZoomRect start;
    PLPanZoomRect end;
} PLPanZoomPath;

/// How far the photos move: how much they zoom on their way.
typedef NS_ENUM(NSInteger, PLPanZoomAmount) {
    PLPanZoomSubtle = 0,
    PLPanZoomMedium = 1,
    PLPanZoomStrong = 2
};

/// The extra zoom of AMOUNT at its closest (0.2 is 1.2 times).
double PLPanZoomStrength(PLPanZoomAmount amount);

/// Whether a photo IMAGEASPECT wide (width / height) fills a screen
/// SCREENASPECT wide.  A photo that would lose too much of itself, such
/// as a portrait on a landscape screen, is shown whole on black instead.
BOOL PLPanZoomFills(double imageAspect, double screenAspect);

/// The window at zoom 1, centered: the whole screen covered (FILL), or
/// the whole photo shown.
PLPanZoomRect PLPanZoomBaseWindow(double imageAspect, double screenAspect, BOOL fill);

/// The way a photo moves, the same every time for SEED (the photo), with
/// STRENGTH as PLPanZoomStrength gives it; 0 shows the whole photo still.
PLPanZoomPath PLPanZoomPathMake(double imageAspect, double screenAspect, uint64_t seed, double strength);

/// The window PROGRESS (0 to 1, clamped) along PATH, eased.
PLPanZoomRect PLPanZoomPathAt(PLPanZoomPath path, double progress);

/// Slow at both ends and never quite still, so a photo still drifts
/// while it dissolves into the next: 0 at 0, 1 at 1, 0.5 at 0.5.
double PLPanZoomEase(double t);

/// The longer side in pixels a photo IMAGEWIDTH x IMAGEHEIGHT needs so the
/// closest window of PATH still has a photo pixel for each of the
/// SCREENWIDTH x SCREENHEIGHT screen pixels.
double PLPanZoomPixelsNeeded(double imageWidth, double imageHeight, double screenWidth, double screenHeight,
                             PLPanZoomPath path);

/// How a slideshow goes from one photo to the next.
typedef NS_ENUM(NSInteger, PLSlideTransition) {
    PLSlideTransitionDissolve = 0,
    PLSlideTransitionFadeThroughBlack = 1
};

/// How opaque the photo going (OUTGOING) and the one coming (INCOMING)
/// are PROGRESS (0 to 1) into a transition of KIND.  The incoming photo
/// is added to the outgoing one, so a dissolve sums to one throughout.
void PLSlideTransitionAlphas(PLSlideTransition kind, double progress, double *outgoing, double *incoming);

#endif /* PLPanZoom_h */
