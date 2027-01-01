/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "TorrentCell.h"
#import "TorrentItem.h"

int main(void)
{
  @autoreleasepool
    {
      /* Cells need the backend, hence a display. */
      [NSApplication sharedApplication];
      /* The table copies its data cell while drawing. */
      TorrentCell *cell = [[TorrentCell alloc] init];
      TorrentItem *item = [[TorrentItem alloc] init];
      __weak TorrentItem *watched = item;

      cell.item = item;
      [item release];
      @autoreleasepool
        {
          TorrentCell *copy = [cell copy];
          PASS(copy.item == watched, "a copy shows the same torrent");
          [copy release];
        }
      PASS(watched != nil, "releasing the copy leaves the cell its torrent");
      [cell release];
    }
  return 0;
}
