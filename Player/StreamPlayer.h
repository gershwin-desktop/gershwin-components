/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef StreamPlayer_h
#define StreamPlayer_h

#import <Foundation/Foundation.h>
#include <stdatomic.h>

@class StreamPlayer;

/**
 * Shapes the sound before the volume and the fade apply: an equalizer, a
 * loudness gain.  Called on the playback thread with interleaved stereo
 * 16-bit samples, which it changes in place; it must not block.
 */
@protocol StreamPlayerAudioProcessor <NSObject>
- (void)processSamples:(int16_t *)samples
                frames:(int)frames
            sampleRate:(int)sampleRate;
@end

/**
 * All delegate messages arrive on the main thread.  Messages that belong to
 * a stream that has since been replaced by -openURL:error: are dropped.
 */
@protocol StreamPlayerDelegate <NSObject>
@optional
- (void)streamPlayerDidStartPlaying:(StreamPlayer *)player;
/// The stream ended by itself (end of file, or the connection ended).
/// Not sent for -stop or -close.
- (void)streamPlayerDidStop:(StreamPlayer *)player;
- (void)streamPlayer:(StreamPlayer *)player didFailWithError:(NSError *)error;
- (void)streamPlayer:(StreamPlayer *)player didUpdateStatus:(NSString *)status;
/// ICY metadata (e.g., StreamTitle) was updated during streaming
- (void)streamPlayer:(StreamPlayer *)player didUpdateMetadata:(NSDictionary *)metadata;
/// A video stream was discovered with the given dimensions (called once at start).
- (void)streamPlayer:(StreamPlayer *)player didDiscoverVideoWithWidth:(int)width
              height:(int)height;
/// A decoded video frame is ready for display. The data is RGBA (w * h * 4 bytes).
- (void)streamPlayer:(StreamPlayer *)player didDecodeVideoFrameData:(NSData *)rgbaData
              width:(int)width height:(int)height;
/// The stream ran dry - a read waited longer than the sound already queued
/// lasts - (YES), or has data again (NO).
- (void)streamPlayer:(StreamPlayer *)player didChangeBuffering:(BOOL)isBuffering;
/// The audio output refused a write: the device went away.  The player
/// paused itself; -play opens the output again.
- (void)streamPlayerDidLoseAudioDevice:(StreamPlayer *)player;
@end

/**
 * What a media player must offer to be driven by PlayerSession.
 */
@protocol MediaPlayback <NSObject>
- (id<StreamPlayerDelegate>)delegate;
- (void)setDelegate:(id<StreamPlayerDelegate>)delegate;
/// Opens the stream without blocking and plays it; the outcome arrives as
/// -streamPlayerDidStartPlaying: or -streamPlayer:didFailWithError:.
- (void)playURL:(NSString *)urlString;
- (BOOL)isConnecting;
- (void)play;
- (void)pause;
- (void)stop;
- (void)close;
- (void)seekToTime:(NSTimeInterval)seconds;
- (NSTimeInterval)currentTime;
- (NSTimeInterval)duration;
- (BOOL)isPlaying;
- (BOOL)hasVideo;
- (float)volume;
- (void)setVolume:(float)volume;
- (BOOL)muted;
- (void)setMuted:(BOOL)muted;
- (float)fadeGain;
- (void)setFadeGain:(float)gain;
- (void)fadeToGain:(float)gain duration:(NSTimeInterval)duration;
@optional
/// The size in pixels the picture is shown at: frames are delivered no
/// larger than fits into it (keeping their shape), so that a 4K stream in
/// a window does not cost a 4K picture per frame.  Zero: the video's own.
- (void)setVideoOutputSize:(NSSize)size;
/// How fast the media plays, 1 being normal; the pitch stays the same.
- (void)setPlaybackRate:(float)rate;
- (float)playbackRate;
@end

/// The size a frame of videoWidth x videoHeight is delivered at to fit
/// into boxWidth x boxHeight: its shape kept, never larger than the video.
/// A box of zero (or one the video fits into) gives the video's own size.
void StreamPlayerVideoOutputSize(int videoWidth, int videoHeight,
                                 int boxWidth, int boxHeight,
                                 int *outWidth, int *outHeight);

/// The picture format a video decoder is asked for, out of the FFmpeg pixel
/// formats it offers (a list ending in -1, AV_PIX_FMT_NONE): VA-API when
/// hardware is YES and it is offered, otherwise the first format decoded in
/// software.  -1 when none is left.
int StreamPlayerPickPixelFormat(const int *formats, BOOL hardware);

