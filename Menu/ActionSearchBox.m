/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ActionSearchBox.h"

NSString *ActionSearchFieldText(NSWindow *window, NSTextField *field)
{
    /* Each showing of the results ends the field's editing while the field
       editor keeps the keyboard, so the field is not told about the keys
       typed after it; only the editor has them. */
    NSText *editor = [window fieldEditor:NO forObject:field];
    if (editor != nil && [window firstResponder] == editor) {
        return [[editor string] copy] ?: @"";
    }
    return [field stringValue] ?: @"";
}
