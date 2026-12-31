/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "CaptureSession.h"
#import "StreamPlayer.h"

#import <AppKit/AppKit.h>    // the modal and tracking run loop modes

#include <unistd.h>
#include <ao/ao.h>
#include <libavcodec/avcodec.h>
#include <libavdevice/avdevice.h>
#include <libavformat/avformat.h>
#include <libavutil/imgutils.h>
#include <libavutil/time.h>
#include <libswscale/swscale.h>

#define CAPTURE_SAMPLE_RATE 48000
// How long a reader sleeps when the device has nothing yet; reads never
// block, so that stopping does not wait for a silent device
#define CAPTURE_POLL_MICROSECONDS 3000
// A camera delivering nothing for this long is gone
#define CAPTURE_TIMEOUT_MICROSECONDS (5 * 1000000)

static NSError *sessionError(NSString *what, int code)
{
    char text[AV_ERROR_MAX_STRING_SIZE] = "";
    if (code < 0) {
        av_strerror(code, text, sizeof(text));
    }
    NSString *message = [NSString stringWithFormat:@"%@ %s", what, text];
    return [NSError errorWithDomain:@"CaptureSession" code:code
                           userInfo:@{NSLocalizedDescriptionKey: message}];
}

@implementation CaptureSession

@synthesize delegate = _delegate;

+ (void)initialize
{
    if (self == [CaptureSession class]) {
        avdevice_register_all();
        // libao is set up by StreamPlayer's own +initialize, once for both
        [StreamPlayer class];
    }
}

- (instancetype)initWithCamera:(CaptureDevice *)camera microphone:(CaptureDevice *)microphone
{
    self = [super init];
    if (self) {
        _camera = [camera retain];
        _microphone = [microphone retain];
        _threadsDone = [[NSCondition alloc] init];
        _recorderLock = [[NSLock alloc] init];
    }
    return self;
}

- (void)dealloc
{
    avformat_close_input(&_videoInput);
    avformat_close_input(&_audioInput);
    avcodec_free_context(&_decoder);
    sws_freeContext(_scaler);
    [_recorder release];
    [_recorderLock release];
    [_threadsDone release];
    [_camera release];
    [_microphone release];
    [super dealloc];
}

- (CaptureMode)mode
{
    return _mode;
}

- (BOOL)openCamera:(NSError **)error
{
    if (![CaptureDevices bestMode:&_mode ofModes:[CaptureDevices modesOfCamera:[_camera path]]]) {
        *error = sessionError(NSLocalizedString(@"The camera offers no usable picture size.", @""), 0);
        return NO;
    }
    AVDictionary *options = NULL;
    char size[32], rate[32];
    snprintf(size, sizeof(size), "%dx%d", _mode.width, _mode.height);
    snprintf(rate, sizeof(rate), "%g", _mode.framesPerSecond);
    av_dict_set(&options, "video_size", size, 0);
    av_dict_set(&options, "framerate", rate, 0);
    av_dict_set(&options, "input_format", _mode.mjpeg ? "mjpeg" : "yuyv422", 0);

    // Times of when a picture was taken, on the clock the recording starts
    // by: when it is read jitters with the load
    av_dict_set(&options, "timestamps", "abs", 0);

    _videoInput = avformat_alloc_context();
    _videoInput->flags |= AVFMT_FLAG_NONBLOCK;
    int result = avformat_open_input(&_videoInput, [[_camera path] fileSystemRepresentation],
                                     av_find_input_format("v4l2"), &options);
    av_dict_free(&options);
    if (result < 0 || _videoInput->nb_streams < 1) {
        *error = sessionError(NSLocalizedString(@"Cannot open the camera.", @""), result);
        return NO;
    }
    AVCodecParameters *par = _videoInput->streams[0]->codecpar;
    const AVCodec *codec = avcodec_find_decoder(par->codec_id);
    _decoder = codec ? avcodec_alloc_context3(codec) : NULL;
    if (!_decoder || avcodec_parameters_to_context(_decoder, par) < 0
        || avcodec_open2(_decoder, codec, NULL) < 0) {
        *error = sessionError(NSLocalizedString(@"Cannot decode the camera's pictures.", @""), 0);
        return NO;
    }
    return YES;
}

- (BOOL)openMicrophone:(NSError **)error
{
    AVDictionary *options = NULL;
    av_dict_set_int(&options, "sample_rate", CAPTURE_SAMPLE_RATE, 0);
    av_dict_set_int(&options, "channels", 2, 0);
    _audioInput = avformat_alloc_context();
    _audioInput->flags |= AVFMT_FLAG_NONBLOCK;
    int result = avformat_open_input(&_audioInput, [[_microphone path] UTF8String],
        av_find_input_format([[CaptureDevices microphoneFormatName] UTF8String]), &options);
    av_dict_free(&options);
    if (result < 0) {
        *error = sessionError(NSLocalizedString(@"Cannot open the microphone.", @""), result);
        return NO;
    }
    return YES;
}

