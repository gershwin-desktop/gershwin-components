/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SystemDefaults.m - make_services makes Preview open PDFs until the
 * user picks another application, and never overrides that choice. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SystemDefaults.h"

static NSDictionary *pdfDefault;
static NSSet *withPreview;
static NSSet *withoutPreview;

/* The preferences after a run, unchanged ones included. */
static NSDictionary *applied(NSDictionary *prefs, NSSet *installed)
{
  NSDictionary *result = MSApplySystemDefaults(prefs, pdfDefault, installed);
  return result != nil ? result : prefs;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSDictionary *prefs;
  NSDictionary *seeded;

  pdfDefault = [NSDictionary dictionaryWithObject: @"Preview.app" forKey: @"pdf"];
  withPreview = [NSSet setWithObjects: @"Preview.app", @"Chromium.app", nil];
  withoutPreview = [NSSet setWithObjects: @"Chromium.app", nil];

  PASS_EQUAL([MSSystemDefaultApplications() objectForKey: @"pdf"], @"Preview.app",
             "PDFs open in Preview by default");

  /* No preferences yet */
  seeded = MSApplySystemDefaults(nil, pdfDefault, withPreview);
  PASS_EQUAL([[seeded objectForKey: @"pdf"] objectForKey: @"Viewer"], @"Preview.app",
             "without any preferences Preview becomes the PDF application");
  PASS_EQUAL([[seeded objectForKey: @"pdf"] objectForKey: MSSystemDefaultKey], @"Preview.app",
             "and the entry is marked as the system's");
  PASS(MSApplySystemDefaults(seeded, pdfDefault, withPreview) == nil,
       "a second run changes nothing");

  /* Other extensions are kept */
  prefs = [NSDictionary dictionaryWithObject:
             [NSDictionary dictionaryWithObject: @"Player.app" forKey: @"Editor"]
                                      forKey: @"mp3"];
  PASS_EQUAL([[applied(prefs, withPreview) objectForKey: @"mp3"] objectForKey: @"Editor"],
             @"Player.app", "other extensions' choices stay");

  /* Without Preview nothing is set */
  PASS(MSApplySystemDefaults(nil, pdfDefault, withoutPreview) == nil,
       "without Preview installed nothing is written");
  PASS([applied(seeded, withoutPreview) objectForKey: @"pdf"] == nil,
       "a default whose application went away is taken back");

  /* The user's choices win */
  prefs = [NSDictionary dictionaryWithObject:
             [NSDictionary dictionaryWithObject: @"Chromium.app" forKey: @"Editor"]
                                      forKey: @"pdf"];
  PASS(MSApplySystemDefaults(prefs, pdfDefault, withPreview) == nil,
       "a PDF application the user chose is kept");
  prefs = [NSDictionary dictionaryWithObject:
             [NSDictionary dictionaryWithObject: @"Chromium.app" forKey: @"Viewer"]
                                      forKey: @"pdf"];
  PASS(MSApplySystemDefaults(prefs, pdfDefault, withPreview) == nil,
       "a PDF viewer the user chose is kept");

  /* Choosing later, as the Inspector does (setBestApp: with no role
     writes Editor), drops the default's mark and Viewer */
  {
    NSMutableDictionary *entry = [[[seeded objectForKey: @"pdf"] mutableCopy] autorelease];
    NSDictionary *after;

    [entry setObject: @"Chromium.app" forKey: @"Editor"];
    after = [applied([NSDictionary dictionaryWithObject: entry forKey: @"pdf"], withPreview)
              objectForKey: @"pdf"];
    PASS_EQUAL([after objectForKey: @"Editor"], @"Chromium.app",
               "the user's later choice stays");
    PASS([after objectForKey: @"Viewer"] == nil && [after objectForKey: MSSystemDefaultKey] == nil,
         "and the system default steps aside");
  }

  /* An icon set for the extension survives */
  prefs = [NSDictionary dictionaryWithObject:
             [NSDictionary dictionaryWithObject: @"/x/pdf.tiff" forKey: @"Icon"]
                                      forKey: @"pdf"];
  {
    NSDictionary *after = [applied(prefs, withPreview) objectForKey: @"pdf"];
    PASS_EQUAL([after objectForKey: @"Icon"], @"/x/pdf.tiff", "the extension's icon is kept");
    PASS_EQUAL([after objectForKey: @"Viewer"], @"Preview.app", "next to the default");
    after = [applied([NSDictionary dictionaryWithObject: after forKey: @"pdf"], withoutPreview)
              objectForKey: @"pdf"];
    PASS_EQUAL(after, [prefs objectForKey: @"pdf"],
               "and stays alone when the default is taken back");
  }

  /* An extension that left the table is taken back */
  PASS([applied(seeded, withPreview) objectForKey: @"pdf"] != nil
       && [MSApplySystemDefaults(seeded, [NSDictionary dictionary], withPreview)
            objectForKey: @"pdf"] == nil,
       "a default no longer in the table is removed");

  [arp release];
  return 0;
}