/// What the playback thread does next with the decoded sound and pictures
/// it holds: they leave in the order of their media times, so that a long
/// block of sound read at once cannot hold back the pictures inside it.
typedef enum {
    StreamPlayerOutputNothing,  // read on: what comes next is not decoded yet
    StreamPlayerOutputSound,
    StreamPlayerOutputPicture
} StreamPlayerOutput;

typedef struct {
    BOOL hasSound;        // a sound frame is held, starting at soundTime
    double soundTime;
    BOOL soundFull;       // no room for another
    BOOL soundToCome;     // the stream may still decode sound
    BOOL hasPicture;      // a picture is held, shown at pictureTime
    double pictureTime;
    BOOL pictureFull;
    BOOL pictureToCome;
    double clock;         // the media clock now
} StreamPlayerOutputState;

StreamPlayerOutput StreamPlayerNextOutput(StreamPlayerOutputState state);

/// The FFmpeg decoder that hands a stream of the given codec (an FFmpeg
/// AVCodecID) to a V4L2 decoder device - the video block of a Raspberry Pi
/// or another board on Linux - or NULL where FFmpeg has none for it.
const char *StreamPlayerMemToMemDecoderName(int codecID);

/**
 * Plays audio and video from files and network streams with FFmpeg, sound
 * through libao.  Playback runs on a thread of its own.
 *
 * Audio sets the pace while it goes to the sound device.  Without one
 * (video-only files, no usable device, or usesAudioDevice NO) the wall
 * clock does, so playback still runs in real time.
 */
@interface StreamPlayer : NSObject <MediaPlayback>
{
@private
    // FFmpeg/libao internals (opaque pointers)
    void *_formatCtx;      // AVFormatContext *
    void *_codecCtx;       // AVCodecContext *
    void *_swrCtx;         // SwrContext *
    void *_frame;          // AVFrame *
    void *_packet;         // AVPacket *
    void *_aoDev;          // ao_device *
    int _audioStreamIndex;
    int _audioSampleRate;

    // Video FFmpeg internals
    int _videoStreamIndex;
    void *_videoCodecCtx;  // AVCodecContext *
    void *_videoFrame;     // AVFrame *
    void *_swsCtx;         // SwsContext *, made for the size delivered
    // Set from the main thread, read by the playback thread
    atomic_int _videoBoxWidth;
    atomic_int _videoBoxHeight;
    // Playback thread: the size frames are delivered at
    int _outWidth;
    int _outHeight;
    uint8_t *_rgbBuffer;
    int _rgbBufferSize;
    int _rgbLinesize;
    double _videoTimeBase;

    // Playback state
    NSThread *_playbackThread;
    volatile BOOL _shouldStop;
    // Written by the playback thread as it starts and ends, read anywhere
    atomic_bool _isPlaying;
    // The generation of the stream the playback thread decodes: what it
    // reports is tagged with it, not with whatever is current by then
    NSUInteger _threadGeneration;
    int _decodeErrorCount;
    volatile BOOL _paused;
    volatile BOOL _connecting;
    id _attempt;           // StreamOpenAttempt of the current stream
    NSCondition *_pauseCondition;

    // Position.  The media clock is the playback position in seconds; it
    // is advanced by audio when the sound device paces playback, otherwise
    // by the wall clock from _clockOrigin.
    volatile double _position;
    double _streamStart;
    double _totalDuration;
    double _clockOrigin;
    BOOL _clockFromWall;
    NSLock *_seekLock;
    double _seekTarget;    // < 0: no seek pending

    // Audio buffer
    void *_audioBuffer;
    int _audioBufferSize;

    // Fade: a gain ramp on top of the volume, from _fadeFrom at
    // _fadeStart to _fadeTo after _fadeDuration (monotonic seconds)
    float _fadeFrom;
    float _fadeTo;
    double _fadeStart;
    double _fadeDuration;

    // Properties
    float _volume;
    BOOL _muted;
    BOOL _usesAudioDevice;
    BOOL _usesHardwareDecoding;
    // Playback thread: the decoder is the graphics card's (VA-API); after
    // it failed, video goes on in software from the next keyframe
    BOOL _decodesInHardware;
    BOOL _needsSoftwareDecoder;
    BOOL _videoWaitsForKeyframe;
    void *_transferFrame;  // AVFrame *, the picture copied from the card
    // Playback thread: decoded sound and pictures, sent on in the order
    // of their times (FrameQueue *)
    void *_soundQueue;
    void *_pictureQueue;
    BOOL _hasVideo;
    int _videoWidth;
    int _videoHeight;
    NSString *_currentURL;

