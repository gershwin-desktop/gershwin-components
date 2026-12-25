/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "SCMail.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSArray *files = [NSArray arrayWithObjects: @"/some/folder/Scan 1.png",
                            @"/some/folder/Scan 2.png", nil];
  NSPasteboard *pasteboard;

  [NSApplication sharedApplication];
  pasteboard = SCMailPasteboard(files);
  PASS_EQUAL([pasteboard propertyListForType: NSFilenamesPboardType], files,
             "Mail is handed every saved file to attach");
  [pasteboard releaseGlobally];

  [pool release];
  return 0;
}
