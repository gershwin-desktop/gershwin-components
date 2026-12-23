/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTWineStore.h"

/**
 * Applications in layers: a Windows that all of them share and that is made
 * once (Base), what the installer added in the application, and what the
 * person changed (Personal), both others below the directory.
 */
@interface BTLayeredStore : BTWineStore
{
    NSString *_support;
}

/** support is a folder made by Layers/make-support.sh. */
- (id)initWithDirectory:(NSString *)directory version:(NSString *)version support:(NSString *)support;

/** The Windows without a program; makes it the first time, which takes seconds. */
- (NSString *)baseFolderWithError:(NSError **)error;

@end
