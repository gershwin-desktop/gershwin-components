/* Copyright (c) 2026 Simon Peter / SPDX-License-Identifier: BSD-2-Clause */

#import "AGTextFitting.h"

CGFloat AGLineHeight(NSDictionary *attributes)
{
  CGFloat height = [@"Ag" sizeWithAttributes:attributes].height;
  /* Rounded up: an underestimated box would clip the last line's descender. */
  return ceil(height);
}

#pragma mark - Truncation

/*
 * Would the text occupy at most maxLines lines in maxWidth?
 *
 * The measuring box is deliberately taller than maxLines: the text system
 * stops laying out lines at the bottom edge of the container, so measuring
 * in an exactly maxLines-tall box would report every string as fitting.
 */
BOOL AGFitsInLines(NSString *text, NSDictionary *attributes,
                   CGFloat maxWidth, CGFloat lineHeight,
                   NSUInteger maxLines)
{
  if (text == nil || [text length] == 0)
    return YES;
  if (maxWidth <= 1.0)
    return NO;

  CGFloat budget = lineHeight * ((CGFloat)maxLines + 8.0);
  NSSize needed = [text boundingRectWithSize:NSMakeSize(maxWidth, budget)
                                      options:NSStringDrawingUsesLineFragmentOrigin
                                   attributes:attributes].size;
  return ceil(needed.height) <= lineHeight * (CGFloat)maxLines + 1.0;
}

/*
 * The longest prefix that still fits, with a horizontal ellipsis appended.
 * Cut points are snapped to composed character sequences so an accent or a
 * surrogate pair is never split in half, and the search is a binary one
 * because this runs once per card per bind and a linear walk would be the
 * only measurable cost on first layout of fifteen hundred items.
 */
NSString *AGTruncateToLines(NSString *text, NSDictionary *attributes,
                            CGFloat maxWidth, CGFloat lineHeight,
                            NSUInteger maxLines)
{
  static NSString *const ellipsis = @"\u2026";
  if (text == nil || [text length] == 0)
    return text;
  if (AGFitsInLines(text, attributes, maxWidth, lineHeight, maxLines))
    return text;

  NSUInteger length = [text length];
  NSUInteger best = 0;
  NSUInteger low = 1;
  NSUInteger high = length;

  while (low <= high)
    {
      NSUInteger mid = low + (high - low) / 2;
      NSRange sequence = [text rangeOfComposedCharacterSequenceAtIndex:mid - 1];
      NSUInteger cut = NSMaxRange(sequence);
      if (cut > length)
        cut = length;

      NSString *candidate =
          [[text substringToIndex:cut] stringByAppendingString:ellipsis];
      if (AGFitsInLines(candidate, attributes, maxWidth, lineHeight, maxLines))
        {
          if (cut > best)
            best = cut;
          low = mid + 1;
        }
      else
        {
          if (mid == 1)
            break;
          high = mid - 1;
        }
    }

  if (best == 0)
    return ellipsis;
  return [[text substringToIndex:best] stringByAppendingString:ellipsis];
}
