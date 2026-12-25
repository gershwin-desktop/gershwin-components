/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SCWorkspace.h"

/* Stands in for Workspace under a name of its own */
@interface FakeWorkspace : NSObject
{
@public
  NSString *path;
  NSString *root;
  BOOL registered;
}
@end

@implementation FakeWorkspace
- (BOOL) selectFile: (NSString *)fullPath inFileViewerRootedAtPath: (NSString *)rootFullpath
{
  ASSIGN(path, [NSString stringWithString: fullPath]);
  ASSIGN(root, [NSString stringWithString: rootFullpath]);
  return YES;
}

- (void) serve: (NSString *)name
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSConnection *connection = [[NSConnection alloc] init];

  [connection setRootObject: self];
  registered = [connection registerName: name];
  [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 30]];
  [pool release];
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *name = [NSString stringWithFormat: @"SCWorkspaceTest-%d",
                             [[NSProcessInfo processInfo] processIdentifier]];
  NSString *saved = @"/some/folder/Scan 1.png";
  FakeWorkspace *fake = [FakeWorkspace new];
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 5];

  PASS(SCShowInWorkspace(name, saved) == NO, "without a file manager nothing is shown");

  [NSThread detachNewThreadSelector: @selector(serve:) toTarget: fake withObject: name];
  while (!fake->registered && [limit timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.01];
    }
  PASS(SCShowInWorkspace(name, saved) == YES, "the file manager is asked to show the file");
  PASS_EQUAL(fake->path, saved, "the saved file is selected");
  PASS_EQUAL(fake->root, @"/some/folder", "in a viewer of their folder");

  [pool release];
  return 0;
}