    // Delegate (assigned - not retained to avoid cycles)
    id<StreamPlayerDelegate> _delegate;

    // Audio output: the libao driver (nil: its default) and, after the
    // device went away, whether the playback thread opens it again
    NSString *_audioDriverName;
    volatile BOOL _reopenDevice;
    // Playback thread only: the media time decoded so far, and the origin
    // of the clock the listener hears it by - their difference is the
    // sound still queued, which a read may take before the stream runs dry
    double _decodedUntil;
    double _listenOrigin;

    // ICY metadata tracking
    NSDictionary *_lastMetadata;

    // Set from the main thread, used on the playback thread; guarded by
    // _processorLock so it is never released while it runs
    id<StreamPlayerAudioProcessor> _audioProcessor;
    NSLock *_processorLock;

    // Speed: set from the main thread, applied by the playback thread to
    // the sound it sends to the device (PlayerTimeStretch)
    volatile float _playbackRate;
    volatile BOOL _stretchNeedsReset;
    void *_stretch;          // PlayerTimeStretch *, playback thread
    int16_t *_stretchBuffer;
    int _stretchBufferFrames;

    // Generation counter - incremented by each openURL: so that delegate
    // messages still on their way from the previous stream are dropped.
    volatile NSUInteger _generation;
    // A frame is on its way to the main thread; later frames are dropped
    // instead of piling up behind a slow display.
    volatile BOOL _framePending;
}

@property (nonatomic, assign) id<StreamPlayerDelegate> delegate;
@property (nonatomic, readonly) BOOL isPlaying;
@property (nonatomic, assign) float volume;   // 0.0 - 1.0
@property (nonatomic, assign) BOOL muted;
/// NO plays silently, paced by the wall clock.  Takes effect at the next
/// -openURL:error:.  Default YES.
@property (nonatomic, assign) BOOL usesAudioDevice;
/// Decode video on the graphics card through VA-API where it can, and in
/// software where it cannot or fails.  Taken from the PlayerHardwareDecoding
/// default (YES when unset); applies to streams opened afterwards.
@property (nonatomic, assign) BOOL usesHardwareDecoding;
/// NO while the open stream plays silently for lack of a sound output.
@property (nonatomic, readonly) BOOL hasAudioDevice;
/// The libao driver to play through ("alsa", "null"...); nil: libao's
/// default.  Takes effect at the next stream.
@property (nonatomic, copy) NSString *audioDriverName;
/// Processes every frame heard, before the volume applies; retained.
@property (retain) id<StreamPlayerAudioProcessor> audioProcessor;
/// 1 plays at normal speed; 0.5 to 3 play slower or faster at the same
/// pitch.  Applies at once.  The sound device paces the faster speed:
/// played silently (no device), a stream keeps its normal speed.
@property (nonatomic, assign) float playbackRate;
@property (nonatomic, readonly, copy) NSString *currentURL;
/// YES if the stream contains a video track.
@property (nonatomic, readonly) BOOL hasVideo;
/// Width of the video track (0 if no video).
@property (nonatomic, readonly) int videoWidth;
/// Height of the video track (0 if no video).
@property (nonatomic, readonly) int videoHeight;
/// Current playback position in seconds.
@property (nonatomic, readonly) NSTimeInterval currentTime;
/// Total duration in seconds (0 if unknown / indeterminate).
@property (nonatomic, readonly) NSTimeInterval duration;

/// Open a stream URL (http, https, rtsp, file path, etc.)
- (BOOL)openURL:(NSString *)urlString error:(NSError **)error;
/// Opens the stream on the playback thread and plays it; returns at once.
/// The delegate hears -streamPlayerDidStartPlaying: or
/// -streamPlayer:didFailWithError: when the stream is open or cannot be.
/// -close (or another stream) abandons the attempt without either message.
- (void)playURL:(NSString *)urlString;
/// YES between -playURL: and the stream being open (or failing).
- (BOOL)isConnecting;
/// Start playback, or resume after -pause.
- (void)play;
- (void)pause;
/// Moves the position; works while playing, paused, or before -play.
- (void)seekToTime:(NSTimeInterval)seconds;
/// Gain applied on top of the volume, for fading in and out; 1 by default.
- (float)fadeGain;
- (void)setFadeGain:(float)gain;
/// Moves the fade gain smoothly to the target over the duration.
- (void)fadeToGain:(float)gain duration:(NSTimeInterval)duration;
/// Stop playback and wait until the playback thread no longer uses the
/// stream.  The thread itself may still be exiting.
- (void)stop;
/// Stop and release all resources of the stream.
- (void)close;

@end

#endif /* StreamPlayer_h */
