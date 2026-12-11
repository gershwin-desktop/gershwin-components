/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLPrompt_h
#define PLPrompt_h

#import <AppKit/AppKit.h>

/**
 * A small modal window that asks for one line of text, over the window
 * given.  Returns the text trimmed, or nil when cancelled.
 */
NSString *PLAskForText(NSWindow *over, NSString *title, NSString *prompt,
                       NSString *placeholder, NSString *initial, NSString *okTitle);

/**
 * A small modal window with a message and check boxes, over the window
 * given.  choices holds one title per box; checked comes in with their
 * states and goes out with the chosen ones.  NO when cancelled.
 */
BOOL PLAskForChoices(NSWindow *over, NSString *title, NSString *message,
                     NSArray *choices, NSMutableArray *checked, NSString *okTitle);

#endif /* PLPrompt_h */
