/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AUAlert.h"
#import <FSNode/FSNode.h>
#import <FSNode/FSNodeRep.h>

/* The size alerts show their icon at. */
static const int AUAlertIconSize = 64;

NSImage *AUFileIcon(NSString *path, int size)
{
    FSNodeRep *rep = [FSNodeRep sharedInstance];
    /* AppImages carry their icon inside; the file viewer extracts it and
       FSNode keeps it for everyone else. */
    NSImage *stored = [rep storedIconOfSize:size forKey:path path:path source:nil];
    return stored != nil ? stored : [rep iconOfSize:size forNode:[FSNode nodeWithPath:path]];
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
