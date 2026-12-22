/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Showing a file in the desktop's file manager, Workspace.
 */

#import <Foundation/Foundation.h>

/// Asks Workspace to open a viewer with the file selected.  Returns NO,
/// with a reason for the user, when that did not happen.
BOOL STShowInWorkspace(NSString *path, NSString **reason);
