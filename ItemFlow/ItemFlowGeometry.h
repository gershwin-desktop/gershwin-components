/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Where ItemFlowView places its items and its camera, as plain functions
 * without any drawing, so the placement can be checked without a screen.
 *
 * Every item is a square quad from -1 to 1 in x and y; its reflection lies
 * below it, from y -1 down to ItemFlowReflectionBottom, where it has faded
 * out.  An item at distance d from the current
 * position stands in front for d == 0, in the transition zone for |d| < 1,
 * and in one of the two side stacks for |d| >= 1.
 */

#import <Foundation/Foundation.h>

/* Where one item stands: moved by translateX and translateZ, then turned
 * around the y axis by rotateY degrees (as glRotatef takes them). */
typedef struct {
    float translateX;
    float translateZ;
    float rotateY;
} ItemFlowTransform;

/* The camera looks down -z with a vertical field of view of fovY degrees;
 * the scene is moved up by y and away from it by distance.  The view is
 * shifted vertically so that the camera's eye level (y 0 after the move)
 * lies at the fraction horizon of the view height, counted from the
 * bottom. */
typedef struct {
    float y;
    float distance;
    float fovY;
    float horizon;
} ItemFlowCamera;

/* The y range of the picture of an item, and of its reflection. */
extern const float ItemFlowPictureBottom, ItemFlowPictureTop;
extern const float ItemFlowReflectionBottom, ItemFlowReflectionTop;

/* The nearest and farthest distance the view draws at. */
extern const float ItemFlowNearPlane, ItemFlowFarPlane;

ItemFlowTransform ItemFlowItemTransform(NSInteger index, CGFloat position);

/* The camera that fits the front item, its reflection and the first side
 * item on either side into a view of the given size, with the floor the
 * items stand on across the view at about two thirds of its height from
 * the top. */
ItemFlowCamera ItemFlowCameraForViewSize(NSSize size);

/* The rectangle, in the view's points (origin bottom left), that encloses
 * the part of an item's quad from yBottom to yTop as drawn. */
NSRect ItemFlowProjectQuadPart(ItemFlowTransform transform, float yBottom, float yTop,
                               ItemFlowCamera camera, NSSize viewSize);

/* The same for the item's picture, y -1 to 1. */
NSRect ItemFlowProjectQuad(ItemFlowTransform transform, ItemFlowCamera camera, NSSize viewSize);

/* Fills order with the indices 0..count-1 from the farthest item to the
 * nearest one, the order to draw them in for the given position. */
void ItemFlowDrawingOrder(NSUInteger count, CGFloat position, NSUInteger *order);
