/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DisplayPane.h"
#import "DisplayController.h"
#ifdef DISPLAY_HAS_COLOR_TAB
#import "ColorController.h"
#endif

@implementation DisplayPane

- (NSArray *)tabClasses
{
    NSMutableArray *classes = [NSMutableArray arrayWithObject:[DisplayController class]];
#ifdef DISPLAY_HAS_COLOR_TAB
    [classes addObject:[ColorController class]];
#endif
    return classes;
}

@end
