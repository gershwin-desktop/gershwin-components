/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef CaptureSession_h
#define CaptureSession_h

#import <Foundation/Foundation.h>
#include <stdatomic.h>
#import "CaptureDevices.h"
#import "CaptureRecorder.h"

@class CaptureSession;

/// Told on the main thread.
@protocol CaptureSessionDelegate <NSObject>
- (void)captureSession:(CaptureSession *)session
          didReadFrame:(NSData *)rgba width:(int)width height:(int)height;
/// The device stopped delivering or the movie could not be written; a
/// running recording has been completed as far as possible.
- (void)captureSession:(CaptureSession *)session didFail:(NSString *)reason;
@end

/**
 * Reads a camera and a microphone on threads of their own, hands pictures to
 * the delegate for the preview, plays the sound at the monitor volume and
 * records both into a movie.
 */
@interface CaptureSession : NSObject
{
    CaptureDevice *_camera;
    CaptureDevice *_microphone;
    CaptureMode _mode;
    id<CaptureSessionDelegate> _delegate;   // not retained
    struct AVFormatContext *_videoInput;
    struct AVFormatContext *_audioInput;
    struct AVCodecContext *_decoder;
    struct SwsContext *_scaler;
    NSCondition *_threadsDone;
    int _threads;
    NSLock *_recorderLock;
    CaptureRecorder *_recorder;
    long long _recordingStart;
    atomic_bool _stopping;
    atomic_bool _framePending;
    atomic_int _boxWidth;
    atomic_int _boxHeight;
    atomic_int _volume;                     // percent
}

@property (nonatomic, assign) id<CaptureSessionDelegate> delegate;

/// MICROPHONE may be nil for pictures without sound.
- (instancetype)initWithCamera:(CaptureDevice *)camera microphone:(CaptureDevice *)microphone;
- (BOOL)start:(NSError **)error;
/// Completes a running recording and closes the devices.
- (void)stop;
/// The size the preview is shown in, in pixels.
- (void)setPreviewSize:(NSSize)size;
/// Loudness of what is heard while capturing, 0 to 1.
- (void)setMonitorVolume:(float)volume;
- (CaptureMode)mode;

- (BOOL)startRecordingToPath:(NSString *)path quality:(CaptureQuality)quality
                       error:(NSError **)error;
/// The path of the completed movie, or nil when it could not be completed.
- (NSString *)stopRecording;
- (BOOL)isRecording;
/// Seconds recorded so far.
- (NSTimeInterval)recordedDuration;

@end

#endif /* CaptureSession_h */
