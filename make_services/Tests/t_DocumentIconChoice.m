/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_DocumentIconChoice.m - make_services draws a document icon for every
 * file type that would otherwise show no document: no icon of its own, or
 * the application's icon (Preview's types did), and keeps the icons a type
 * brings itself. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "DocumentIconChoice.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSDictionary *preview = @{ @"NSIcon" : @"Preview.png", @"CFBundleIconFile" : @"Preview.png" };
  NSDictionary *whisper = @{ @"CFBundleIconFile" : @"Whisper" };
  NSDictionary *noIcon = @{};

  PASS(MSTypeNeedsDocumentIcon(@{ @"NSUnixExtensions" : @[ @"md" ] }, noIcon),
       "a type without an icon gets one");
  PASS(MSTypeNeedsDocumentIcon(@{ @"NSIcon" : @"" }, preview),
       "an empty icon name counts as none");
  PASS(MSTypeNeedsDocumentIcon(@{ @"NSIcon" : @"Preview.png" }, preview),
       "a type showing the application's icon gets a document icon");
  PASS(MSTypeNeedsDocumentIcon(@{ @"NSIcon" : @"Whisper.png" }, whisper),
       "the application's icon is recognized with or without its extension");
  PASS(MSTypeNeedsDocumentIcon(@{ @"CFBundleTypeIconFile" : @[ @"Preview" ] }, preview),
       "CFBundleTypeIconFile given as a list is read too");
  PASS(!MSTypeNeedsDocumentIcon(@{ @"NSIcon" : @"PDFDocument.tiff" }, preview),
       "a type's own document icon is kept");
  PASS(!MSTypeNeedsDocumentIcon(@{ @"NSIcon" : @"page.png" }, noIcon),
       "a type's own icon is kept when the application has none");
  /* Create Live Media accepts any .zip or .xz in Open With, but such a
   * file is no document of it: the archive tool's look must stay. */
  PASS(!MSTypeNeedsDocumentIcon(@{ @"NSUnixExtensions" : @[ @"zip" ], @"NSRole" : @"None" }, noIcon),
       "a type the application only accepts gets no document icon");

  PASS_EQUAL(MSIconFileOfApplication(whisper), @"Whisper", "the application icon falls back to CFBundleIconFile");
  PASS_EQUAL(MSDocumentIconLabel(@"epub"), @"EPUB", "the label is the extension in capitals");

  NSDate *then = [NSDate dateWithTimeIntervalSince1970: 1000];
  NSDate *later = [NSDate dateWithTimeIntervalSince1970: 2000];
  PASS(!MSDocumentIconIsCurrent(nil, @[ then ]), "a missing icon is drawn");
  PASS(MSDocumentIconIsCurrent(later, @[ then, [NSNull null] ]),
       "an icon newer than its sources is kept");
  PASS(!MSDocumentIconIsCurrent(then, @[ later ]),
       "an icon older than the application or its icon is drawn again");

  /* txt: Console's icon was drawn, TextEdit brings its own; md: only drawn. */
  NSDictionary *consoleTxt = @{ @"NSUnixExtensions" : @[ @"txt" ], @"NSRole" : @"Viewer" };
  NSDictionary *previewPng = @{ @"NSUnixExtensions" : @[ @"png" ], @"NSIcon" : @"Preview.png" };
  NSDictionary *drawn = @{ @"/c/Console.app-doc-txt.png" : consoleTxt,
                           @"/c/Help.app-doc-md.png" : @{},
                           @"/c/Preview.app-doc-png.png" : previewPng };
  NSMutableDictionary *map = [NSMutableDictionary dictionary];
  [map setObject: [NSMutableDictionary dictionaryWithDictionary: @{
      @"Console.app" : @{ @"NSRole" : @"Viewer", @"NSIcon" : @"/c/Console.app-doc-txt.png" },
      @"TextEdit.app" : @{ @"NSIcon" : @"text.tiff" } }] forKey: @"txt"];
  [map setObject: [NSMutableDictionary dictionaryWithDictionary: @{
      @"Help.app" : @{ @"NSIcon" : @"/c/Help.app-doc-md.png" } }] forKey: @"md"];
  [map setObject: [NSMutableDictionary dictionaryWithDictionary: @{
      @"Preview.app" : @{ @"NSIcon" : @"/c/Preview.app-doc-png.png" },
      @"Paint.app" : @{ @"NSIcon" : @"png.tiff" } }] forKey: @"png"];
  MSPreferOwnDocumentIcons(map, drawn);
  PASS_EQUAL([[map objectForKey: @"txt"] objectForKey: @"Console.app"], consoleTxt,
             "a drawn icon gives way to another application's own icon");
  PASS_EQUAL([[[map objectForKey: @"txt"] objectForKey: @"TextEdit.app"] objectForKey: @"NSIcon"],
             @"text.tiff", "the application's own icon stays");
  PASS_EQUAL([[[map objectForKey: @"md"] objectForKey: @"Help.app"] objectForKey: @"NSIcon"],
             @"/c/Help.app-doc-md.png", "a drawn icon stays where no application brings one");
  PASS([[[map objectForKey: @"png"] objectForKey: @"Preview.app"] objectForKey: @"NSIcon"] == nil,
       "a type that showed the application's icon gets no icon at all, not that one");

  [arp drain];
  return 0;
}