- (BOOL)start:(NSError **)error
{
    if (![self openCamera:error] || (_microphone && ![self openMicrophone:error])) {
        avformat_close_input(&_videoInput);
        avformat_close_input(&_audioInput);
        return NO;
    }
    _threads = _microphone ? 2 : 1;
    [NSThread detachNewThreadSelector:@selector(videoLoop) toTarget:self withObject:nil];
    if (_microphone) {
        [NSThread detachNewThreadSelector:@selector(audioLoop) toTarget:self withObject:nil];
    }
    return YES;
}

- (void)stop
{
    atomic_store(&_stopping, true);
    [_threadsDone lock];
    while (_threads > 0) {
        [_threadsDone wait];
    }
    [_threadsDone unlock];
    [self stopRecording];
    avformat_close_input(&_videoInput);
    avformat_close_input(&_audioInput);
}

- (void)setPreviewSize:(NSSize)size
{
    atomic_store(&_boxWidth, (int)size.width);
    atomic_store(&_boxHeight, (int)size.height);
}

- (void)setMonitorVolume:(float)volume
{
    atomic_store(&_volume, (int)(MAX(0.0f, MIN(1.0f, volume)) * 100.0f));
}

#pragma mark - Recording

- (BOOL)startRecordingToPath:(NSString *)path quality:(CaptureQuality)quality
                       error:(NSError **)error
{
    CaptureRecorder *recorder = [[CaptureRecorder alloc]
        initWithPath:path
             quality:quality
              camera:_videoInput->streams[0]->codecpar
     framesPerSecond:_mode.framesPerSecond
               sound:_microphone != nil
          sampleRate:CAPTURE_SAMPLE_RATE
               error:error];
    if (!recorder) {
        return NO;
    }
    [_recorderLock lock];
    _recorder = recorder;
    _recordingStart = av_gettime();
    [_recorderLock unlock];
    return YES;
}

- (NSString *)stopRecording
{
    [_recorderLock lock];
    NSString *path = nil;
    if (_recorder) {
        NSString *written = [[[_recorder path] retain] autorelease];
        if ([_recorder finish]) {
            path = written;
        }
        [_recorder release];
        _recorder = nil;
    }
    [_recorderLock unlock];
    return path;
}

- (BOOL)isRecording
{
    [_recorderLock lock];
    BOOL recording = _recorder != nil;
    [_recorderLock unlock];
    return recording;
}

- (NSTimeInterval)recordedDuration
{
    [_recorderLock lock];
    NSTimeInterval seconds = _recorder
        ? (av_gettime() - _recordingStart) / 1000000.0 : 0.0;
    [_recorderLock unlock];
    return seconds;
}

#pragma mark - Reader threads

- (void)fail:(NSString *)reason
{
    atomic_store(&_stopping, true);
    [self performSelectorOnMainThread:@selector(mainDidFail:) withObject:reason waitUntilDone:NO];
}

- (void)threadDone
{
    [_threadsDone lock];
    _threads--;
    [_threadsDone broadcast];
    [_threadsDone unlock];
}

- (void)videoLoop
{
    NSAutoreleasePool *outer = [[NSAutoreleasePool alloc] init];
    AVPacket *packet = av_packet_alloc();
    AVFrame *frame = av_frame_alloc();
    long long lastData = av_gettime_relative();

    while (!atomic_load(&_stopping)) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        int result = av_read_frame(_videoInput, packet);
        if (result == AVERROR(EAGAIN)) {
            if (av_gettime_relative() - lastData > CAPTURE_TIMEOUT_MICROSECONDS) {
                [self fail:NSLocalizedString(@"The camera delivers no pictures.", @"")];
            }
            usleep(CAPTURE_POLL_MICROSECONDS);
        } else if (result < 0) {
            [self fail:NSLocalizedString(@"The camera was disconnected.", @"")];
        } else {
            lastData = av_gettime_relative();
            [self handleVideoPacket:packet frame:frame];
            av_packet_unref(packet);
        }
        [pool release];
    }

    av_packet_free(&packet);
    av_frame_free(&frame);
    [self threadDone];
    [outer release];
}

