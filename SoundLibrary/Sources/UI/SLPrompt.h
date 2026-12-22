/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLPrompt_h
#define SLPrompt_h

#import <AppKit/AppKit.h>

/**
 * A small modal window that asks for one line of text, over the window
 * given.  Returns the text trimmed, or nil when cancelled.
 */
NSString *SLAskForText(NSWindow *over, NSString *title, NSString *prompt,
                       NSString *placeholder, NSString *initial, NSString *okTitle);

/**
 * A small modal window with a message and check boxes, over the window
 * given.  choices holds one title per box; checked comes in with their
 * states and goes out with the chosen ones.  NO when cancelled.
 */
BOOL SLAskForChoices(NSWindow *over, NSString *title, NSString *message,
                     NSArray *choices, NSMutableArray *checked, NSString *okTitle);

/**
 * Runs PANEL as a modal window over the window given, with Cancel and
 * OKTITLE at the lower right of its content (which leaves room for them
 * below its controls: SLDialogButtonRowHeight()).  YES for OK.
 */
BOOL SLRunDialog(NSPanel *panel, NSWindow *over, NSString *okTitle);
CGFloat SLDialogButtonRowHeight(void);

#endif /* SLPrompt_h */
