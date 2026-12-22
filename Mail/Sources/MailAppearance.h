/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef MailAppearance_h
#define MailAppearance_h

#import "AppearanceMetrics.h"

// Mail's own metrics, kept here, so that the copy of AppearanceMetrics.h
// stays the theme's unchanged.
//
// Toolbar: the window's NSToolbar, drawn by the theme. Its controls are
// text-field high (22px); the toolbar itself puts 20px between items and
// 10px between them and the window sides. Tools that belong together are
// the segments of one control, touching each other.
// Each segment of a toolbar segmented control shall be 30px wide.
static const float METRICS_TOOLBAR_SEGMENT_WIDTH = 30.0;
// A toolbar search field shall be 180px wide.
static const float METRICS_TOOLBAR_SEARCH_WIDTH = 180.0;

#endif
