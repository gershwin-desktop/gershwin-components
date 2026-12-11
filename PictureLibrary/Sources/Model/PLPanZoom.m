/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLPanZoom.h"
#include <math.h>

/// Below this share of the photo on screen it is shown whole instead:
/// a square photo still fills a wide screen, a portrait does not.
static const double kFillShare = 0.6;

double PLPanZoomStrength(PLPanZoomAmount amount)
{
    switch (amount) {
    case PLPanZoomSubtle:
        return 0.10;
    case PLPanZoomStrong:
        return 0.32;
    case PLPanZoomMedium:
    default:
        return 0.20;
    }
}

static BOOL usableAspect(double aspect)
{
    return aspect > 0 && isfinite(aspect);
}

BOOL PLPanZoomFills(double imageAspect, double screenAspect)
{
    if (!usableAspect(imageAspect) || !usableAspect(screenAspect)) {
        return NO;
    }
    double share = MIN(imageAspect, screenAspect) / MAX(imageAspect, screenAspect);
    return share >= kFillShare;
}

PLPanZoomRect PLPanZoomBaseWindow(double imageAspect, double screenAspect, BOOL fill)
{
    if (!usableAspect(imageAspect) || !usableAspect(screenAspect)) {
        return (PLPanZoomRect){0, 0, 1, 1};
    }
    // A window as wide as the photo is screenAspect / imageAspect of its
    // height tall, measured in the photo's own fractions
    double w = 1;
    double h = imageAspect / screenAspect;
    BOOL wider = imageAspect > screenAspect;
    if (wider == fill) {
        h = 1;
        w = screenAspect / imageAspect;
    }
    return (PLPanZoomRect){(1 - w) / 2, (1 - h) / 2, w, h};
}

#pragma mark - Paths

/// splitmix64: a few good random numbers from one seed, the same on
/// every system, unlike random().
static uint64_t nextRandom(uint64_t *state)
{
    uint64_t z = (*state += 0x9E3779B97F4A7C15ULL);
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
    return z ^ (z >> 31);
}

static double nextUnit(uint64_t *state)
{
    return (double)(nextRandom(state) >> 11) / (double)(1ULL << 53);
}

/// Where an axis of SIZE lies with its free room taken ANCHOR (0 to 1)
/// of the way: centered when the photo is shorter than the screen there.
static double placeAxis(double size, double anchor)
{
    if (size >= 1) {
        return (1 - size) / 2;
    }
    return MIN(1, MAX(0, anchor)) * (1 - size);
}

static PLPanZoomRect windowAt(PLPanZoomRect base, double zoom, double anchorX, double anchorY)
{
    double w = base.width / zoom;
    double h = base.height / zoom;
    return (PLPanZoomRect){placeAxis(w, anchorX), placeAxis(h, anchorY), w, h};
}

PLPanZoomPath PLPanZoomPathMake(double imageAspect, double screenAspect, uint64_t seed, double strength)
{
    BOOL moves = strength > 0 && isfinite(strength);
    BOOL fill = moves && PLPanZoomFills(imageAspect, screenAspect);
    PLPanZoomRect base = PLPanZoomBaseWindow(imageAspect, screenAspect, fill);
    if (!moves) {
        return (PLPanZoomPath){base, base};
    }
    uint64_t state = seed ^ 0x5DEECE66DULL;
    // Mostly a clear zoom, so every photo visibly moves
    double near = 1 + strength * (0.8 + 0.2 * nextUnit(&state));
    double far = 1 + strength * 0.15 * nextUnit(&state);
    BOOL zoomIn = nextUnit(&state) < 0.5;
    // From one side across to the other, in any direction
    double angle = nextUnit(&state) * 2 * M_PI;
    double reach = 0.6 + 0.4 * nextUnit(&state);
    double dx = 0.5 * reach * cos(angle);
    double dy = 0.5 * reach * sin(angle);
    PLPanZoomRect from = windowAt(base, zoomIn ? far : near, 0.5 - dx, 0.5 - dy);
    PLPanZoomRect to = windowAt(base, zoomIn ? near : far, 0.5 + dx, 0.5 + dy);
    return (PLPanZoomPath){from, to};
}

double PLPanZoomEase(double t)
{
    t = MIN(1, MAX(0, t));
    double smooth = (1 - cos(M_PI * t)) / 2;
    return 0.5 * t + 0.5 * smooth;
}

// Inside the photo along the axis unless the window is longer than it
static void clampAxis(double *origin, double size)
{
    if (size >= 1) {
        *origin = (1 - size) / 2;
    } else {
        *origin = MIN(1 - size, MAX(0, *origin));
    }
}

PLPanZoomRect PLPanZoomPathAt(PLPanZoomPath path, double progress)
{
    double e = PLPanZoomEase(progress);
    PLPanZoomRect a = path.start;
    PLPanZoomRect b = path.end;
    // The size changes by the same factor in equal times, so the zoom
    // looks even; the middle moves along a straight line
    double w = a.width * pow(b.width / a.width, e);
    double h = a.height * pow(b.height / a.height, e);
    if (!(w > 0) || !(h > 0)) {
        return a;
    }
    double cx = (a.x + a.width / 2) + ((b.x + b.width / 2) - (a.x + a.width / 2)) * e;
    double cy = (a.y + a.height / 2) + ((b.y + b.height / 2) - (a.y + a.height / 2)) * e;
    PLPanZoomRect r = {cx - w / 2, cy - h / 2, w, h};
    clampAxis(&r.x, w);
    clampAxis(&r.y, h);
    return r;
}

double PLPanZoomPixelsNeeded(double imageWidth, double imageHeight, double screenWidth, double screenHeight,
                             PLPanZoomPath path)
{
    double w = MIN(path.start.width, path.end.width);
    double h = MIN(path.start.height, path.end.height);
    if (!(w > 0) || !(h > 0) || !(imageWidth > 0) || !(imageHeight > 0)) {
        return MAX(screenWidth, screenHeight);
    }
    double scale = MAX(screenWidth / w / imageWidth, screenHeight / h / imageHeight);
    return ceil(MAX(imageWidth, imageHeight) * scale);
}

void PLSlideTransitionAlphas(PLSlideTransition kind, double progress, double *outgoing, double *incoming)
{
    double p = MIN(1, MAX(0, progress));
    p = (1 - cos(M_PI * p)) / 2;
    double out = 1 - p;
    double in = p;
    if (kind == PLSlideTransitionFadeThroughBlack) {
        out = MAX(0, 1 - 2 * p);
        in = MAX(0, 2 * p - 1);
    }
    if (outgoing) {
        *outgoing = out;
    }
    if (incoming) {
        *incoming = in;
    }
}
