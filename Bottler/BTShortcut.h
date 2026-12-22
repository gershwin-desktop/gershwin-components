/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/**
 * A Windows shortcut (.lnk): what an installer puts into the start menu and
 * on the desktop.  Paths are Windows paths.
 */
@interface BTShortcut : NSObject
{
    NSString *_target;
    NSString *_arguments;
    NSString *_workingFolder;
    NSString *_iconPath;
    int _iconIndex;
}

/** Nil when the data is no shortcut or is cut short. */
+ (instancetype)shortcutWithData:(NSData *)data;

/** Nil for a shortcut to something that is no file, such as a web page. */
@property (nonatomic, readonly) NSString *target;
/** As one text, the way Windows keeps them; nil when there are none. */
@property (nonatomic, readonly) NSString *arguments;
@property (nonatomic, readonly) NSString *workingFolder;
/** Nil when the target's own icon is meant. */
@property (nonatomic, readonly) NSString *iconPath;
/** Its place in that file; below zero it is a resource number. */
@property (nonatomic, readonly) int iconIndex;

/** Splits arguments the way Windows programs do. */
+ (NSArray *)argumentsInText:(NSString *)text;

@end
