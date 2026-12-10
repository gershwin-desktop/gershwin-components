/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "PaneHeaderView.h"

@implementation PaneHeaderView

- (id)initWithFrame:(NSRect)frame title:(NSString *)title
{
  self = [super initWithFrame: frame];
  if (self)
    {
      cell = [[NSTableHeaderCell alloc] initTextCell: title];
    }
  return self;
}

- (void)dealloc
{
  RELEASE(cell);
  [super dealloc];
}

- (BOOL)isFlipped
{
  return YES;
}

- (void)drawRect:(NSRect)rect
{
  [cell drawWithFrame: [self bounds] inView: self];
}

@end
