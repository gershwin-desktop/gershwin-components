/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTProgramFile.h"

/**
 * A runtime of today's .NET that a program names in its settings.  Libraries
 * the program lacks do not tell, because the program itself only looks for
 * the runtime when it starts.
 */
@interface BTDotNetRuntime : NSObject
{
    NSString *_name;
    int _major;
    int _minor;
    BTArchitecture _architecture;
}

/**
 * What the program needs, in the order to install it.  The settings are the
 * runtimeconfig.json beside the program or inside of it.  Empty for a program
 * that brings its runtime along and for any other program.
 */
+ (NSArray *)runtimesOfProgramAtPath:(NSString *)path;

/** Such as "Microsoft.WindowsDesktop.App". */
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) int major;
@property (nonatomic, readonly) int minor;
@property (nonatomic, readonly) BTArchitecture architecture;

- (NSString *)wingetIdentifier;
/** Plain name for the person, such as ".NET 10 runtime". */
- (NSString *)title;
/** Whether the drive has it, or a later one of the same major version. */
- (BOOL)isInstalledOnDrive:(NSString *)drive;

@end
