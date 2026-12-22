/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLPodcastSettingsPanel_h
#define SLPodcastSettingsPanel_h

#import <AppKit/AppKit.h>

@class PodcastShowSettings;

/**
 * The settings of one podcast, in a small modal window over the window
 * given: how often it is checked, which new episodes are downloaded,
 * which downloads are kept.  Changes SETTINGS and returns YES on OK.
 */
BOOL SLEditPodcastSettings(NSWindow *over, NSString *showName, PodcastShowSettings *settings);

#endif /* SLPodcastSettingsPanel_h */
