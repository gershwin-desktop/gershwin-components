/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* FakeMedia.h - a media player for tests of what plays: it records what it
 * is asked and reports to its delegate like StreamPlayer, without decoding
 * anything, so the tools that use it are fast and headless. */

#ifndef FakeMedia_h
#define FakeMedia_h

#import <Foundation/Foundation.h>
#import "StreamPlayer.h"

/* Records what the session asks of the media player. */
@interface FakeMedia : NSObject <MediaPlayback>
{
@public
  id<StreamPlayerDelegate> delegate;
  NSString *openedURL;
  NSMutableSet *unopenable;
  BOOL playing;
  BOOL paused;
  NSTimeInterval position;
  NSTimeInterval length;
  float volume;
  BOOL muted;
  int opens;
  BOOL slow;          /* playURL: stays connecting until -finishConnecting */
  BOOL connecting;
  float gain;         /* fade gain and the last fade asked for */
  float fadeTarget;
  NSTimeInterval fadeDuration;
  int closes;
  float rate;         /* the speed last asked for; 0 until then */
}
- (void)finishTrack;
- (void)finishConnecting;
- (void)failWhilePlaying;
@end

#endif /* FakeMedia_h */
