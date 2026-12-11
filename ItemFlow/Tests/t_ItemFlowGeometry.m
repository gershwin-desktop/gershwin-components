/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ItemFlowGeometry.h"

#define ITEM_COUNT 20

static const NSSize kSizes[] = {
  {700, 210}, {900, 300}, {400, 300}, {1200, 200}
};
#define SIZE_COUNT (sizeof(kSizes) / sizeof(kSizes[0]))

static const CGFloat kPositions[] = {
  0, ITEM_COUNT / 2, ITEM_COUNT - 1, 2.25, 2.5, 2.75
};
#define POSITION_COUNT (sizeof(kPositions) / sizeof(kPositions[0]))

static NSRect
pictureRect(NSInteger index, CGFloat position, NSSize size)
{
  return ItemFlowProjectQuad(ItemFlowItemTransform(index, position),
                             ItemFlowCameraForViewSize(size), size);
}

/* Inside, allowing for float rounding. */
static BOOL
inside(NSRect rect, NSSize size)
{
  return NSMinX(rect) >= -0.01 && NSMinY(rect) >= -0.01
    && NSMaxX(rect) <= size.width + 0.01 && NSMaxY(rect) <= size.height + 0.01;
}

/* Apart, with at least a sliver of view between them. */
static BOOL
apart(NSRect a, NSRect b)
{
  return NSMaxX(a) < NSMinX(b) || NSMaxX(b) < NSMinX(a)
    || NSMaxY(a) < NSMinY(b) || NSMaxY(b) < NSMinY(a);
}