- (void)handleVideoPacket:(AVPacket *)packet frame:(AVFrame *)frame
{
    [_recorderLock lock];
    BOOL wantsFrames = _recorder && ![_recorder copiesVideo];
    BOOL failed = NO;
    // Pictures taken before the recording began are not part of it
    if (_recorder && [_recorder copiesVideo] && packet->pts >= _recordingStart) {
        failed = ![_recorder writeVideoPacket:packet time:packet->pts - _recordingStart];
    }
    [_recorderLock unlock];

    // Without a recording that needs every picture, the preview may drop
    // those it cannot show in time
    BOOL show = !atomic_load(&_framePending);
    if ((show || wantsFrames) && avcodec_send_packet(_decoder, packet) == 0) {
        // Damaged pictures happen while a dongle's source changes: skipped
        while (avcodec_receive_frame(_decoder, frame) == 0) {
            [_recorderLock lock];
            if (_recorder && ![_recorder copiesVideo] && frame->pts >= _recordingStart) {
                failed = ![_recorder writeVideoFrame:frame time:frame->pts - _recordingStart]
                    || failed;
            }
            [_recorderLock unlock];
            if (show) {
                [self showFrame:frame];
            }
        }
    }
    if (failed) {
        [self fail:NSLocalizedString(@"The movie could not be written. The disk may be full.", @"")];
    }
}

- (void)showFrame:(AVFrame *)frame
{
    int width = 0, height = 0;
    StreamPlayerVideoOutputSize(frame->width, frame->height, atomic_load(&_boxWidth),
                                atomic_load(&_boxHeight), &width, &height);
    if (width <= 0 || height <= 0) {
        return;
    }
    _scaler = sws_getCachedContext(_scaler, frame->width, frame->height,
        (enum AVPixelFormat)frame->format, width, height, AV_PIX_FMT_RGBA,
        SWS_BILINEAR, NULL, NULL, NULL);
    if (!_scaler) {
        return;
    }
    NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)width * height * 4];
    uint8_t *planes[4] = { [rgba mutableBytes], NULL, NULL, NULL };
    int strides[4] = { width * 4, 0, 0, 0 };
    sws_scale(_scaler, (const uint8_t *const *)frame->data, frame->linesize, 0, frame->height,
              planes, strides);
    atomic_store(&_framePending, true);
    [self performSelectorOnMainThread:@selector(mainDidReadFrame:)
                           withObject:@[rgba, @(width), @(height)]
                        waitUntilDone:NO
                                modes:@[NSDefaultRunLoopMode, NSModalPanelRunLoopMode,
                                        NSEventTrackingRunLoopMode]];
}

- (void)audioLoop
{
    NSAutoreleasePool *outer = [[NSAutoreleasePool alloc] init];
    AVPacket *packet = av_packet_alloc();
    NSMutableData *monitor = [NSMutableData data];
    ao_device *speaker = NULL;
    BOOL speakerFailed = NO;

    while (!atomic_load(&_stopping)) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        int result = av_read_frame(_audioInput, packet);
        if (result == AVERROR(EAGAIN)) {
            usleep(CAPTURE_POLL_MICROSECONDS);
        } else if (result < 0) {
            [self fail:NSLocalizedString(@"The microphone was disconnected.", @"")];
        } else {
            int frames = packet->size / 4;    // 16 bit stereo
            [_recorderLock lock];
            // The packet ends now, so it began this long ago
            long long time = av_gettime() - _recordingStart
                - (long long)frames * 1000000 / CAPTURE_SAMPLE_RATE;
            BOOL failed = _recorder
                && ![_recorder writeSamples:packet->data frames:frames time:MAX(0, time)];
            [_recorderLock unlock];
            if (failed) {
                [self fail:NSLocalizedString(@"The movie could not be written. The disk may be full.", @"")];
            }

            int volume = atomic_load(&_volume);
            if (volume == 0) {
                // Given back, other programs may need it
                if (speaker) {
                    ao_close(speaker);
                    speaker = NULL;
                }
                speakerFailed = NO;
            } else if (!speaker && !speakerFailed) {
                ao_sample_format format = { .bits = 16, .rate = CAPTURE_SAMPLE_RATE,
                                            .channels = 2, .byte_format = AO_FMT_NATIVE };
                speaker = ao_open_live(ao_default_driver_id(), &format, NULL);
                if (!speaker) {
                    speakerFailed = YES;
                    NSLog(@"Player: cannot open the speaker to monitor the capture");
                }
            }
            if (speaker) {
                [monitor setLength:packet->size];
                const int16_t *in = (const int16_t *)packet->data;
                int16_t *out = [monitor mutableBytes];
                int i;
                for (i = 0; i < frames * 2; i++) {
                    out[i] = (int16_t)(in[i] * volume / 100);
                }
                ao_play(speaker, [monitor mutableBytes], (uint_32)packet->size);
            }
            av_packet_unref(packet);
        }
        [pool release];
    }

    if (speaker) {
        ao_close(speaker);
    }
    av_packet_free(&packet);
    [self threadDone];
    [outer release];
}

#pragma mark - Main thread

- (void)mainDidReadFrame:(NSArray *)picture
{
    atomic_store(&_framePending, false);
    [_delegate captureSession:self
                 didReadFrame:[picture objectAtIndex:0]
                        width:[[picture objectAtIndex:1] intValue]
                       height:[[picture objectAtIndex:2] intValue]];
}

- (void)mainDidFail:(NSString *)reason
{
    [_delegate captureSession:self didFail:reason];
}

@end
