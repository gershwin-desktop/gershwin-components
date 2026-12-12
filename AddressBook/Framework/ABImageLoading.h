/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * The picture of a card.
 */

#import <AddressBook/ABPerson.h>

@protocol ABImageClient <NSObject>
/* Called on the main thread when the picture asked for with tag is there (nil: none) */
- (void)consumeImageData:(NSData *)data forTag:(NSInteger)tag;
@end

@interface ABPerson (ABPersonImageAdditions)
- (BOOL)setImageData:(NSData *)data;
- (NSData *)imageData;
/* Hands the picture to client later; the tag tells the request apart */
- (NSInteger)beginLoadingImageDataForClient:(id<ABImageClient>)client;
+ (void)cancelLoadingImageDataForTag:(NSInteger)tag;
@end
