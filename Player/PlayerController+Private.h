/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PlayerController_Private_h
#define PlayerController_Private_h

#import "PlayerController.h"

extern NSString *const PlayerDefaultsMode;
extern NSString *const PlayerDefaultsRadioSearch;
extern NSString *const PlayerDefaultsRadioStation;
extern NSString *const PlayerDefaultsRadioPlaying;
extern NSString *const PlayerDefaultsPodcastSearch;
extern NSString *const PlayerDefaultsPodcastShow;
extern NSString *const PlayerDefaultsPodcastEpisode;
extern NSString *const PlayerDefaultsPodcastPosition;
extern NSString *const PlayerDefaultsPodcastPlaying;
extern NSString *const PlayerDefaultsAudiobook;
extern NSString *const PlayerDefaultsAudiobookPlaying;

/// Shared between PlayerController.m and its Radio/Podcast categories
@interface PlayerController (Private)
/// A small window asking for one line of text; nil when cancelled.
- (NSString *)runTextDialogTitled:(NSString *)title prompt:(NSString *)prompt
                      placeholder:(NSString *)placeholder okTitle:(NSString *)okTitle;
- (void)rememberRadioPlaying:(BOOL)playing;
- (void)setRadioStatus:(NSString *)status;
- (void)placeRadioSpinner;
/// Lays out the transport, volume, radio text and status rows at the
/// bottom alike in Radio, Podcasts and Audiobooks; returns the top of them.
- (CGFloat)layoutStreamControlsFrom:(CGFloat)left to:(CGFloat)right;
- (CGFloat)timelineRowHeight;
- (void)prepareRadioIconsAround:(NSUInteger)index;
- (NSTextField *)labelWithFont:(NSFont *)font;
- (NSButton *)iconButtonWithImage:(NSImage *)image title:(NSString *)title action:(SEL)action;
- (void)layoutSubviews;
- (void)updateWindowShape;
- (void)setViews:(NSArray *)views hidden:(BOOL)hidden;
- (NSArray *)trackInfoViews;
- (NSArray *)positionViews;
- (NSArray *)transportViews;
- (NSArray *)volumeViews;
- (void)layoutTransportCenteredAt:(CGFloat)midX y:(CGFloat)y;
- (void)layoutVolumeCenteredAt:(CGFloat)midX y:(CGFloat)y;
- (void)layoutTimelineRowFrom:(CGFloat)left to:(CGFloat)right y:(CGFloat)y;
- (NSString *)formatTime:(NSTimeInterval)seconds;
- (void)setPictureFrame:(NSRect)frame;
- (void)exitFullscreen;
- (void)showCoverArt;
- (void)playlistDidChange;
/// Shows the model: buttons, times, title and menu
- (void)render;
/// Only the position, while playing
- (void)renderPosition;
- (void)runPositionTimer:(BOOL)run;
/// The mode a choice of the user leads to (PlayerModeAfterRequest)
- (void)requestMode:(PlayerModeRequest)request;
- (void)switchToMode:(PlayerMode)mode resuming:(BOOL)resume;
- (BOOL)radioTuning;
- (void)revalidateMenu;
- (void)updateTrackInfo;
- (float)volume;
- (NSImage *)placeholderCoverWithTitle:(NSString *)title;
@end

#endif /* PlayerController_Private_h */
