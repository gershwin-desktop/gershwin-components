/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/*
 * The word that tells where an application is from (-[AGApp sourceMark]) in a
 * thin round frame. The cards draw it themselves, like all of their texts;
 * the detail page has it as a view.
 */
@interface AGSourceMarkView : NSView

- (instancetype)initWithMark:(NSString *)mark;

/* Nothing without a mark. */
+ (NSSize)sizeForMark:(NSString *)mark;
+ (void)drawMark:(NSString *)mark inRect:(NSRect)rect;

@end
