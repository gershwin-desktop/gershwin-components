/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef CaptureRecorder_h
#define CaptureRecorder_h

#import <Foundation/Foundation.h>

struct AVCodecContext;
struct AVCodecParameters;
struct AVFormatContext;
struct AVFrame;
struct AVPacket;
struct AVStream;
struct SwsContext;

typedef enum {
    CaptureQualityHigh = 0,    // H.264 and AAC
    CaptureQualityMaximum = 1  // the camera's pictures and uncompressed sound
} CaptureQuality;

/**
 * Writes a QuickTime movie from what a capture session reads.  Times are
 * microseconds since the recording began.  The caller serializes the calls.
 */
@interface CaptureRecorder : NSObject
{
    struct AVFormatContext *_format;
    struct AVCodecContext *_videoEncoder;    // NULL: packets are copied
    struct AVCodecContext *_audioEncoder;    // NULL: samples are copied
    struct AVStream *_videoStream;
    struct AVStream *_audioStream;
    struct SwsContext *_scaler;
    struct AVFrame *_videoFrame;
    struct AVFrame *_audioFrame;
    struct AVPacket *_packet;
    NSMutableData *_samples;       // waiting for a whole AAC frame
    long long _audioSamples;       // position of the next sample
    long long _lastVideoTime;
    BOOL _audioStarted;
    NSString *_path;
}

/// NO when this FFmpeg has no H.264 encoder.
+ (BOOL)canRecordHighQuality;

/// CAMERA describes the packets or frames to come; SOUND says whether a
/// microphone is recorded (16 bit stereo at RATE).
- (instancetype)initWithPath:(NSString *)path
                     quality:(CaptureQuality)quality
                      camera:(const struct AVCodecParameters *)camera
             framesPerSecond:(double)rate
                       sound:(BOOL)sound
                  sampleRate:(int)sampleRate
                       error:(NSError **)error;

/// YES when the recorder wants the camera's packets rather than frames.
- (BOOL)copiesVideo;
- (BOOL)writeVideoPacket:(struct AVPacket *)packet time:(long long)time;
- (BOOL)writeVideoFrame:(struct AVFrame *)frame time:(long long)time;
- (BOOL)writeSamples:(const void *)samples frames:(int)frames time:(long long)time;
/// Completes the file; the movie cannot be read without it.
- (BOOL)finish;
- (NSString *)path;

@end

#endif /* CaptureRecorder_h */
