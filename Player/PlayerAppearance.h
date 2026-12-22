/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PlayerAppearance_h
#define PlayerAppearance_h

#import "AppearanceMetrics.h"

// Player's own metrics, named and valued as in SoundLibrary, so the lists
// both programs show of the same podcasts measure alike.  They are kept
// here, so that the copy of AppearanceMetrics.h stays the theme's
// unchanged.
//
// Between a line of text and the small thing that belongs to it, such as
// the bar under an audiobook's time left
static const float METRICS_NOTE_GAP = 2.0;
// Rows of lists and tables: in the small system font, and in the system font
static const float METRICS_SMALL_ROW_HEIGHT = 17.0;
static const float METRICS_ROW_HEIGHT = 20.0;

#endif
