/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Has the file manager registered as serviceName select the file in a
 * viewer of its folder. */
BOOL SCShowInWorkspace(NSString *serviceName, NSString *path);
