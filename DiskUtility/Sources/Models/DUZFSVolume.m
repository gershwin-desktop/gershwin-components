/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUZFSVolume.h"

@implementation DUZFSVolume

- (instancetype)initWithIdentifier:(NSString *)identifier
{
    if ((self = [super initWithIdentifier:identifier]) != nil) {
        _compressionRatio = 1.0;
    }
    return self;
}

@end

@implementation DUZFSSnapshot
@end
