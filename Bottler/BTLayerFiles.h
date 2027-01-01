/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/**
 * Layers as one ordinary folder and back, for programs of this system that
 * change the files of a Windows folder themselves.  The rules are those of
 * Layers/Loader/layers.c: ".wh.NAME" in a layer removes NAME of the layers
 * below, ".wh..wh..opq" in a folder all that they have in it.
 */
@interface BTLayerFiles : NSObject

/**
 * Copies what the layers show together, the first one counting most, into a
 * folder that it makes.  The copies share their contents with the layers
 * where the file system can do that.
 */
+ (BOOL)copyLayers:(NSArray *)layers toFolder:(NSString *)folder error:(NSError **)error;

/**
 * Makes the layer that shows the folder when it lies on these layers: what
 * is new or different is moved there, what is gone gets a mark.  Files in
 * the top folder always go along, since the registries of a layer only
 * count as a whole, and the link to the drives never does.
 */
+ (BOOL)moveChangesOfFolder:(NSString *)folder
                 fromLayers:(NSArray *)layers
                    toLayer:(NSString *)layer
                      error:(NSError **)error;

@end
