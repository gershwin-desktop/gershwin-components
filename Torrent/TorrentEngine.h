/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <Foundation/Foundation.h>
#import "TorrentTransport.h"

/* The libtransmission session of this process. The header is pure Objective-C
 * so that only TorrentEngine.mm includes the C++ library. */
@interface TorrentEngine : NSObject <TorrentTransport>

- (instancetype)initWithConfigDirectory: (NSString *)configDirectory
                      downloadDirectory: (NSString *)downloadDirectory;

@end
