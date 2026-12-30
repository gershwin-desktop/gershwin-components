/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


#import "KeyboardPane.h"
#import "KeyboardController.h"
#import "GlobalShortcutsController.h"
#import "ModifierKeysController.h"

@implementation KeyboardPane

- (NSArray *)tabClasses
{
    return @[[KeyboardController class], [GlobalShortcutsController class],
             [ModifierKeysController class]];
}

@end
