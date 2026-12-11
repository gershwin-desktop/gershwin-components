/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLSlideshowPanel_h
#define PLSlideshowPanel_h

#import <AppKit/AppKit.h>

@class PLSlideshowSettings;

/**
 * Asks, over WINDOW, how a slideshow of COUNT photos plays: the time
 * per photo, the transition, pan and zoom, the order and the music, a
 * playlist or songs of SoundLibrary's library.  Starts from the choices
 * made last time and remembers the new ones.  nil when cancelled; else
 * SONGS has the music's songs (PLSoundtrackSong), empty for none.
 */
@interface PLSlideshowPanel : NSObject
+ (PLSlideshowSettings *)runForCount:(NSUInteger)count over:(NSWindow *)window songs:(NSArray **)songs;
@end

#endif /* PLSlideshowPanel_h */
