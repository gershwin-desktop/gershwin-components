/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the Color tab of the Display pane shows about an ICC profile (name, copyright, device
   class, whether it carries video card gamma tables) and the profile it
   keeps for each display.  The profiles are written here with lcms2. */

#import <Foundation/Foundation.h>
#import "Testing.h"

#ifdef COLOR_TESTS_WITHOUT_LCMS2
int main(void)
{
  printf("SKIP: lcms2 is not installed, so the Display pane has no Color tab\n");
  NSLog(@"%@", @"t_ProfileParser has nothing to test without lcms2");
  return 0;
}
#else

#import "ProfileParser.h"
#import "DisplayManager.h"

#include <lcms2.h>
#include <wchar.h>

/* Writes an sRGB profile of the given class to path; description and
   copyright are set as given (wide strings, so any language works; no
   copyright removes it), and
   with vcgt a gamma 2.2 video card table is added. */
static BOOL WriteProfile(NSString *path, cmsProfileClassSignature deviceClass,
                         const wchar_t *description, const wchar_t *copyright, BOOL vcgt)
{
  cmsHPROFILE profile = cmsCreate_sRGBProfile();
  if (profile == NULL)
    {
      return NO;
    }
  cmsSetDeviceClass(profile, deviceClass);
  if (description != NULL)
    {
      cmsMLU *mlu = cmsMLUalloc(NULL, 1);
      cmsMLUsetWide(mlu, "en", "US", description);
      cmsWriteTag(profile, cmsSigProfileDescriptionTag, mlu);
      cmsMLUfree(mlu);
    }
  if (copyright != NULL)
    {
      cmsMLU *mlu = cmsMLUalloc(NULL, 1);
      cmsMLUsetWide(mlu, "en", "US", copyright);
      cmsWriteTag(profile, cmsSigCopyrightTag, mlu);
      cmsMLUfree(mlu);
    }
  else
    {
      /* lcms2's sRGB comes with a copyright of its own. */
      cmsWriteTag(profile, cmsSigCopyrightTag, NULL);
    }
  if (vcgt)
    {
      cmsToneCurve *curve = cmsBuildGamma(NULL, 2.2);
      cmsToneCurve *curves[3] = { curve, curve, curve };
      cmsWriteTag(profile, cmsSigVcgtTag, curves);
      cmsFreeToneCurve(curve);
    }
  BOOL ok = cmsSaveProfileToFile(profile, [path fileSystemRepresentation]);
  cmsCloseProfile(profile);
  return ok;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_ProfileParser.%d", getpid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath: dir withIntermediateDirectories: YES
                                             attributes: nil error: NULL];
  ProfileParser *parser = [[ProfileParser new] autorelease];
  NSString *path = [dir stringByAppendingPathComponent: @"display.icc"];
  NSString *german = [dir stringByAppendingPathComponent: @"german.icc"];
  NSDictionary *info;

  START_SET("a display profile")
  PASS(WriteProfile(path, cmsSigDisplayClass, L"Office Monitor", L"No copyright, use freely", YES),
       "the profile is written");
  info = [parser parseProfileAtPath: path];
  PASS(info != nil, "the profile is read");
  PASS_EQUAL([info objectForKey: @"description"], @"Office Monitor", "the name is read");
  PASS_EQUAL([info objectForKey: @"copyright"], @"No copyright, use freely", "the copyright is read");
  PASS_EQUAL([info objectForKey: @"deviceClass"], @"Display", "the class is Display");
  PASS([[info objectForKey: @"hasVCGT"] boolValue], "the video card gamma table is found");
  END_SET("a display profile")

  START_SET("other profiles")
  NSString *input = [dir stringByAppendingPathComponent: @"scanner.icc"];
  WriteProfile(input, cmsSigInputClass, L"Flatbed Scanner", NULL, NO);
  info = [parser parseProfileAtPath: input];
  PASS_EQUAL([info objectForKey: @"deviceClass"], @"Input", "a scanner profile is an Input profile");
  PASS([info objectForKey: @"hasVCGT"] != nil && ![[info objectForKey: @"hasVCGT"] boolValue],
       "a profile without gamma table says so");

  NSString *output = [dir stringByAppendingPathComponent: @"printer.icc"];
  WriteProfile(output, cmsSigOutputClass, L"Inkjet", NULL, NO);
  PASS_EQUAL([[parser parseProfileAtPath: output] objectForKey: @"deviceClass"], @"Output",
             "a printer profile is an Output profile");

  NSString *space = [dir stringByAppendingPathComponent: @"space.icc"];
  WriteProfile(space, cmsSigColorSpaceClass, L"Working Space", NULL, NO);
  PASS_EQUAL([[parser parseProfileAtPath: space] objectForKey: @"deviceClass"], @"ColorSpace",
             "a working space profile is a ColorSpace profile");

  NSString *named = [dir stringByAppendingPathComponent: @"unnamed.icc"];
  WriteProfile(named, cmsSigDisplayClass, L"", NULL, NO);
  info = [parser parseProfileAtPath: named];
  PASS(info != nil && [info objectForKey: @"copyright"] == nil,
       "a profile without copyright is read without one");
  END_SET("other profiles")

  START_SET("names in other languages")
  WriteProfile(german, cmsSigDisplayClass, L"Bildschirm für Büro", L"© 2026 Farbe", NO);
  info = nil;
  NS_DURING
    info = [parser parseProfileAtPath: german];
  NS_HANDLER
    info = nil;
  NS_ENDHANDLER
  PASS(info != nil, "a profile with letters beyond ASCII is read");
  PASS_EQUAL([info objectForKey: @"description"], @"Bildschirm für Büro",
             "its name keeps the umlauts");
  PASS_EQUAL([info objectForKey: @"copyright"], @"© 2026 Farbe", "its copyright keeps the sign");

  NSString *japanese = [dir stringByAppendingPathComponent: @"japanese.icc"];
  WriteProfile(japanese, cmsSigDisplayClass, L"モニター", NULL, NO);
  info = nil;
  NS_DURING
    info = [parser parseProfileAtPath: japanese];
  NS_HANDLER
    info = nil;
  NS_ENDHANDLER
  PASS_EQUAL([info objectForKey: @"description"], @"モニター",
             "a name in Japanese is read");
  END_SET("names in other languages")

  START_SET("what is not a profile")
  PASS([parser parseProfileAtPath: nil] == nil, "no path gives nothing");
  PASS([parser parseProfileAtPath: @""] == nil, "an empty path gives nothing");
  PASS([parser parseProfileAtPath: [dir stringByAppendingPathComponent: @"missing.icc"]] == nil,
       "a missing file gives nothing");
  NSString *junk = [dir stringByAppendingPathComponent: @"junk.icc"];
  [@"this is plain text and no color profile" writeToFile: junk atomically: YES
                                                  encoding: NSUTF8StringEncoding error: NULL];
  PASS([parser parseProfileAtPath: junk] == nil, "a file that is no profile gives nothing");
  END_SET("what is not a profile")

  START_SET("the profile of each display")
  /* The runner unsets DISPLAY, so the manager has no X server; what it
     keeps lives in the defaults only. */
  DisplayManager *displays = [[DisplayManager new] autorelease];
  [displays saveProfile: path forDisplay: @"HDMI-1"];
  [displays saveProfile: german forDisplay: @"eDP-1"];
  PASS_EQUAL([displays savedProfileForDisplay: @"HDMI-1"], path, "a display keeps its profile");
  PASS_EQUAL([displays savedProfileForDisplay: @"eDP-1"], german, "another display keeps its own");
  [displays saveProfile: nil forDisplay: @"HDMI-1"];
  PASS([displays savedProfileForDisplay: @"HDMI-1"] == nil, "saving none forgets the profile");
  PASS_EQUAL([displays savedProfileForDisplay: @"eDP-1"], german, "and leaves the other display alone");
  PASS([displays savedProfileForDisplay: nil] == nil, "no display has no profile");
  [displays saveProfile: nil forDisplay: @"eDP-1"];
  END_SET("the profile of each display")

  [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
  [pool release];
  return 0;
}
#endif
