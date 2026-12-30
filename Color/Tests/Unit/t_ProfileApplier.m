/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* How the Color tab and gershwin-apply-settings load a display profile:
   the gamma ramps read from its calibration curves (vcgt), per channel,
   without curves, and from a file that is no profile; and, with DISPLAY
   set, that the ramps reach the display's gamma table through XRandR and
   Revert makes it straight again.  The profiles are written here with
   lcms2; no other program is needed. */

#import <Foundation/Foundation.h>
#import "Testing.h"

#ifdef COLOR_TESTS_WITHOUT_LCMS2
int main(void)
{
  printf("SKIP: lcms2 is not installed, so the Display pane has no Color tab\n");
  NSLog(@"%@", @"t_ProfileApplier has nothing to test without lcms2");
  return 0;
}
#else

#import "ProfileApplier.h"

#include <lcms2.h>
#include <math.h>
#include <X11/Xlib.h>
#include <X11/extensions/Xrandr.h>

/* An sRGB display profile; with gammas, a vcgt of one power curve per
   channel (red, green, blue). */
static BOOL WriteProfile(NSString *path, const double *gammas)
{
  cmsHPROFILE profile = cmsCreate_sRGBProfile();
  BOOL ok;

  if (profile == NULL)
    {
      return NO;
    }
  cmsSetDeviceClass(profile, cmsSigDisplayClass);
  if (gammas != NULL)
    {
      cmsToneCurve *curves[3];
      int c;

      for (c = 0; c < 3; c++)
        {
          curves[c] = cmsBuildGamma(NULL, gammas[c]);
        }
      cmsWriteTag(profile, cmsSigVcgtTag, curves);
      for (c = 0; c < 3; c++)
        {
          cmsFreeToneCurve(curves[c]);
        }
    }
  ok = cmsSaveProfileToFile(profile, [path fileSystemRepresentation]);
  cmsCloseProfile(profile);
  return ok;
}

static unsigned short At(NSArray *ramps, int channel, NSUInteger i)
{
  return ((const unsigned short *)[[ramps objectAtIndex:channel] bytes])[i];
}

static BOOL Near(unsigned short got, double want)
{
  return fabs(got - want) <= 70;
}

/* The first output that is switched on, and its CRTC. */
static NSString *ActiveOutput(Display *dpy, RRCrtc *crtc)
{
  XRRScreenResources *res = XRRGetScreenResourcesCurrent(dpy, DefaultRootWindow(dpy));
  NSString *name = nil;
  int i;

  for (i = 0; res != NULL && i < res->noutput && name == nil; i++)
    {
      XRROutputInfo *info = XRRGetOutputInfo(dpy, res, res->outputs[i]);
      if (info != NULL && info->crtc != None)
        {
          name = [NSString stringWithUTF8String:info->name];
          *crtc = info->crtc;
        }
      if (info != NULL)
        {
          XRRFreeOutputInfo(info);
        }
    }
  if (res != NULL)
    {
      XRRFreeScreenResources(res);
    }
  return name;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat:@"t_ProfileApplier-%d", getpid()]];
  NSString *two = [dir stringByAppendingPathComponent:@"gamma2.icc"];
  NSString *mixed = [dir stringByAppendingPathComponent:@"mixed.icc"];
  NSString *plain = [dir stringByAppendingPathComponent:@"plain.icc"];
  NSString *junk = [dir stringByAppendingPathComponent:@"junk.icc"];
  const double g2[3] = { 2.0, 2.0, 2.0 };
  const double gm[3] = { 1.0, 2.0, 0.5 };
  NSArray *ramps;

  [[NSFileManager defaultManager] createDirectoryAtPath:dir
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];

  START_SET("ramps read from a profile")
    PASS(WriteProfile(two, g2) && WriteProfile(mixed, gm) && WriteProfile(plain, NULL),
         "the test profiles are written");
    [@"no profile at all" writeToFile:junk atomically:YES encoding:NSUTF8StringEncoding error:NULL];

    ramps = [ProfileApplier calibrationRampsOfProfile:two size:257];
    PASS([ramps count] == 3, "a profile gives three ramps");
    PASS([[ramps objectAtIndex:0] length] == 257 * sizeof(unsigned short),
         "of the size asked for");
    PASS(At(ramps, 0, 0) == 0 && At(ramps, 0, 256) == 65535, "from black to full");
    PASS(Near(At(ramps, 1, 128), 65535 * 0.25), "gamma 2 puts the middle at a quarter");

    ramps = [ProfileApplier calibrationRampsOfProfile:mixed size:257];
    PASS(Near(At(ramps, 0, 128), 65535 * 0.5), "red takes the red curve");
    PASS(Near(At(ramps, 1, 128), 65535 * 0.25), "green takes the green curve");
    PASS(Near(At(ramps, 2, 128), 65535 * sqrt(0.5)), "blue takes the blue curve");

    ramps = [ProfileApplier calibrationRampsOfProfile:plain size:257];
    PASS((ramps != nil && [ramps isEqual:[ProfileApplier linearRampsOfSize:257]]),
         "a profile without curves leaves the display straight");
    PASS([ProfileApplier calibrationRampsOfProfile:junk size:257] == nil,
         "a file that is no profile gives none");
    PASS([ProfileApplier calibrationRampsOfProfile:[dir stringByAppendingPathComponent:@"gone.icc"]
                                              size:257] == nil,
         "nor does a file that is not there");
    PASS(![ProfileApplier loadProfile:junk forOutput:@"anything"],
         "loading a file that is no profile fails");
  END_SET("ramps read from a profile")

  if (getenv("DISPLAY") != NULL)
    {
      Display *dpy = XOpenDisplay(NULL);
      RRCrtc crtc = None;
      NSString *output = dpy ? ActiveOutput(dpy, &crtc) : nil;
      int size = output ? XRRGetCrtcGammaSize(dpy, crtc) : 0;

      if (size > 1)
        {
          START_SET("ramps on the display")
            XRRCrtcGamma *g;
            ProfileApplier *applier = [[ProfileApplier new] autorelease];

            PASS([ProfileApplier loadProfile:mixed forOutput:output],
                 "the profile is loaded on %s", [output UTF8String]);
            g = XRRGetCrtcGamma(dpy, crtc);
            PASS(g != NULL && Near(g->red[size / 2], 65535.0 * (size / 2) / (size - 1))
                 && Near(g->green[size / 2], 65535.0 * pow((double)(size / 2) / (size - 1), 2))
                 && g->blue[size / 2] > g->red[size / 2],
                 "its gamma table holds the profile's curves");
            if (g != NULL)
              {
                XRRFreeGamma(g);
              }
            PASS(![ProfileApplier loadProfile:mixed forOutput:@"NO-SUCH-OUTPUT"],
                 "an output that is not there is refused");
            PASS([applier revertForDisplay:output], "Revert succeeds");
            g = XRRGetCrtcGamma(dpy, crtc);
            PASS(g != NULL && Near(g->green[size / 2], 65535.0 * (size / 2) / (size - 1)),
                 "and makes the gamma table straight again");
            if (g != NULL)
              {
                XRRFreeGamma(g);
              }
          END_SET("ramps on the display")
        }
      else
        {
          printf("# no display output with a gamma table here; only the ramps were checked\n");
        }
      if (dpy != NULL)
        {
          XCloseDisplay(dpy);
        }
    }

  [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
  [pool release];
  return 0;
}
#endif
