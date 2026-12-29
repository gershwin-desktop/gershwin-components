/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "SBRemote.h"

/* Instantiated once while a program's toolkit starts (it loads the
 * bundles named in GSAppKitUserBundles).  Loading it links libStatusBar,
 * which makes +[NSStatusBar systemStatusBar] answer with a bar; this
 * starts the part that sends the program's items to Menu.  Nothing is
 * contacted until the program makes an item, and nothing at all inside
 * Menu, which serves them itself. */
@interface StatusItemsBundle : NSObject
@end

@implementation StatusItemsBundle

- (instancetype)init
{
    self = [super init];
    SBRemoteClientStartForProgram();
    return self;
}

@end
