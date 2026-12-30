/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Lets a step view drawn for a fixed width fill the width the assistant
 * gives it.  Of the views directly in view that do not resize themselves
 * (no horizontal autoresizing), progress bars and centered labels are
 * made as wide as view, the way the description text above them runs
 * from edge to edge, so a bar is centered and as long as the line of text
 * and its labels stay centered under it.  They then grow and shrink with
 * view.  Every other view keeps its place.  Calling it again changes
 * nothing. */
void GSStepViewFitWidth(NSView *view);
