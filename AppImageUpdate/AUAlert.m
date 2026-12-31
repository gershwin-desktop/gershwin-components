/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AUAlert.h"
#import <GWCore/GWCustomIcon.h>
#import <GWCore/GWThumbnailStore.h>

/* The size alerts show their icon at. */
static const int AUAlertIconSize = 64;

NSImage *AUFileIcon(NSString *path, int size)
{
    /* The same picture Filer shows: an icon the user gave the file, else the
       one Filer took out of it (AppImages carry theirs inside). */
    NSImage *image = nil;
    NSData *family = [GWCustomIcon iconFamilyAtPath:path];
    if (family != nil) {
        image = [[NSImage alloc] initWithData:GWLargestPNGInIconFamily(family)];
    }
    if (image == nil) {
        NSString *stored = [[GWThumbnailStore sharedStore] imagePathForSource:path];
        if (stored != nil) {
            image = [[NSImage alloc] initWithContentsOfFile:stored];
        }
    }
    if (image == nil) {
        /* a copy, because the workspace hands out its cached image */
        image = [[[NSWorkspace sharedWorkspace] iconForFile:path] copy];
    }
    [image setScalesWhenResized:YES];
    [image setSize:NSMakeSize(size, size)];
    return image;
}

NSInteger AURunAlert(NSString *title, NSString *text, NSString *path, NSArray *buttons)
{
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:title];
    [alert setInformativeText:text];
    [alert setIcon:AUFileIcon(path, AUAlertIconSize)];
    for (NSString *button in buttons) {
        [alert addButtonWithTitle:button];
    }
    [NSApp activateIgnoringOtherApps:YES];
    return [alert runModal];
}
