/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLTagSync.h"
#import "SLTagMapping.h"
#import "SLTagWriter.h"
#import "SLTrack.h"

BOOL SLWritesTagsIntoFiles(void)
{
    id value = [[NSUserDefaults standardUserDefaults] objectForKey:@"SoundLibraryWriteTags"];
    return value ? [value boolValue] : YES;
}

// Song -> its tags before the first edit since the last write
static NSMapTable *pendingEdits(void)
{
    static NSMapTable *edits;
    if (edits == nil) {
        edits = [NSMapTable strongToStrongObjectsMapTable];
    }
    return edits;
}

void SLTagSyncNoteEdit(NSArray *tracks)
{
    NSMapTable *edits = pendingEdits();
    for (SLTrack *t in tracks) {
        // Several edits in a row compare with the file as it still is
        if ([edits objectForKey:t] == nil && [SLTagWriter canWriteFile:[t path]]) {
            [edits setObject:SLTagsForTrack(t) forKey:t];
        }
    }
}

NSArray *SLTagSyncTakeWrites(void)
{
    NSMapTable *edits = pendingEdits();
    NSMutableArray *writes = [NSMutableArray array];
    for (SLTrack *t in edits) {
        NSDictionary *changes = SLTagChanges([edits objectForKey:t], SLTagsForTrack(t));
        if ([changes count] > 0 && [t path] && !t.missing) {
            [writes addObject:@[[t path], changes]];
        }
    }
    [edits removeAllObjects];
    return writes;
}
