/*
 * TextBlockLayoutManager.m
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TextBlockLayoutManager.h"
#import <AppKit/AppKit.h>

@implementation TextBlockLayoutManager

/* The characters that carry `block`, found by walking outwards from
   `index` over paragraphs whose style lists it */
- (NSRange) _characterRangeOfBlock: (NSTextBlock *)block
                      aroundIndex: (NSUInteger)index
{
  NSTextStorage *text = [self textStorage];
  NSString *string = [text string];
  NSRange range = [string paragraphRangeForRange: NSMakeRange(index, 0)];

  while (range.location > 0)
    {
      NSRange before = [string paragraphRangeForRange:
        NSMakeRange(range.location - 1, 0)];
      NSParagraphStyle *style = [text attribute: NSParagraphStyleAttributeName
                                        atIndex: before.location
                                 effectiveRange: NULL];
      if (![[style textBlocks] containsObject: block])
        {
          break;
        }
      range = NSUnionRange(range, before);
    }
  while (NSMaxRange(range) < [string length])
    {
      NSRange after = [string paragraphRangeForRange:
        NSMakeRange(NSMaxRange(range), 0)];
      NSParagraphStyle *style = [text attribute: NSParagraphStyleAttributeName
                                        atIndex: after.location
                                 effectiveRange: NULL];
      if (![[style textBlocks] containsObject: block])
        {
          break;
        }
      range = NSUnionRange(range, after);
    }
  return range;
}

- (NSMapTable *) textBlockFramesForGlyphRange: (NSRange)glyphRange
{
  NSMapTable *frames = [NSMapTable strongToStrongObjectsMapTable];
  NSTextStorage *text = [self textStorage];
  NSRange chars = [self characterRangeForGlyphRange: glyphRange
                                   actualGlyphRange: NULL];
  NSUInteger index = chars.location;

  while (index < NSMaxRange(chars))
    {
      NSRange run;
      NSParagraphStyle *style = [text attribute: NSParagraphStyleAttributeName
                                        atIndex: index
                                 effectiveRange: &run];
      for (NSTextBlock *block in [style textBlocks])
        {
          if ([frames objectForKey: block] != nil)
            {
              continue;
            }
          NSRange blockChars = [self _characterRangeOfBlock: block
                                                aroundIndex: index];
          NSRange blockGlyphs = [self glyphRangeForCharacterRange: blockChars
                                             actualCharacterRange: NULL];
          NSTextContainer *container =
            [self textContainerForGlyphAtIndex: blockGlyphs.location
                                effectiveRange: NULL];
          /* Line fragments include the paragraph spacing below a line;
             the used rects end at the text, so the box hugs the code */
          NSRect first = [self lineFragmentUsedRectForGlyphAtIndex:
                                 blockGlyphs.location effectiveRange: NULL];
          NSRect last = [self lineFragmentUsedRectForGlyphAtIndex:
                                NSMaxRange(blockGlyphs) - 1 effectiveRange: NULL];
          CGFloat padding = [container lineFragmentPadding];
          NSRect frame = NSMakeRect(padding, NSMinY(first),
                                    [container containerSize].width - 2 * padding,
                                    NSMaxY(last) - NSMinY(first));
          [frames setObject: [NSValue valueWithRect: frame] forKey: block];
        }
      index = NSMaxRange(run);
    }
  return frames;
}

- (void) drawBackgroundForGlyphRange: (NSRange)glyphsToShow
                             atPoint: (NSPoint)origin
{
  [super drawBackgroundForGlyphRange: glyphsToShow atPoint: origin];

  NSMapTable *frames = [self textBlockFramesForGlyphRange: glyphsToShow];
  NSView *view = [self firstTextView];
  for (NSTextBlock *block in frames)
    {
      NSRect frame = [[frames objectForKey: block] rectValue];
      frame.origin.x += origin.x;
      frame.origin.y += origin.y;
      [block drawBackgroundWithFrame: frame
                              inView: view
                      characterRange: NSMakeRange(0, 0)
                       layoutManager: self];
    }
}

@end
