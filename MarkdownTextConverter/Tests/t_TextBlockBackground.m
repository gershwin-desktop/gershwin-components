/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MarkdownConsumer.h"
#import "TextBlockLayoutManager.h"
#import "GSTestPlainTheme.h"

static const CGFloat ContainerWidth = 300.0;

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* The converter picks its fonts, which needs the backend */
  GSTestUsePlainTheme();
  [NSApplication sharedApplication];

  NSString *markdown = @"Before\n\n```\nfirst\nsecond\n```\nAfter\n";
  NSAttributedString *parsed =
    [MarkdownConsumer parseData: [markdown dataUsingEncoding: NSUTF8StringEncoding]
                        options: nil
             documentAttributes: NULL
                          error: NULL
                          class: [NSAttributedString class]];
  NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString: parsed];
  TextBlockLayoutManager *layout = [[TextBlockLayoutManager alloc] init];
  NSTextContainer *container = [[NSTextContainer alloc]
    initWithContainerSize: NSMakeSize(ContainerWidth, 1e7)];
  [layout addTextContainer: container];
  [storage addLayoutManager: layout];

  NSString *string = [storage string];
  NSRange all = [layout glyphRangeForTextContainer: container];
  NSMapTable *frames = [layout textBlockFramesForGlyphRange: all];
  PASS([frames count] == 1, "the code block is the one text block");

  NSRect frame = [[[frames objectEnumerator] nextObject] rectValue];
  CGFloat padding = [container lineFragmentPadding];
  PASS(NSMinX(frame) == padding
       && NSWidth(frame) == ContainerWidth - 2 * padding,
       "the block spans the width of the text");

  NSRange firstGlyphs = [layout glyphRangeForCharacterRange:
    [string rangeOfString: @"first"] actualCharacterRange: NULL];
  NSRange secondGlyphs = [layout glyphRangeForCharacterRange:
    [string rangeOfString: @"second"] actualCharacterRange: NULL];
  NSRect firstLine = [layout lineFragmentUsedRectForGlyphAtIndex: firstGlyphs.location
                                                  effectiveRange: NULL];
  NSRect secondLine = [layout lineFragmentUsedRectForGlyphAtIndex: secondGlyphs.location
                                                   effectiveRange: NULL];
  PASS(NSMinY(frame) == NSMinY(firstLine) && NSMaxY(frame) == NSMaxY(secondLine),
       "the block runs from its first line to its last");

  NSMapTable *partial = [layout textBlockFramesForGlyphRange: secondGlyphs];
  PASS(NSEqualRects([[[partial objectEnumerator] nextObject] rectValue], frame),
       "drawing part of a block still draws the whole box");

  NSRange before = [layout glyphRangeForCharacterRange:
    [string rangeOfString: @"Before"] actualCharacterRange: NULL];
  PASS([[layout textBlockFramesForGlyphRange: before] count] == 0,
       "text outside a block has no box");

  [container release];
  [layout release];
  [storage release];
  [arp release];
  return 0;
}
