/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTPrefix.h"

/**
 * A Windows folder that consists of layers.  Wine sees them as one folder,
 * the directory, which is empty for everyone else.  Changes go into the first
 * layer, the others stay as they are.
 *
 * Between two runs a layer keeps the registry as its difference to the layers
 * below it; only the last layer has all of it.  Another version of a lower
 * layer therefore reaches every program.
 */
@interface BTLayeredPrefix : BTPrefix
{
    NSString *_support;
    NSArray *_layers;
}

/**
 * The first layer takes the changes.  support is a folder made by
 * Layers/make-support.sh.
 */
- (id)initWithDirectory:(NSString *)directory layers:(NSArray *)layers support:(NSString *)support;

/** Makes the folders, the list of layers and the whole registry; Wine must not run. */
- (BOOL)joinLayersWithError:(NSError **)error;
/** Ends the changes to the first layer, which from then on can be a lower one. */
- (BOOL)sealWithError:(NSError **)error;

@end
