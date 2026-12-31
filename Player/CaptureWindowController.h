/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef CaptureWindowController_h
#define CaptureWindowController_h

#import <AppKit/AppKit.h>
#import "CaptureSession.h"

@class VideoRenderView;
@class CaptureWindowController;

@protocol CaptureWindowControllerDelegate <NSObject>
/// The window is gone; MOVIE is the finished recording to show, or nil.
- (void)captureWindowDidClose:(CaptureWindowController *)controller movie:(NSString *)movie;
@end

/**
 * The window of File > New Movie Recording: a live preview, a record button
 * with a menu of cameras, microphones and quality beside it, the time
 * recorded and the loudness of what is heard.
 */
@interface CaptureWindowController : NSObject <CaptureSessionDelegate>
{
    id<CaptureWindowControllerDelegate> _delegate;   // not retained
    NSWindow *_window;
    VideoRenderView *_preview;
    NSView *_bar;
    NSButton *_recordButton;
    NSPopUpButton *_options;
    NSTextField *_time;
    NSSlider *_volume;
    NSTimer *_timer;
    CaptureSession *_session;
    NSArray *_cameras;
    NSArray *_microphones;
    CaptureDevice *_camera;
    CaptureDevice *_microphone;
    CaptureQuality _quality;
    NSString *_movie;
    BOOL _closed;
}

@property (nonatomic, assign) id<CaptureWindowControllerDelegate> delegate;

/// NO, having said why, when there is no camera to show.
- (BOOL)show;
/// Completes a recording before the program ends.
- (void)stopForTermination;
- (NSWindow *)window;

/// Where the next recording goes in FOLDER, never over an existing file.
+ (NSString *)moviePathInFolder:(NSString *)folder name:(NSString *)name;

@end

#endif /* CaptureWindowController_h */
