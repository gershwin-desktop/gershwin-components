/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ItemFlowGeometry.h"
#import <math.h>

const float ItemFlowPictureBottom = -1.0f;
const float ItemFlowPictureTop = 1.0f;
// The reflection fades out over the lower 37.5 percent of the picture, so
// the pictures get most of the height and the floor only a hint of them.
const float ItemFlowReflectionBottom = -1.75f;
const float ItemFlowReflectionTop = -1.0f;
const float ItemFlowNearPlane = 0.5f;
const float ItemFlowFarPlane = 100.0f;

/*
 * The side stacks stand back from the front item, turned towards the
 * middle, with a gap to it at every position: the inner edge of the first
 * side item lies outside the front item as drawn, also while an item moves
 * between the front and a stack.  ItemFlowTests checks that.
 */
static const float kCenterSpacing = 2.4f;   // x of the first side item
static const float kStackSpacing = 0.45f;   // x between items in a stack
static const float kSideDepth = -1.5f;      // z of the side stacks
static const float kSideAngle = 70.0f;      // their turn, in degrees

static const float kFieldOfView = 50.0f;
// Room above the front item, and beside the first side items, as fractions
// of half the view.
static const float kTopMargin = 0.05f;
static const float kBottomMargin = 0.05f;
// Where the floor line lies, as a fraction of the view height from the
// bottom: the pictures get about two thirds, the reflection one third.
static const float kHorizon = 0.32f;
static const float kSideMargin = 0.02f;

ItemFlowTransform ItemFlowItemTransform(NSInteger index, CGFloat position)
{
    float d = (float)((CGFloat)index - position);
    float absD = fabsf(d);
    float x, z, angle;

    if (absD < 1.0f) {
        // Moving between the front and a stack.  The item leaves the middle
        // slowly and turns and steps back early, so it is narrow before it
        // comes near the stack, and an item coming to the front clears its
        // stack the same way.
        float settle = 1.0f - (1.0f - absD) * (1.0f - absD);
        x = kCenterSpacing * absD * absD;
        z = kSideDepth * settle;
        angle = kSideAngle * settle;
    } else {
        x = kCenterSpacing + (absD - 1.0f) * kStackSpacing;
        z = kSideDepth;
        angle = kSideAngle;
    }

    ItemFlowTransform transform;
    transform.translateX = (d >= 0.0f) ? x : -x;
    transform.translateZ = z;
    transform.rotateY = (d >= 0.0f) ? -angle : angle;
    return transform;
}

ItemFlowCamera ItemFlowCameraForViewSize(NSSize size)
{
    float slope = tanf(kFieldOfView / 360.0f * (float)M_PI);
    float aspect = (size.height > 0) ? (float)(size.width / size.height) : 1.0f;

    // The eye is at the height of the floor the items stand on, so every
    // item's bottom edge, near or far, lies on one line across the view:
    // the pictures above it, their reflections below.  The view is shifted
    // so that this line lies at kHorizon of its height.
    float y = -ItemFlowPictureBottom;

    // Far enough for the front item above the line, with room above it,
    // and for its reflection below the line.
    float distance = (ItemFlowPictureTop + y)
                     / (2.0f * (1.0f - kHorizon) * slope * (1.0f - kTopMargin));
    float deepEnough = (ItemFlowReflectionTop - ItemFlowReflectionBottom)
                       / (2.0f * kHorizon * slope * (1.0f - kBottomMargin));
    if (deepEnough > distance) {
        distance = deepEnough;
    }

    // And for the first side item on either side.  Its outer edge is the
    // one nearest the camera.
    float radians = kSideAngle / 180.0f * (float)M_PI;
    float outerX = kCenterSpacing + cosf(radians);
    float outerZ = kSideDepth + sinf(radians);
    float wideEnough = outerX / (slope * aspect * (1.0f - kSideMargin)) + outerZ;
    if (wideEnough > distance) {
        distance = wideEnough;
    }

    ItemFlowCamera camera;
    camera.y = y;
    camera.distance = distance;
    camera.fovY = kFieldOfView;
    camera.horizon = kHorizon;
    return camera;
}

NSRect ItemFlowProjectQuadPart(ItemFlowTransform transform, float yBottom, float yTop,
                               ItemFlowCamera camera, NSSize viewSize)
{
    float radians = transform.rotateY / 180.0f * (float)M_PI;
    float slope = tanf(camera.fovY / 360.0f * (float)M_PI);
    float aspect = (viewSize.height > 0) ? (float)(viewSize.width / viewSize.height) : 1.0f;
    CGFloat minX = INFINITY, maxX = -INFINITY, minY = INFINITY, maxY = -INFINITY;

    for (int corner = 0; corner < 4; corner++) {
        float qx = (corner & 1) ? 1.0f : -1.0f;
        float qy = (corner & 2) ? yTop : yBottom;
        // glRotatef around y, then glTranslatef, then the camera's move.
        float ex = qx * cosf(radians) + transform.translateX;
        float ey = qy + camera.y;
        float ez = -qx * sinf(radians) + transform.translateZ - camera.distance;
        float depth = -ez;
        CGFloat px = (ex / (depth * slope * aspect) + 1.0f) / 2.0f * viewSize.width;
        // The view spans 2 * slope of height per unit of depth, with eye
        // level at camera.horizon of it.
        CGFloat py = (ey / (depth * slope * 2.0f) + camera.horizon) * viewSize.height;
        minX = MIN(minX, px);
        maxX = MAX(maxX, px);
        minY = MIN(minY, py);
        maxY = MAX(maxY, py);
    }
    return NSMakeRect(minX, minY, maxX - minX, maxY - minY);
}

NSRect ItemFlowProjectQuad(ItemFlowTransform transform, ItemFlowCamera camera, NSSize viewSize)
{
    return ItemFlowProjectQuadPart(transform, ItemFlowPictureBottom, ItemFlowPictureTop,
                                   camera, viewSize);
}

void ItemFlowDrawingOrder(NSUInteger count, CGFloat position, NSUInteger *order)
{
    // The farther an item is from the position, the farther back it stands
    // and the farther out in its stack: drawn first, it lies under its
    // neighbors nearer the middle.  Both ends of the list are the farthest
    // items of their side, so taking the farther end each time sorts them.
    if (count == 0) {
        return;
    }
    NSUInteger left = 0, right = count - 1;
    for (NSUInteger n = 0; n < count; n++) {
        if (fabs((CGFloat)left - position) > fabs((CGFloat)right - position)) {
            order[n] = left++;
        } else {
            order[n] = right--;
        }
    }
}
