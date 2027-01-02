/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUSplitView.h"

@implementation DUSplitView

- (CGFloat)dividerThickness
{
    return 1.0;
}

- (void)drawDividerInRect:(NSRect)rect
{
    [[NSColor controlShadowColor] set];
    NSRectFill(rect);
}

@end
