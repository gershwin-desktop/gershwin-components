/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLTagSync_h
#define SLTagSync_h

#import <Foundation/Foundation.h>

/// Whether edits to songs are written into their files (on unless the
/// user turned it off).
BOOL SLWritesTagsIntoFiles(void);

/// Call before changing songs' values: what their files would say now is
/// remembered, so only what changes is written.
void SLTagSyncNoteEdit(NSArray *tracks);

/// The writes the edits since the last call need, each @[path, tags]
/// (tags keyed as FFmpeg names them), and forgets the edits.
NSArray *SLTagSyncTakeWrites(void);

#endif /* SLTagSync_h */
