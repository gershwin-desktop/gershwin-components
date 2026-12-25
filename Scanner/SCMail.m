/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SCMail.h"

NSPasteboard *SCMailPasteboard(NSArray *paths)
{
  NSPasteboard *pasteboard = [NSPasteboard pasteboardWithUniqueName];

  [pasteboard declareTypes: @[NSFilenamesPboardType] owner: nil];
  [pasteboard setPropertyList: paths forType: NSFilenamesPboardType];
  return pasteboard;
}

BOOL SCMailFiles(NSArray *paths)
{
  return NSPerformService(@"Mail/Send File", SCMailPasteboard(paths));
}
