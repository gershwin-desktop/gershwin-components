/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "ABAppController.h"

int main(int argc, const char *argv[])
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		ABAppController *controller = [[ABAppController alloc] init];
		[NSApp setDelegate: controller];
		[NSApp run];
	}
	return 0;
}