static BOOL
near(CGFloat a, CGFloat b)
{
  return fabs(a - b) < 0.01;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  for (NSUInteger s = 0; s < SIZE_COUNT; s++)
    {
      NSSize size = kSizes[s];
      NSString *name = NSStringFromSize(size);

      for (NSUInteger p = 0; p < POSITION_COUNT; p++)
        {
          CGFloat position = kPositions[p];
          BOOL clear = YES, frontInside = YES, reflectionInside = YES;
          NSString *problem = @"";

          /* The front item: the one at the position, or both halfway. */
          for (NSInteger front = 0; front < ITEM_COUNT; front++)
            {
              if (fabs(front - position) > 0.5)
                continue;
              ItemFlowTransform t = ItemFlowItemTransform(front, position);
              ItemFlowCamera camera = ItemFlowCameraForViewSize(size);
              NSRect frontRect = ItemFlowProjectQuad(t, camera, size);
              /* The reflection, down to where it has faded out. */
              NSRect reflection = ItemFlowProjectQuadPart(t,
                ItemFlowReflectionBottom, ItemFlowReflectionTop, camera, size);

              if (!inside(frontRect, size))
                {
                  frontInside = NO;
                  problem = [NSString stringWithFormat:@"front %ld at %@",
                    (long)front, NSStringFromRect(frontRect)];
                }
              if (!inside(reflection, size))
                {
                  reflectionInside = NO;
                  problem = [NSString stringWithFormat:@"reflection of %ld at %@",
                    (long)front, NSStringFromRect(reflection)];
                }
              for (NSInteger side = 0; side < ITEM_COUNT; side++)
                {
                  if (fabs(side - position) < 1.0)
                    continue;
                  NSRect sideRect = pictureRect(side, position, size);
                  if (!apart(sideRect, frontRect))
                    {
                      clear = NO;
                      problem = [NSString stringWithFormat:
                        @"side %ld at %@ over front %ld at %@", (long)side,
                        NSStringFromRect(sideRect), (long)front,
                        NSStringFromRect(frontRect)];
                    }
                }
            }
          PASS(clear, "%s at position %g: no side item overlaps the front item %s",
               [name UTF8String], position, [problem UTF8String]);
          PASS(frontInside, "%s at position %g: the front item lies inside the view %s",
               [name UTF8String], position, [problem UTF8String]);
          PASS(reflectionInside, "%s at position %g: the reflection"
               " lies inside the view %s", [name UTF8String], position,
               [problem UTF8String]);
        }

      /* The stacks mirror each other around the middle of the view. */
      BOOL mirrored = YES;
      for (NSInteger center = 1; center < ITEM_COUNT - 1; center++)
        {
          for (NSInteger k = 1; center - k >= 0 && center + k < ITEM_COUNT; k++)
            {
              NSRect left = pictureRect(center - k, center, size);
              NSRect right = pictureRect(center + k, center, size);
              if (!near(NSMinX(left), size.width - NSMaxX(right))
                  || !near(NSWidth(left), NSWidth(right))
                  || !near(NSMinY(left), NSMinY(right))
                  || !near(NSHeight(left), NSHeight(right)))
                mirrored = NO;
            }
        }
      PASS(mirrored, "%s: item i-1 and item i+1 are mirrored around the middle",
           [name UTF8String]);

      /* In a narrow view, too, the first side item of either stack shows. */
      BOOL sidesShow = YES;
      for (NSInteger center = 1; center < ITEM_COUNT - 1; center++)
        {
          if (!inside(pictureRect(center - 1, center, size), size)
              || !inside(pictureRect(center + 1, center, size), size))
            sidesShow = NO;
        }
      PASS(sidesShow, "%s: the first side item on either side lies inside the view",
           [name UTF8String]);

      /* All items stand on one line: the bottom edge of the front item and
       * of every side item meet the floor at the same height. */
      BOOL oneLine = YES;
      CGFloat floorY = NSMinY(pictureRect(5, 5, size));
      for (NSInteger i = 0; i < ITEM_COUNT; i++)
        {
          ItemFlowTransform t = ItemFlowItemTransform(i, 5);
          NSRect bottomEdge = ItemFlowProjectQuadPart(t, ItemFlowPictureBottom,
            ItemFlowPictureBottom, ItemFlowCameraForViewSize(size), size);
          if (!near(NSMinY(bottomEdge), floorY) || !near(NSMaxY(bottomEdge), floorY))
            oneLine = NO;
        }
      PASS(oneLine, "%s: every item stands on the same line", [name UTF8String]);

      /* The pictures get about two thirds of the height, the reflection
       * one third: the floor line lies 65 to 70 percent down the view. */
      CGFloat fromTop = 1.0 - floorY / size.height;
      PASS(fromTop >= 0.65 && fromTop <= 0.70,
           "%s: the floor line lies %.1f%% down the view", [name UTF8String],
           fromTop * 100.0);

      /* Where the width allows, the front item takes most of the height. */
      if (size.width / size.height >= 2.0)
        {
          CGFloat share = NSHeight(pictureRect(5, 5, size)) / size.height;
          PASS(share >= 0.6, "%s: the front item is %.0f%% of the view height",
               [name UTF8String], share * 100.0);
        }
    }

  /* From position 3 to 4 every item moves one way, without a jump where
   * it passes from the transition zone into a stack. */
  {
    NSSize size = kSizes[0];
    BOOL monotonic = YES, smooth = YES;
    for (NSInteger i = 0; i < ITEM_COUNT; i++)
      {
        ItemFlowTransform last = ItemFlowItemTransform(i, 3.0);
        NSRect lastRect = pictureRect(i, 3.0, size);
        for (int step = 1; step <= 100; step++)
          {
            CGFloat position = 3.0 + step / 100.0;
            ItemFlowTransform t = ItemFlowItemTransform(i, position);
            NSRect rect = pictureRect(i, position, size);
            if (t.translateX > last.translateX
                || NSMidX(rect) > NSMidX(lastRect) + 0.01)
              monotonic = NO;
            if (fabsf(t.translateX - last.translateX) > 0.1f
                || fabsf(t.translateZ - last.translateZ) > 0.1f
                || fabsf(t.rotateY - last.rotateY) > 3.0f)
              smooth = NO;
            last = t;
            lastRect = rect;
          }
      }
    PASS(monotonic, "from position 3 to 4 every item's x only decreases");
    PASS(smooth, "from position 3 to 4 no item jumps");
  }

  /* Back to front, also between two items. */
  {
    BOOL backToFront = YES, complete = YES;
    for (int step = 0; step <= 100; step++)
      {
        CGFloat position = 2.0 + step / 100.0;
        NSUInteger order[ITEM_COUNT];
        BOOL seen[ITEM_COUNT] = { NO };
        ItemFlowDrawingOrder(ITEM_COUNT, position, order);
        for (NSUInteger n = 0; n < ITEM_COUNT; n++)
          {
            if (order[n] >= ITEM_COUNT || seen[order[n]])
              complete = NO;
            else
              seen[order[n]] = YES;
            if (n > 0)
              {
                ItemFlowTransform before = ItemFlowItemTransform(order[n - 1], position);
                ItemFlowTransform now = ItemFlowItemTransform(order[n], position);
                if (now.translateZ < before.translateZ
                    || fabs(order[n] - position) > fabs(order[n - 1] - position))
                  backToFront = NO;
              }
          }
      }
    PASS(complete, "the drawing order holds every item once");
    PASS(backToFront, "items are drawn back to front between positions 2 and 3");
  }

  [arp release];
  return 0;
}
