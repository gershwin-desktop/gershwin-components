/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLInfoPanel_h
#define SLInfoPanel_h

#import <AppKit/AppKit.h>

@class SLLibraryStore;

/**
 * Get Info: what is known about one song, or the shared values of several
 * songs, editable; a change is applied to every song shown when OK is
 * pressed, and only the fields the user touched change.
 */
@interface SLInfoPanel : NSObject

- (instancetype)initWithStore:(SLLibraryStore *)store;
- (void)showTracks:(NSArray *)tracks;
@property (nonatomic, readonly) NSPanel *panel;
/// The equalizer presets a song can be given, by name.
@property (nonatomic, copy) NSArray *presetNames;

@end

#endif /* SLInfoPanel_h */
