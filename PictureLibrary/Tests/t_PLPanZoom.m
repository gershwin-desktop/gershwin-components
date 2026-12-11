/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PLPanZoom.m - the slideshow's pan and zoom: the screen never shows
 * past a photo's edge, a filled screen stays filled, a photo always
 * moves the same way, the easing ends where it should, and the
 * transitions fade as they say.  Headless. */

#import <Foundation/Foundation.h>
#include <math.h>
#import "Testing.h"
#import "PLPanZoom.h"

static const double kEpsilon = 1e-9;

// Along each axis: inside the photo, or longer than it and centered
static BOOL axisValid(double origin, double size)
{
  if (size >= 1 - kEpsilon)
    {
      return fabs(origin - (1 - size) / 2) < 1e-6;
    }
  return origin >= -kEpsilon && origin + size <= 1 + kEpsilon;
}

static BOOL windowValid(PLPanZoomRect r)
{
  return r.width > 0 && r.height > 0 && axisValid(r.x, r.width) && axisValid(r.y, r.height);
}

static BOOL windowCovers(PLPanZoomRect r)
{
  return r.x >= -kEpsilon && r.y >= -kEpsilon && r.x + r.width <= 1 + kEpsilon
    && r.y + r.height <= 1 + kEpsilon;
}

static BOOL sameRect(PLPanZoomRect a, PLPanZoomRect b)
{
  return a.x == b.x && a.y == b.y && a.width == b.width && a.height == b.height;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  const double images[] = {1.5, 4.0 / 3.0, 16.0 / 9.0, 1.0, 2.0 / 3.0, 3.0 / 4.0, 3.0, 0.4, 1.6};
  const double screens[] = {16.0 / 10.0, 16.0 / 9.0, 4.0 / 3.0, 9.0 / 16.0};
  const size_t imageCount = sizeof(images) / sizeof(images[0]);
  const size_t screenCount = sizeof(screens) / sizeof(screens[0]);

  START_SET("easing")
    PASS(PLPanZoomEase(0) == 0 && PLPanZoomEase(1) == 1, "the motion starts and ends at its ends");
    PASS(fabs(PLPanZoomEase(0.5) - 0.5) < kEpsilon, "and is half way at half time");
    PASS(PLPanZoomEase(-1) == 0 && PLPanZoomEase(2) == 1, "outside its time it stays at an end");
    BOOL rising = YES;
    double last = 0;
    for (int i = 1; i <= 100; i++)
      {
        double e = PLPanZoomEase(i / 100.0);
        rising = rising && e > last;
        last = e;
      }
    PASS(rising, "it always moves on");
    double startSlope = PLPanZoomEase(0.001) / 0.001;
    double middleSlope = (PLPanZoomEase(0.501) - PLPanZoomEase(0.499)) / 0.002;
    PASS(startSlope < 0.75 && middleSlope > 1.1, "slow at the ends and quicker in the middle");
    PASS(startSlope > 0.25, "but never still, so a dissolving photo still drifts");
  END_SET("easing")

  START_SET("base windows")
    PLPanZoomRect fill = PLPanZoomBaseWindow(1.5, 16.0 / 9.0, YES);
    PASS(fabs(fill.width - 1) < kEpsilon && fabs(fill.height - 1.5 / (16.0 / 9.0)) < kEpsilon,
         "a 3:2 photo fills a wide screen across its width");
    PLPanZoomRect fit = PLPanZoomBaseWindow(2.0 / 3.0, 16.0 / 10.0, NO);
    PASS(fabs(fit.height - 1) < kEpsilon && fit.width > 1 && fabs(fit.x + fit.width / 2 - 0.5) < kEpsilon,
         "a portrait shown whole is as tall as the screen and centered");
    PASS(PLPanZoomFills(1.5, 16.0 / 9.0) && PLPanZoomFills(1.0, 16.0 / 10.0), "landscape and square photos fill");
    PASS(!PLPanZoomFills(2.0 / 3.0, 16.0 / 10.0) && !PLPanZoomFills(3.0, 16.0 / 10.0),
         "a portrait or a panorama on a wide screen is shown whole");
    PASS(!PLPanZoomFills(0, 1.6) && !PLPanZoomFills(NAN, 1.6), "a photo of no size fills nothing");
  END_SET("base windows")

  START_SET("paths stay on the photo")
    BOOL valid = YES;
    BOOL filled = YES;
    BOOL shaped = YES;
    for (size_t i = 0; i < imageCount; i++)
      {
        for (size_t s = 0; s < screenCount; s++)
          {
            for (uint64_t seed = 1; seed <= 60; seed++)
              {
                for (int a = PLPanZoomSubtle; a <= PLPanZoomStrong; a++)
                  {
                    PLPanZoomPath path = PLPanZoomPathMake(images[i], screens[s], seed * 7919,
                                                           PLPanZoomStrength((PLPanZoomAmount)a));
                    BOOL fills = PLPanZoomFills(images[i], screens[s]);
                    for (int k = 0; k <= 40; k++)
                      {
                        PLPanZoomRect r = PLPanZoomPathAt(path, k / 40.0);
                        valid = valid && windowValid(r);
                        if (fills)
                          {
                            filled = filled && windowCovers(r);
                          }
                        // The window keeps the screen's shape in pixels
                        double shape = r.width * images[i] / r.height;
                        shaped = shaped && fabs(shape - screens[s]) < 1e-6;
                      }
                  }
              }
          }
      }
    PASS(valid, "no window shows past the photo's edge");
    PASS(filled, "a photo that fills the screen keeps it filled while it moves");
    PASS(shaped, "every window has the shape of the screen");
  END_SET("paths stay on the photo")

  START_SET("paths per photo")
    PLPanZoomPath a = PLPanZoomPathMake(1.5, 1.6, 42, PLPanZoomStrength(PLPanZoomMedium));
    PLPanZoomPath b = PLPanZoomPathMake(1.5, 1.6, 42, PLPanZoomStrength(PLPanZoomMedium));
    PASS(sameRect(a.start, b.start) && sameRect(a.end, b.end), "a photo moves the same way every time");
    int zoomsIn = 0;
    int zoomsOut = 0;
    int left = 0;
    int right = 0;
    int differing = 0;
    for (uint64_t seed = 1; seed <= 200; seed++)
      {
        PLPanZoomPath p = PLPanZoomPathMake(1.5, 1.6, seed, PLPanZoomStrength(PLPanZoomMedium));
        if (p.end.width < p.start.width)
          {
            zoomsIn++;
          }
        else
          {
            zoomsOut++;
          }
        double startX = p.start.x + p.start.width / 2;
        double endX = p.end.x + p.end.width / 2;
        if (endX < startX - 0.01)
          {
            left++;
          }
        if (endX > startX + 0.01)
          {
            right++;
          }
        if (!sameRect(p.start, a.start))
          {
            differing++;
          }
      }
    PASS(zoomsIn > 60 && zoomsOut > 60, "some photos zoom in and some out");
    PASS(left > 30 && right > 30, "and they pan in either direction");
    PASS(differing >= 199, "other photos move otherwise");
    double zoom = a.start.width / a.end.width;
    zoom = zoom < 1 ? 1 / zoom : zoom;
    PASS(zoom > 1.1 && zoom < 1.25, "a medium amount zooms by about a fifth");
    PLPanZoomPath strong = PLPanZoomPathMake(1.5, 1.6, 42, PLPanZoomStrength(PLPanZoomStrong));
    double strongZoom = MAX(strong.start.width / strong.end.width, strong.end.width / strong.start.width);
    PASS(strongZoom > zoom, "a strong amount zooms more");
  END_SET("paths per photo")

  START_SET("still photos")
    PLPanZoomPath still = PLPanZoomPathMake(1.5, 1.6, 9, 0);
    PASS(sameRect(still.start, still.end), "without pan and zoom a photo stays still");
    PLPanZoomRect whole = PLPanZoomBaseWindow(1.5, 1.6, NO);
    PASS(sameRect(still.start, whole), "and is shown whole");
    PASS(sameRect(PLPanZoomPathAt(still, 0.3), whole), "all the time");
  END_SET("still photos")

  START_SET("pixels needed")
    PLPanZoomPath still = PLPanZoomPathMake(1.5, 1.6, 9, 0);
    double side = PLPanZoomPixelsNeeded(3000, 2000, 1280, 800, still);
    PASS(fabs(side - 1200) < 1, "a still 3:2 photo shown whole on a 1280 x 800 screen needs 1200 pixels");
    PLPanZoomPath moving = PLPanZoomPathMake(1.5, 1.6, 9, PLPanZoomStrength(PLPanZoomStrong));
    double near = MIN(moving.start.width, moving.end.width);
    double movingSide = PLPanZoomPixelsNeeded(3000, 2000, 1280, 800, moving);
    PASS(fabs(movingSide - ceil(1280 / near)) < 1, "a zooming one more, for its closest view");
    PLPanZoomPath portrait = PLPanZoomPathMake(2.0 / 3.0, 1.6, 9, 0);
    PASS(fabs(PLPanZoomPixelsNeeded(2000, 3000, 1280, 800, portrait) - 800) < 1,
         "a portrait shown whole needs the screen's height");
  END_SET("pixels needed")

  START_SET("transitions")
    double out = -1;
    double in = -1;
    PLSlideTransitionAlphas(PLSlideTransitionDissolve, 0, &out, &in);
    PASS(out == 1 && in == 0, "a dissolve starts with the old photo");
    PLSlideTransitionAlphas(PLSlideTransitionDissolve, 1, &out, &in);
    PASS(fabs(out) < kEpsilon && fabs(in - 1) < kEpsilon, "and ends with the new one");
    BOOL sums = YES;
    for (int k = 0; k <= 20; k++)
      {
        PLSlideTransitionAlphas(PLSlideTransitionDissolve, k / 20.0, &out, &in);
        sums = sums && fabs(out + in - 1) < kEpsilon;
      }
    PASS(sums, "the two always add up to a whole picture");
    PLSlideTransitionAlphas(PLSlideTransitionFadeThroughBlack, 0.5, &out, &in);
    PASS(fabs(out) < kEpsilon && fabs(in) < kEpsilon, "fading through black is black half way");
    PLSlideTransitionAlphas(PLSlideTransitionFadeThroughBlack, 0.25, &out, &in);
    PASS(out > 0 && in == 0, "the old photo fades out first");
    PLSlideTransitionAlphas(PLSlideTransitionFadeThroughBlack, 0.75, &out, &in);
    PASS(out == 0 && in > 0, "then the new one fades in");
  END_SET("transitions")

  [arp release];
  return 0;
}
