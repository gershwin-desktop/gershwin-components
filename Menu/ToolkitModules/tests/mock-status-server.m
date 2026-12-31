/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Stand-in for Menu's status items host: prints the items it receives and
 * chooses the menu entry at the index path in MOCK_CHOOSE_PATH. */

#import <Foundation/Foundation.h>

#import "../../../Libraries/StatusBar/SBRemoteProtocols.h"

@interface Mock : NSObject <SBRemoteHostProtocol>
{
  BOOL chosen;
}
@end

@implementation Mock

- (oneway void)updateItems:(bycopy NSArray *)items
                    client:(bycopy NSString *)identifier
          bundleIdentifier:(bycopy NSString *)bundleIdentifier
                     proxy:(byref id<SBRemoteClient>)client
{
  for (NSDictionary *item in items)
    {
      NSData *image = item[@"image"];
      printf("ITEM name=%s title=%s tip=%s png=%d menu=%s\n", [item[@"name"] UTF8String],
             [item[@"title"] UTF8String], [item[@"toolTip"] UTF8String],
             [image length] > 8 && memcmp([image bytes], "\x89PNG", 4) == 0,
             [[[item[@"menu"] description] stringByReplacingOccurrencesOfString:@"\n"
                                                                    withString:@" "] UTF8String]);
    }
  fflush(stdout);
  const char *path = getenv("MOCK_CHOOSE_PATH");
  if (path == NULL || chosen || [items count] == 0 || items[0][@"menu"] == nil)
    {
      return;
    }
  chosen = YES;
  [client chooseMenuItemOf:items[0][@"id"]
                      path:[[NSString stringWithUTF8String:path] componentsSeparatedByString:@","]];
}

@end

int main(void)
{
  @autoreleasepool
    {
      NSConnection *c = [[NSConnection alloc] init];
      [c setRootObject:[[Mock alloc] init]];
      if (![c registerName:[NSString stringWithUTF8String:getenv("GAD_STATUS_SERVER_NAME")]])
        {
          return 1;
        }
      printf("READY\n");
      fflush(stdout);
      [[NSRunLoop currentRunLoop] run];
    }
  return 0;
}
