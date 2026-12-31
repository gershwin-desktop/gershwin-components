/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "StreamPlayer.h"
#include "PlayerTimeStretch.h"

#include <time.h>
#include <ao/ao.h>
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libswresample/swresample.h>
#include <libavutil/opt.h>
#include <libavutil/imgutils.h>
#include <libavutil/hwcontext.h>
#include <libavutil/pixdesc.h>
#include <math.h>
#include <libswscale/swscale.h>

// How far decoding may run ahead of the wall clock.  Keeps the position
// display smooth without letting a paused or stopped stream lag behind.
static const double kWallClockLead = 0.05;

// A frame this far ahead of the clock has a broken timestamp; waiting for
// it would freeze playback.
static const double kMaxFrameWait = 2.0;

// Decoded frames waiting for their turn (StreamPlayerNextOutput).  Sound
// covers a whole Matroska block and the pictures decoded alongside it;
// each held picture is a surface of the graphics card's.
enum { kSoundQueueCapacity = 64, kPictureQueueCapacity = 8 };

typedef struct {
    AVFrame *frames[kSoundQueueCapacity];
    double times[kSoundQueueCapacity];
    double ends[kSoundQueueCapacity];
    int capacity;
    int head;
    int count;
} FrameQueue;

static FrameQueue *frameQueueCreate(int capacity)
{
    FrameQueue *queue = calloc(1, sizeof(FrameQueue));
    if (queue) {
        queue->capacity = capacity;
    }
    return queue;
}

static BOOL frameQueueIsFull(FrameQueue *queue)
{
    return queue->count >= queue->capacity;
}

// Holds a reference to the frame's data; the decoder's frame is reused
static BOOL frameQueuePush(FrameQueue *queue, AVFrame *frame, double time, double end)
{
    if (frameQueueIsFull(queue)) {
        return NO;
    }
    AVFrame *held = av_frame_clone(frame);
    if (!held) {
        return NO;
    }
    int slot = (queue->head + queue->count) % queue->capacity;
    queue->frames[slot] = held;
    queue->times[slot] = time;
    queue->ends[slot] = end;
    queue->count++;
    return YES;
}

// The caller frees the frame
static AVFrame *frameQueuePop(FrameQueue *queue, double *time, double *end)
{
    if (queue->count == 0) {
        return NULL;
    }
    AVFrame *frame = queue->frames[queue->head];
    *time = queue->times[queue->head];
    *end = queue->ends[queue->head];
    queue->frames[queue->head] = NULL;
    queue->head = (queue->head + 1) % queue->capacity;
    queue->count--;
    return frame;
}

static void frameQueueClear(FrameQueue *queue)
{
    double time, end;
    AVFrame *frame;
    while ((frame = frameQueuePop(queue, &time, &end)) != NULL) {
        av_frame_free(&frame);
    }
    queue->head = 0;
}

static void frameQueueFree(FrameQueue *queue)
{
    if (queue) {
        frameQueueClear(queue);
        free(queue);
    }
}

static double monotonicSeconds(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec / 1e9;
}

static NSError *streamError(NSInteger code, NSString *description)
{
    return [NSError errorWithDomain:@"StreamPlayer"
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: description}];
}

// One opening of a stream.  It is cancelled on its own, so a playback
// thread still stuck in a host name lookup (which FFmpeg cannot interrupt)
// can be abandoned without the next stream waiting for it.
//
// It is also what FFmpeg's interrupt callback sees while a read waits for
// the network, so the playback thread notes there when a read began and
// how much sound was still queued then: a wait longer than that means the
// listener hears nothing, which is reported as buffering.
@interface StreamOpenAttempt : NSObject
{
@public
    volatile BOOL cancelled;
    volatile double readStart;   // 0: not reading
    double readLead;
    BOOL starving;
    StreamPlayer *player;        // not retained: the player outlives the thread
    NSUInteger generation;
    // A thread opens or plays this stream and uses the decoders.  Set before
    // the thread starts, cleared by it when it is done with them; guarded by
    // the player's _pauseCondition.
    BOOL threadUsesStream;
}
@end

@implementation StreamOpenAttempt
@end

@interface StreamPlayer ()
- (void)postToMain:(SEL)selector object:(id)object generation:(NSUInteger)generation;
@end

int StreamPlayerPickPixelFormat(const int *formats, BOOL hardware)
{
    const int *f;
    if (hardware) {
        for (f = formats; *f != AV_PIX_FMT_NONE; f++) {
            if (*f == AV_PIX_FMT_VAAPI) {
                return *f;
            }
        }
    }
    for (f = formats; *f != AV_PIX_FMT_NONE; f++) {
        const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get((enum AVPixelFormat)*f);
        if (desc && !(desc->flags & AV_PIX_FMT_FLAG_HWACCEL)) {
            return *f;
        }
    }
    return AV_PIX_FMT_NONE;
}

// Sound held back until the next picture is known: a Matroska block holds
// a quarter second of sound, and written in one go it would make every
// picture inside it late, which then all arrive at once and are dropped
StreamPlayerOutput StreamPlayerNextOutput(StreamPlayerOutputState state)
{
    if (state.hasPicture
        && (state.pictureTime <= state.clock
            || state.pictureFull
            || (state.hasSound && state.pictureTime <= state.soundTime)
            || (!state.hasSound && !state.soundToCome))) {
        return StreamPlayerOutputPicture;
    }
    if (state.hasSound
        && (state.hasPicture || state.soundFull || !state.pictureToCome)) {
        return StreamPlayerOutputSound;
    }
    return StreamPlayerOutputNothing;
}

// FFmpeg names these wrappers inconsistently (mpeg2_v4l2m2m decodes
// mpeg2video), so they are found by codec, not by a name made up here
const char *StreamPlayerMemToMemDecoderName(int codecID)
{
    void *iter = NULL;
    const AVCodec *codec;
    if (codecID == AV_CODEC_ID_NONE) {
        return NULL;
    }
    while ((codec = av_codec_iterate(&iter)) != NULL) {
        if (av_codec_is_decoder(codec) && (int)codec->id == codecID
            && codec->wrapper_name && strcmp(codec->wrapper_name, "v4l2m2m") == 0) {
            return codec->name;
        }
    }
    return NULL;
}

// FFmpeg asks again without VA-API when the card cannot decode the stream
// (an unsupported profile, say), so software takes over by itself there
static enum AVPixelFormat chooseVideoFormat(AVCodecContext *ctx,
                                            const enum AVPixelFormat *formats)
{
    int choices[64];
    int count = 0;
    while (formats[count] != AV_PIX_FMT_NONE && count < 63) {
        choices[count] = formats[count];
        count++;
    }
    choices[count] = AV_PIX_FMT_NONE;
    return (enum AVPixelFormat)StreamPlayerPickPixelFormat(choices, ctx->hw_device_ctx != NULL);
}

static BOOL codecDecodesWithVAAPI(const AVCodec *codec)
{
    int i;
    const AVCodecHWConfig *config;
    for (i = 0; (config = avcodec_get_hw_config(codec, i)) != NULL; i++) {
        if ((config->methods & AV_CODEC_HW_CONFIG_METHOD_HW_DEVICE_CTX)
            && config->device_type == AV_HWDEVICE_TYPE_VAAPI) {
            return YES;
        }
    }
    return NO;
}

void StreamPlayerVideoOutputSize(int videoWidth, int videoHeight,
                                 int boxWidth, int boxHeight,
                                 int *outWidth, int *outHeight)
{
    *outWidth = MAX(0, videoWidth);
    *outHeight = MAX(0, videoHeight);
    if (videoWidth <= 0 || videoHeight <= 0 || boxWidth <= 0 || boxHeight <= 0
        || (boxWidth >= videoWidth && boxHeight >= videoHeight)) {
        return;
    }
    double scale = MIN((double)boxWidth / videoWidth, (double)boxHeight / videoHeight);
    *outWidth = MAX(1, (int)lround(videoWidth * scale));
    *outHeight = MAX(1, (int)lround(videoHeight * scale));
}

@implementation StreamPlayer

@synthesize delegate = _delegate;
@synthesize audioDriverName = _audioDriverName;
@synthesize volume = _volume;
@synthesize muted = _muted;
@synthesize usesAudioDevice = _usesAudioDevice;
@synthesize usesHardwareDecoding = _usesHardwareDecoding;
@synthesize hasVideo = _hasVideo;
@synthesize videoWidth = _videoWidth;
@synthesize videoHeight = _videoHeight;

// Lets a blocking network read give up as soon as its attempt is
// cancelled, instead of holding -stop until FFmpeg's timeout.
static int interruptCallback(void *opaque)
{
    StreamOpenAttempt *attempt = (StreamOpenAttempt *)opaque;
    if (attempt->cancelled) {
        return 1;
    }
    double start = attempt->readStart;
    if (start > 0 && !attempt->starving && monotonicSeconds() - start > attempt->readLead) {
        attempt->starving = YES;
        [attempt->player postToMain:@selector(mainDidChangeBuffering:)
                             object:[NSNumber numberWithBool:YES]
                         generation:attempt->generation];
    }
    return 0;
}

+ (void)initialize
{
    if (self == [StreamPlayer class]) {
        // Once per process: libao keeps global driver state, so a second
        // player must not initialize or shut it down again.
        ao_initialize();
    }
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _volume = 1.0f;
        _playbackRate = 1.0f;
        _fadeFrom = 1.0f;
        _fadeTo = 1.0f;
        _usesAudioDevice = YES;
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        _usesHardwareDecoding = [defaults objectForKey:@"PlayerHardwareDecoding"] == nil
            || [defaults boolForKey:@"PlayerHardwareDecoding"];
        _pauseCondition = [[NSCondition alloc] init];
        _attempt = [[StreamOpenAttempt alloc] init];
        _seekLock = [[NSLock alloc] init];
        _processorLock = [[NSLock alloc] init];
        _seekTarget = -1.0;
        _audioStreamIndex = -1;
        _videoStreamIndex = -1;
        _soundQueue = frameQueueCreate(kSoundQueueCapacity);
        _pictureQueue = frameQueueCreate(kPictureQueueCapacity);
        if (!_soundQueue || !_pictureQueue) {
            [self release];
            return nil;
        }
    }
    return self;
}

- (void)dealloc
{
    [self close];
    [_audioDriverName release];
    [_attempt release];
    [_pauseCondition release];
    [_seekLock release];
    [_audioProcessor release];
    [_processorLock release];
    frameQueueFree(_soundQueue);
    frameQueueFree(_pictureQueue);
    if (_stretch) {
        PlayerTimeStretchFree((PlayerTimeStretch *)_stretch);
        free(_stretch);
    }
    free(_stretchBuffer);
    [super dealloc];
}

#pragma mark - Properties

- (id<StreamPlayerAudioProcessor>)audioProcessor
{
    [_processorLock lock];
    id<StreamPlayerAudioProcessor> p = [[_audioProcessor retain] autorelease];
    [_processorLock unlock];
    return p;
}

- (void)setAudioProcessor:(id<StreamPlayerAudioProcessor>)processor
{
    [processor retain];
    [_processorLock lock];
    id<StreamPlayerAudioProcessor> old = _audioProcessor;
    _audioProcessor = processor;
    [_processorLock unlock];
    // Released outside the lock: the last release may take time
    [old release];
}

- (BOOL)isPlaying
{
    return atomic_load(&_isPlaying);
}

- (void)setVolume:(float)volume
{
    if (volume < 0.0f) volume = 0.0f;
    if (volume > 1.0f) volume = 1.0f;
    _volume = volume;
}

#pragma mark - Fading

- (float)fadeGainAt:(double)time
{
    @synchronized(self) {
        if (_fadeDuration <= 0.0 || time >= _fadeStart + _fadeDuration) {
            return _fadeTo;
        }
        double t = MAX(0.0, (time - _fadeStart) / _fadeDuration);
        // Smoothstep, so a fade starts and ends gently
        double eased = t * t * (3.0 - 2.0 * t);
        return _fadeFrom + (float)((_fadeTo - _fadeFrom) * eased);
    }
}

- (float)fadeGain
{
    return [self fadeGainAt:monotonicSeconds()];
}

- (void)setFadeGain:(float)gain
{
    [self fadeToGain:gain duration:0.0];
}

- (void)fadeToGain:(float)gain duration:(NSTimeInterval)duration
{
    double now = monotonicSeconds();
    float current = [self fadeGainAt:now];
    @synchronized(self) {
        _fadeFrom = current;
        _fadeTo = MAX(0.0f, MIN(1.0f, gain));
        _fadeStart = now;
        _fadeDuration = MAX(0.0, duration);
    }
}

- (void)setCurrentURL:(NSString *)url
{
    if (_currentURL != url) {
        [_currentURL release];
        _currentURL = [url copy];
    }
}

- (float)playbackRate
{
    return _playbackRate;
}

- (void)setPlaybackRate:(float)rate
{
    if (!(rate > 0)) {
        rate = 1.0f;
    }
    // The wall clock goes on from where it is, at the new rate
    BOOL running = _clockFromWall && atomic_load(&_isPlaying) && !_paused;
    double position = running ? [self wallClockPosition] : 0.0;
    _playbackRate = MAX(0.5f, MIN(3.0f, rate));
    if (running) {
        [self anchorClockAt:position];
    }
}

- (NSString *)currentURL
{
    return [[_currentURL retain] autorelease];
}

// Without the sound device the wall clock is the media clock, going at
// the playback rate: a second of real time is RATE seconds of media.
- (double)wallRate
{
    float rate = _playbackRate;
    return rate > 0.0f ? rate : 1.0;
}

- (double)wallElapsed
{
    return (monotonicSeconds() - _clockOrigin) * [self wallRate];
}

- (void)anchorClockAt:(double)mediaTime
{
    _clockOrigin = monotonicSeconds() - mediaTime / [self wallRate];
}

- (double)wallClockPosition
{
    double t = [self wallElapsed];
    if (t < 0.0) {
        t = 0.0;
    }
    if (_totalDuration > 0.0 && t > _totalDuration) {
        t = _totalDuration;
    }
    return t;
}

- (NSTimeInterval)currentTime
{
    if (_clockFromWall && atomic_load(&_isPlaying) && !_paused) {
        return [self wallClockPosition];
    }
    return _position;
}

- (NSTimeInterval)duration
{
    return _totalDuration;
}

#pragma mark - Public API

- (BOOL)openURL:(NSString *)urlString error:(NSError **)error
{
    if (urlString == nil || [urlString length] == 0) {
        if (error) *error = streamError(-1, NSLocalizedString(@"URL is nil or empty", @""));
        return NO;
    }

    [self close];
    _generation++;
    _shouldStop = NO;
    [_attempt release];
    _attempt = [[StreamOpenAttempt alloc] init];
    return [self openStream:urlString attempt:_attempt error:error];
}

- (void)playURL:(NSString *)urlString
{
    [self close];
    _generation++;
    _shouldStop = NO;
    _connecting = YES;
    [self setCurrentURL:urlString];
    [_attempt release];
    _attempt = [[StreamOpenAttempt alloc] init];
    ((StreamOpenAttempt *)_attempt)->threadUsesStream = YES;

    // Connecting to a network stream can take seconds; the playback thread
    // does it, so the caller's run loop keeps going.
    _playbackThread = [[NSThread alloc] initWithTarget:self
                                              selector:@selector(openAndPlay:)
                                                object:@[urlString, @(_generation), _attempt]];
    [_playbackThread start];
}

- (BOOL)isConnecting
{
    return _connecting;
}

- (void)openAndPlay:(NSArray *)args
{
    @autoreleasepool {
        NSString *urlString = [args objectAtIndex:0];
        NSUInteger generation = [[args objectAtIndex:1] unsignedIntegerValue];
        StreamOpenAttempt *attempt = [args objectAtIndex:2];
        NSError *error = nil;
        BOOL opened = [self openStream:urlString attempt:attempt error:&error];

        if (attempt->cancelled) {
            // Abandoned while connecting: the player has moved on and owns
            // nothing of this attempt any more
            [self threadIsDoneWith:attempt];
            return;
        }
        if (!opened) {
            _connecting = NO;
            [self threadIsDoneWith:attempt];
            [self postToMain:@selector(mainDidFail:)
                      object:error ?: streamError(-1, NSLocalizedString(@"Cannot open the stream", @""))
                  generation:generation];
            return;
        }

        _decodeErrorCount = 0;
        [self anchorClockAt:_position];
        atomic_store(&_isPlaying, YES);
        _connecting = NO;
        [self postToMain:@selector(mainDidStart:) object:nil generation:generation];
        [self playbackLoop];
    }
}

// Opens the stream and its decoders; the caller has closed the previous one.
// The network part works on a context of its own, which becomes the
// player's only if the attempt has not been cancelled meanwhile.
- (BOOL)openStream:(NSString *)urlString
           attempt:(StreamOpenAttempt *)attempt
             error:(NSError **)error
{
    const char *url = [urlString UTF8String];
    AVFormatContext *fmtCtx = avformat_alloc_context();
    if (!fmtCtx) {
        if (error) *error = streamError(1, NSLocalizedString(@"Failed to allocate format context", @""));
        return NO;
    }
    fmtCtx->interrupt_callback.callback = interruptCallback;
    fmtCtx->interrupt_callback.opaque = attempt;

    // Network options; ignored for local files
    AVDictionary *opts = NULL;
    av_dict_set(&opts, "timeout", "15000000", 0);   // 15 s timeout
    av_dict_set(&opts, "reconnect", "1", 0);
    av_dict_set(&opts, "reconnect_streamed", "1", 0);
    av_dict_set(&opts, "reconnect_delay_max", "5", 0);
    av_dict_set(&opts, "icy", "1", 0);               // ICY metadata (StreamTitle)

    int ret = avformat_open_input(&fmtCtx, url, NULL, &opts);
    av_dict_free(&opts);
    if (ret < 0) {
        char errBuf[256];
        av_strerror(ret, errBuf, sizeof(errBuf));
        NSLog(@"[StreamPlayer] cannot open %@: %s", urlString, errBuf);
        if (error) {
            *error = streamError(ret, [NSString stringWithFormat:@"%s", errBuf]);
        }
        return NO;   // avformat_open_input frees the context on failure
    }

    ret = avformat_find_stream_info(fmtCtx, NULL);
    if (ret < 0) {
        if (error) *error = streamError(ret, NSLocalizedString(@"The stream format is not recognized", @""));
        avformat_close_input(&fmtCtx);
        return NO;
    }

    @synchronized(self) {
        if (attempt->cancelled) {
            avformat_close_input(&fmtCtx);
            return NO;
        }
        _formatCtx = fmtCtx;
    }

    _totalDuration = (fmtCtx->duration > 0) ? (double)fmtCtx->duration / AV_TIME_BASE : 0.0;
    _streamStart = (fmtCtx->start_time != AV_NOPTS_VALUE)
        ? (double)fmtCtx->start_time / AV_TIME_BASE : 0.0;

    [_lastMetadata release];
    _lastMetadata = [[self formatMetadata] retain];

    [self openAudioStream];
    [self openVideoStream];

    if (_audioStreamIndex < 0 && !_hasVideo) {
        if (error) *error = streamError(2, NSLocalizedString(@"The file contains neither audio nor video", @""));
        [self freeStream];
        return NO;
    }

    _packet = av_packet_alloc();
    if (!_packet) {
        if (error) *error = streamError(6, NSLocalizedString(@"Failed to allocate packet", @""));
        [self freeStream];
        return NO;
    }

    _clockFromWall = (_aoDev == NULL);
    _position = 0.0;
    [self setCurrentURL:urlString];
    return YES;
}

- (void)openAudioStream
{
    AVFormatContext *fmtCtx = (AVFormatContext *)_formatCtx;
    int index = av_find_best_stream(fmtCtx, AVMEDIA_TYPE_AUDIO, -1, -1, NULL, 0);
    if (index < 0) {
        return;
    }
    AVCodecParameters *par = fmtCtx->streams[index]->codecpar;
    const AVCodec *codec = avcodec_find_decoder(par->codec_id);
    if (!codec) {
        NSLog(@"[StreamPlayer] no decoder for audio codec %d", par->codec_id);
        return;
    }
    AVCodecContext *ctx = avcodec_alloc_context3(codec);
    if (!ctx || avcodec_parameters_to_context(ctx, par) < 0
        || avcodec_open2(ctx, codec, NULL) < 0) {
        NSLog(@"[StreamPlayer] cannot open audio decoder");
        avcodec_free_context(&ctx);
        return;
    }

    AVChannelLayout outLayout = AV_CHANNEL_LAYOUT_STEREO;
    SwrContext *swr = NULL;
    if (swr_alloc_set_opts2(&swr, &outLayout, AV_SAMPLE_FMT_S16, ctx->sample_rate,
                            &ctx->ch_layout, ctx->sample_fmt, ctx->sample_rate,
                            0, NULL) < 0 || swr_init(swr) < 0) {
        NSLog(@"[StreamPlayer] cannot set up the audio resampler");
        swr_free(&swr);
        avcodec_free_context(&ctx);
        return;
    }

    _audioStreamIndex = index;
    _audioSampleRate = ctx->sample_rate;
    _codecCtx = ctx;
    _swrCtx = swr;
    _frame = av_frame_alloc();

    if (_usesAudioDevice) {
        [self openAudioDevice];
    }
}

// Without a device the stream plays silently, paced by the wall clock
- (void)openAudioDevice
{
    int driver = _audioDriverName ? ao_driver_id([_audioDriverName UTF8String])
                                  : ao_default_driver_id();
    if (driver < 0) {
        NSLog(@"[StreamPlayer] no audio output driver, playing silently");
        return;
    }
    ao_sample_format aoFmt;
    memset(&aoFmt, 0, sizeof(aoFmt));
    aoFmt.bits = 16;
    aoFmt.channels = 2;
    aoFmt.rate = _audioSampleRate;
    aoFmt.byte_format = AO_FMT_NATIVE;
    _aoDev = ao_open_live(driver, &aoFmt, NULL);
    if (!_aoDev) {
        NSLog(@"[StreamPlayer] cannot open the audio device, playing silently");
    }
}

- (void)openVideoStream
{
    AVFormatContext *fmtCtx = (AVFormatContext *)_formatCtx;
    int index = av_find_best_stream(fmtCtx, AVMEDIA_TYPE_VIDEO, -1, -1, NULL, 0);
    if (index < 0) {
        return;
    }
    AVStream *stream = fmtCtx->streams[index];
    // Cover art in audio files is an "attached picture", not video
    if (stream->disposition & AV_DISPOSITION_ATTACHED_PIC) {
        return;
    }
    AVCodecParameters *par = stream->codecpar;
    const AVCodec *codec = avcodec_find_decoder(par->codec_id);
    if (!codec) {
        return;
    }
    AVCodecContext *ctx = [self openVideoDecoder:codec parameters:par
                                        hardware:_usesHardwareDecoding];
    if (!ctx) {
        return;
    }
    _videoStreamIndex = index;
    _videoCodecCtx = ctx;
    _videoWidth = par->width;
    _videoHeight = par->height;
    _videoTimeBase = av_q2d(stream->time_base);
    // The scaler and the picture buffer are made for the first frame, at
    // the size it is shown at
    _videoFrame = av_frame_alloc();
    _hasVideo = YES;
}

// The graphics card decodes where VA-API is there and knows the codec; a
// V4L2 decoder device (the video block of a Raspberry Pi or another board
// on Linux) where the card cannot; otherwise all cores do
- (AVCodecContext *)openVideoDecoder:(const AVCodec *)codec
                          parameters:(AVCodecParameters *)par
                            hardware:(BOOL)hardware
{
    AVCodecContext *ctx = avcodec_alloc_context3(codec);
    if (!ctx || avcodec_parameters_to_context(ctx, par) < 0) {
        NSLog(@"[StreamPlayer] cannot open video decoder");
        avcodec_free_context(&ctx);
        return NULL;
    }
    // The decoder runs on one core unless told otherwise, and one core
    // cannot keep up with 4K: let it use them all
    ctx->thread_count = 0;
    ctx->thread_type = FF_THREAD_FRAME | FF_THREAD_SLICE;

    BOOL inHardware = NO;
    if (hardware && codecDecodesWithVAAPI(codec)) {
        AVBufferRef *device = NULL;
        if (av_hwdevice_ctx_create(&device, AV_HWDEVICE_TYPE_VAAPI, NULL, NULL, 0) == 0) {
            ctx->hw_device_ctx = device;
            ctx->get_format = chooseVideoFormat;
            // Held pictures keep their surfaces from the decoder's pool
            ctx->extra_hw_frames = kPictureQueueCapacity;
            inHardware = YES;
        }
    }
    if (hardware && !inHardware) {
        AVCodecContext *device = [self openMemToMemDecoderFor:codec parameters:par];
        if (device) {
            avcodec_free_context(&ctx);
            return device;
        }
    }
    if (avcodec_open2(ctx, codec, NULL) < 0) {
        avcodec_free_context(&ctx);
        if (inHardware) {
            return [self openVideoDecoder:codec parameters:par hardware:NO];
        }
        NSLog(@"[StreamPlayer] cannot open video decoder");
        return NULL;
    }
    _decodesInHardware = inHardware;
    NSLog(@"[StreamPlayer] decoding %s video %s", codec->name,
          inHardware ? "with VA-API" : "in software");
    return ctx;
}

// FFmpeg opens the decoder only where a device for the codec exists; its
// pictures arrive in memory, like those of the software decoder
- (AVCodecContext *)openMemToMemDecoderFor:(const AVCodec *)codec
                                parameters:(AVCodecParameters *)par
{
    const AVCodec *m2m = [self memToMemDecoderFor:codec];
    if (!m2m) {
        return NULL;
    }
    AVCodecContext *ctx = avcodec_alloc_context3(m2m);
    if (!ctx || avcodec_parameters_to_context(ctx, par) < 0
        || avcodec_open2(ctx, m2m, NULL) < 0) {
        avcodec_free_context(&ctx);
        return NULL;
    }
    _decodesInHardware = YES;
    NSLog(@"[StreamPlayer] decoding %s video with V4L2 (%s)", codec->name, m2m->name);
    return ctx;
}

- (const AVCodec *)memToMemDecoderFor:(const AVCodec *)codec
{
    const char *name = StreamPlayerMemToMemDecoderName(codec->id);
    return name ? avcodec_find_decoder_by_name(name) : NULL;
}

// The card refused a packet or its picture could not be copied: the
// stream goes on in software, from the next keyframe so that no frame is
// decoded without the one it builds on
- (void)switchToSoftwareDecoder
{
    AVFormatContext *fmtCtx = (AVFormatContext *)_formatCtx;
    AVCodecParameters *par = fmtCtx->streams[_videoStreamIndex]->codecpar;
    const AVCodec *codec = avcodec_find_decoder(par->codec_id);
    AVCodecContext *ctx = codec ? [self openVideoDecoder:codec parameters:par hardware:NO] : NULL;
    _needsSoftwareDecoder = NO;
    avcodec_free_context((AVCodecContext **)&_videoCodecCtx);
    _videoCodecCtx = ctx;
    _videoWaitsForKeyframe = YES;
    NSLog(@"[StreamPlayer] VA-API failed, decoding video in software");
}

- (NSDictionary *)formatMetadata
{
    AVFormatContext *fmtCtx = (AVFormatContext *)_formatCtx;
    NSMutableDictionary *meta = [NSMutableDictionary dictionary];
    AVDictionaryEntry *tag = NULL;
    while ((tag = av_dict_get(fmtCtx->metadata, "", tag, AV_DICT_IGNORE_SUFFIX)) != NULL) {
        NSString *key = [NSString stringWithUTF8String:tag->key];
        NSString *val = [NSString stringWithUTF8String:tag->value];
        if (key && val) {
            [meta setObject:val forKey:key];
        }
    }
    return meta;
}

- (BOOL)hasAudioDevice
{
    return _aoDev != NULL;
}

- (void)play
{
    if (atomic_load(&_isPlaying)) {
        if (_paused) {
            [_pauseCondition lock];
            [self anchorClockAt:_position];
            _paused = NO;
            [_pauseCondition broadcast];
            [_pauseCondition unlock];
        }
        return;
    }
    // A thread still opening the stream, or still finishing it, owns the
    // decoders; a second one must not start on them
    if (!_formatCtx || [self threadUsesStream]) {
        return;
    }

    // The thread that reached the end of the stream is done with it
    [_playbackThread release];
    _playbackThread = nil;

    _shouldStop = NO;
    _paused = NO;
    atomic_store(&_isPlaying, YES);
    _decodeErrorCount = 0;
    [self anchorClockAt:_position];
    ((StreamOpenAttempt *)_attempt)->threadUsesStream = YES;

    _playbackThread = [[NSThread alloc] initWithTarget:self
                                              selector:@selector(playbackLoop)
                                                object:nil];
    [_playbackThread start];

    [self notifyStart];
}

- (void)notifyStart
{
    if ([_delegate respondsToSelector:@selector(streamPlayerDidStartPlaying:)]) {
        [_delegate streamPlayerDidStartPlaying:self];
    }
    // Initial ICY metadata, so the UI can show StreamTitle right away
    if ([_lastMetadata count] > 0
        && [_delegate respondsToSelector:@selector(streamPlayer:didUpdateMetadata:)]) {
        [_delegate streamPlayer:self didUpdateMetadata:_lastMetadata];
    }
    if (_hasVideo
        && [_delegate respondsToSelector:@selector(streamPlayer:didDiscoverVideoWithWidth:height:)]) {
        [_delegate streamPlayer:self didDiscoverVideoWithWidth:_videoWidth height:_videoHeight];
    }
}

- (void)pause
{
    if (!atomic_load(&_isPlaying) || _paused) {
        return;
    }
    [_pauseCondition lock];
    if (_clockFromWall) {
        _position = [self wallClockPosition];
    }
    _paused = YES;
    [_pauseCondition unlock];
}

- (void)seekToTime:(NSTimeInterval)seconds
{
    if (seconds < 0.0) {
        seconds = 0.0;
    }
    // While a playback thread exists it owns the decoders - also while it
    // is still opening them, when the length is not known yet either - so
    // it seeks, and clamps, before its next read
    [_seekLock lock];
    BOOL threaded = (_playbackThread != nil);
    if (threaded) {
        _seekTarget = seconds;
        _position = seconds;
        [self anchorClockAt:seconds];
    }
    [_seekLock unlock];
    if (threaded || !_formatCtx) {
        return;
    }
    seconds = [self clampedSeekTime:seconds];
    _position = seconds;
    [self anchorClockAt:seconds];
    [self performSeekTo:seconds];
}

- (double)clampedSeekTime:(double)seconds
{
    if (_totalDuration > 0.0 && seconds > _totalDuration) {
        return _totalDuration;
    }
    return seconds;
}

- (void)stop
{
    BOOL abandon;
    @synchronized(self) {
        ((StreamOpenAttempt *)_attempt)->cancelled = YES;
        // Not open yet: the thread may be stuck in a host name lookup,
        // which would hold the caller for as long as that takes
        abandon = (_formatCtx == NULL);
    }
    [_pauseCondition lock];
    _shouldStop = YES;
    _paused = NO;
    [_pauseCondition broadcast];
    // Only until the thread is done with the decoders, never until it has
    // exited: its exit takes the lock of every NSConnection, and the caller
    // may hold one.  Distributed Objects runs the run loop inside a message
    // it sends with that lock held, and the menu action that ends up here can
    // arrive there.
    while (!abandon && ((StreamOpenAttempt *)_attempt)->threadUsesStream) {
        [_pauseCondition wait];
    }
    [_pauseCondition unlock];
    [_playbackThread release];
    _playbackThread = nil;
    atomic_store(&_isPlaying, NO);
    _connecting = NO;
}

- (BOOL)threadUsesStream
{
    [_pauseCondition lock];
    BOOL uses = ((StreamOpenAttempt *)_attempt)->threadUsesStream;
    [_pauseCondition unlock];
    return uses;
}

// The opening or playback thread, as the last thing it does with the stream:
// from here on the caller of -stop may free the decoders and the attempt, and
// -play may start another thread on them.
- (void)threadIsDoneWith:(StreamOpenAttempt *)attempt
{
    [_pauseCondition lock];
    attempt->threadUsesStream = NO;
    [_pauseCondition broadcast];
    [_pauseCondition unlock];
}

- (void)close
{
    [self stop];
    [self freeStream];
}

// Releases the stream's decoders and device; the playback thread is done
// with them (stopped, or this is that thread giving up during opening).
- (void)freeStream
{

    if (_audioBuffer) {
        free(_audioBuffer);
        _audioBuffer = NULL;
        _audioBufferSize = 0;
    }
    if (_frame) {
        av_frame_free((AVFrame **)&_frame);
    }
    if (_packet) {
        av_packet_free((AVPacket **)&_packet);
    }
    if (_swrCtx) {
        swr_free((SwrContext **)&_swrCtx);
    }
    if (_codecCtx) {
        avcodec_free_context((AVCodecContext **)&_codecCtx);
    }
    if (_formatCtx) {
        avformat_close_input((AVFormatContext **)&_formatCtx);
    }
    if (_aoDev) {
        ao_close((ao_device *)_aoDev);
        _aoDev = NULL;
    }
    if (_videoFrame) {
        av_frame_free((AVFrame **)&_videoFrame);
    }
    frameQueueClear(_soundQueue);
    frameQueueClear(_pictureQueue);
    if (_transferFrame) {
        av_frame_free((AVFrame **)&_transferFrame);
    }
    if (_swsCtx) {
        sws_freeContext((struct SwsContext *)_swsCtx);
        _swsCtx = NULL;
    }
    if (_rgbBuffer) {
        av_free(_rgbBuffer);
        _rgbBuffer = NULL;
    }
    if (_videoCodecCtx) {
        avcodec_free_context((AVCodecContext **)&_videoCodecCtx);
    }

    _rgbBufferSize = 0;
    _rgbLinesize = 0;
    _outWidth = 0;
    _outHeight = 0;
    _decodesInHardware = NO;
    _needsSoftwareDecoder = NO;
    _videoWaitsForKeyframe = NO;
    _audioStreamIndex = -1;
    _videoStreamIndex = -1;
    _hasVideo = NO;
    _videoWidth = 0;
    _videoHeight = 0;
    _decodeErrorCount = 0;
    _position = 0.0;
    _totalDuration = 0.0;
    _streamStart = 0.0;
    _seekTarget = -1.0;
    _framePending = NO;
    _reopenDevice = NO;
    [_lastMetadata release];
    _lastMetadata = nil;
    [self setCurrentURL:nil];
}

#pragma mark - Playback thread

- (void)playbackLoop
{
    @autoreleasepool {
        NSUInteger generation = _generation;
        _threadGeneration = generation;
        StreamOpenAttempt *attempt = _attempt;
        attempt->player = self;
        attempt->generation = generation;
        BOOL failed = NO;
        unsigned int packetCount = 0;
        _decodedUntil = _position;
        _listenOrigin = monotonicSeconds() - _position;

        while (!_shouldStop) {
            if (_reopenDevice) {
                // Played again after the device went away: it may be back
                _reopenDevice = NO;
                [self openAudioDevice];
                _clockFromWall = (_aoDev == NULL);
            }
            if ([self performPendingSeek]) {
                _decodedUntil = _position;
                _listenOrigin = monotonicSeconds() - _position;
            }

            if (_paused) {
                [_pauseCondition lock];
                while (_paused && !_shouldStop) {
                    [_pauseCondition wait];
                }
                [_pauseCondition unlock];
                // Nothing was queued while paused; the listener starts again
                _listenOrigin = monotonicSeconds() - _decodedUntil;
                continue;   // a seek may have come in while paused
            }

            @autoreleasepool {
                AVPacket *pkt = (AVPacket *)_packet;
                double now = monotonicSeconds();
                attempt->readLead = MAX(0.0, _decodedUntil - (now - _listenOrigin));
                attempt->readStart = now;
                int ret = av_read_frame((AVFormatContext *)_formatCtx, pkt);
                attempt->readStart = 0;
                if (attempt->starving) {
                    // Data again: what the listener missed is not made up for
                    attempt->starving = NO;
                    _listenOrigin = monotonicSeconds() - _decodedUntil;
                    [self postToMain:@selector(mainDidChangeBuffering:)
                              object:[NSNumber numberWithBool:NO]
                          generation:generation];
                }
                if (ret < 0) {
                    if (_shouldStop) {
                        break;
                    }
                    if (ret == AVERROR_EOF || ret == AVERROR(EAGAIN)) {
                        [self drainDecoders];
                        break;
                    }
                    char errBuf[256];
                    av_strerror(ret, errBuf, sizeof(errBuf));
                    [self postToMain:@selector(mainDidFail:)
                              object:streamError(ret, [NSString stringWithFormat:
                                  NSLocalizedString(@"Error reading stream: %s", @""), errBuf])
                          generation:generation];
                    failed = YES;
                    break;
                }

                if (pkt->stream_index == _audioStreamIndex) {
                    [self decodeAudioPacket:pkt];
                } else if (pkt->stream_index == _videoStreamIndex) {
                    [self decodeVideoPacket:pkt];
                }
                av_packet_unref(pkt);

                // Radio stations change StreamTitle as songs change
                if (++packetCount % 50 == 0) {
                    NSDictionary *meta = [self formatMetadata];
                    if (![_lastMetadata isEqualToDictionary:meta]) {
                        [_lastMetadata release];
                        _lastMetadata = [meta retain];
                        [self postToMain:@selector(mainDidUpdateMetadata:)
                                  object:meta
                              generation:generation];
                    }
                }
            }
        }

        if (!_shouldStop && !failed) {
            // The last packets were decoded a little ahead of time
            if (_clockFromWall) {
                [self waitForMediaTime:_totalDuration > 0 ? _totalDuration : _position
                                  lead:0.0];
                _position = [self wallClockPosition];
            }
            if (_totalDuration > 0.0) {
                _position = _totalDuration;
            }
        }
        BOOL ended = !_shouldStop;
        atomic_store(&_isPlaying, NO);
        // Before the message, so that its receiver can play again
        [self threadIsDoneWith:attempt];
        if (ended && !failed) {
            [self postToMain:@selector(mainDidStop:) object:nil generation:generation];
        }
    }
}

// Returns YES if it sought
- (BOOL)performPendingSeek
{
    [_seekLock lock];
    double target = _seekTarget;
    _seekTarget = -1.0;
    [_seekLock unlock];
    if (target < 0.0) {
        return NO;
    }
    target = [self clampedSeekTime:target];
    [self performSeekTo:target];
    [_seekLock lock];
    if (_seekTarget < 0.0) {
        [self anchorClockAt:target];
    }
    [_seekLock unlock];
    return YES;
}

- (void)performSeekTo:(double)seconds
{
    AVFormatContext *fmtCtx = (AVFormatContext *)_formatCtx;
    int64_t ts = (int64_t)((seconds + _streamStart) * AV_TIME_BASE);
    if (av_seek_frame(fmtCtx, -1, ts, AVSEEK_FLAG_BACKWARD) < 0) {
        NSLog(@"[StreamPlayer] seek to %.2f s failed", seconds);
        return;
    }
    if (_codecCtx) {
        avcodec_flush_buffers((AVCodecContext *)_codecCtx);
    }
    if (_videoCodecCtx) {
        avcodec_flush_buffers((AVCodecContext *)_videoCodecCtx);
    }
    frameQueueClear(_soundQueue);
    frameQueueClear(_pictureQueue);
    // Sound held for the speed belongs to the place left
    _stretchNeedsReset = YES;
    _position = seconds;
}

- (BOOL)seekPending
{
    return _seekTarget >= 0.0;
}

// Media time: audio position while the sound device paces playback,
// otherwise the wall clock.
- (double)masterClock
{
    return _clockFromWall ? [self wallElapsed] : _position;
}

// Sleeps until the media clock reaches t (minus lead).  Returns early on
// stop, pause and seek so that those take effect at once.
- (void)waitForMediaTime:(double)t lead:(double)lead
{
    if ([self waitWouldBeForABrokenTimestamp:t lead:lead]) {
        return;
    }
    while (!_shouldStop && !_paused && ![self seekPending]) {
        double remaining = t - lead - [self masterClock];
        if (remaining <= 0.0) {
            return;
        }
        [NSThread sleepForTimeInterval:MIN(remaining, 0.01)];
    }
}

// Without a sound device the wait is the only thing that keeps playback at
// its real speed, and decoding is always a few seconds ahead of it, so "far
// ahead of the clock" cannot mean a broken timestamp there; only a time
// beyond the end of the stream can.  A device paces playback itself, and a
// frame far ahead of its position means the sound has stalled - waiting for
// that one would freeze the picture, so it is skipped as before.
- (BOOL)waitWouldBeForABrokenTimestamp:(double)t lead:(double)lead
{
    if (_clockFromWall && _totalDuration > 0.0) {
        return t > _totalDuration + kMaxFrameWait;
    }
    return t - lead - [self masterClock] > kMaxFrameWait;
}

- (double)secondsOfFrame:(AVFrame *)frame timeBase:(double)timeBase
{
    if (frame->best_effort_timestamp == AV_NOPTS_VALUE || timeBase <= 0.0) {
        return -1.0;
    }
    return (double)frame->best_effort_timestamp * timeBase - _streamStart;
}

- (void)decodeAudioPacket:(AVPacket *)pkt
{
    AVCodecContext *ctx = (AVCodecContext *)_codecCtx;
    if (!ctx) {
        return;
    }
    int ret = avcodec_send_packet(ctx, pkt);
    if (ret < 0) {
        [self countDecodeError:ret generation:_threadGeneration];
        return;
    }
    [self receiveAudioFrames];
}

- (void)receiveAudioFrames
{
    AVCodecContext *ctx = (AVCodecContext *)_codecCtx;
    AVFrame *frame = (AVFrame *)_frame;
    AVFormatContext *fmtCtx = (AVFormatContext *)_formatCtx;
    double timeBase = av_q2d(fmtCtx->streams[_audioStreamIndex]->time_base);

    while (!_shouldStop && ![self seekPending]) {
        int ret = avcodec_receive_frame(ctx, frame);
        if (ret == AVERROR(EAGAIN) || ret == AVERROR_EOF) {
            return;
        }
        if (ret < 0) {
            [self countDecodeError:ret generation:_threadGeneration];
            return;
        }
        if (frame->nb_samples <= 0 || _audioSampleRate <= 0) {
            continue;
        }

        double frameLength = (double)frame->nb_samples / _audioSampleRate;
        double start = [self secondsOfFrame:frame timeBase:timeBase];
        if (start < 0.0) {
            start = _position;
        }
        double end = start + frameLength;
        // After a seek decoding restarts at the keyframe before the target
        if (end <= _position - 0.05 && !_clockFromWall) {
            continue;
        }

        if (!frameQueuePush(_soundQueue, frame, start, end)) {
            return;     // paused, stopped or seeking with no room left
        }
        [self sendHeldFramesAtEnd:NO];
    }
}

- (void)sendHeldFramesAtEnd:(BOOL)atEnd
{
    FrameQueue *sound = _soundQueue;
    FrameQueue *picture = _pictureQueue;
    while (!_shouldStop && !_paused && ![self seekPending]) {
        StreamPlayerOutputState state;
        memset(&state, 0, sizeof(state));
        state.hasSound = sound->count > 0;
        state.soundTime = state.hasSound ? sound->times[sound->head] : 0.0;
        state.soundFull = frameQueueIsFull(sound);
        state.soundToCome = !atEnd && _codecCtx != NULL;
        state.hasPicture = picture->count > 0;
        state.pictureTime = state.hasPicture ? picture->times[picture->head] : 0.0;
        state.pictureFull = frameQueueIsFull(picture);
        state.pictureToCome = !atEnd && _videoCodecCtx != NULL;
        state.clock = [self masterClock];

        StreamPlayerOutput output = StreamPlayerNextOutput(state);
        if (output == StreamPlayerOutputNothing) {
            return;
        }
        double time, end;
        AVFrame *frame = frameQueuePop(output == StreamPlayerOutputSound ? sound : picture,
                                       &time, &end);
        BOOL failed = NO;
        if (output == StreamPlayerOutputSound) {
            failed = ![self playSound:frame start:time end:end];
        } else {
            [self showPicture:frame at:time];
        }
        av_frame_free(&frame);
        if (failed) {
            return;
        }
    }
}

// Returns NO when the device went away
- (BOOL)playSound:(AVFrame *)frame start:(double)start end:(double)end
{
    if (_aoDev) {
        if (![self playSamplesOfFrame:frame]) {
            [self audioDeviceFailed];
            return NO;
        }
        _position = end;
    } else {
        [self waitForMediaTime:end lead:kWallClockLead];
    }
    _decodedUntil = end;
    return YES;
}

// Playback thread, which owns the device.  Unheard, the stream must not
// run on: it pauses itself, and tells the main thread why.
- (void)audioDeviceFailed
{
    NSLog(@"[StreamPlayer] the audio output refused a write; pausing");
    ao_close((ao_device *)_aoDev);
    _aoDev = NULL;
    [_pauseCondition lock];
    _clockFromWall = YES;
    _paused = YES;
    _reopenDevice = YES;
    [_pauseCondition unlock];
    [self postToMain:@selector(mainDidLoseAudioDevice:) object:nil generation:_threadGeneration];
}

- (BOOL)writeAudio:(const char *)bytes length:(int)length
{
    return ao_play((ao_device *)_aoDev, (char *)bytes, (uint_32)length) != 0;
}

// Returns NO when the device refused the samples
- (BOOL)playSamplesOfFrame:(AVFrame *)frame
{
    int outBytes = av_samples_get_buffer_size(NULL, 2, frame->nb_samples, AV_SAMPLE_FMT_S16, 1);
    if (outBytes <= 0) {
        return YES;
    }
    if (_audioBufferSize < outBytes) {
        free(_audioBuffer);
        _audioBuffer = malloc(outBytes);
        _audioBufferSize = _audioBuffer ? outBytes : 0;
        if (!_audioBuffer) {
            return YES;
        }
    }

    uint8_t *outPtrs[] = { (uint8_t *)_audioBuffer };
    int converted = swr_convert((SwrContext *)_swrCtx, outPtrs, frame->nb_samples,
                                (const uint8_t **)frame->data, frame->nb_samples);
    if (converted <= 0) {
        return YES;
    }

    int16_t *samples = (int16_t *)_audioBuffer;
    [_processorLock lock];
    [_audioProcessor processSamples:samples frames:converted sampleRate:_audioSampleRate];
    [_processorLock unlock];
    converted = [self stretchSamples:&samples frames:converted];
    if (converted <= 0) {
        return YES;
    }
    int sampleCount = converted * 2;  // stereo
    float volume = _muted ? 0.0f : _volume;
    // The fade is interpolated across the frame, so it has no steps
    double now = monotonicSeconds();
    float gainStart = volume * [self fadeGainAt:now];
    float gainEnd = volume * [self fadeGainAt:now + (double)converted / _audioSampleRate];
    int i;
    for (i = 0; i < sampleCount; i++) {
        float gain = gainStart + (gainEnd - gainStart) * (float)(i / 2) / (float)converted;
        samples[i] = (int16_t)(samples[i] * gain);
    }
    return [self writeAudio:(const char *)samples length:sampleCount * (int)sizeof(int16_t)];
}

// Another speed than normal: the sound the device gets is shorter or
// longer, and as it plays the device paces the media clock that much
// faster or slower.  Returns the frames now in *samples.
- (int)stretchSamples:(int16_t **)samples frames:(int)frames
{
    float rate = _playbackRate;
    if (!_stretch) {
        if (fabsf(rate - 1.0f) < PLAYER_TIME_STRETCH_NORMAL_TOLERANCE) {
            return frames;
        }
        _stretch = calloc(1, sizeof(PlayerTimeStretch));
        if (!_stretch) {
            return frames;
        }
        PlayerTimeStretchInit((PlayerTimeStretch *)_stretch, _audioSampleRate);
    }
    PlayerTimeStretch *ts = (PlayerTimeStretch *)_stretch;
    if (_stretchNeedsReset || ts->rate != _audioSampleRate) {
        _stretchNeedsReset = NO;
        if (ts->rate != _audioSampleRate) {
            PlayerTimeStretchFree(ts);
            PlayerTimeStretchInit(ts, _audioSampleRate);
        } else {
            PlayerTimeStretchReset(ts);
        }
    }
    int made = PlayerTimeStretchProcess(ts, *samples, frames, rate,
                                        &_stretchBuffer, &_stretchBufferFrames);
    *samples = _stretchBuffer;
    return made;
}

- (void)decodeVideoPacket:(AVPacket *)pkt
{
    if (_needsSoftwareDecoder) {
        [self switchToSoftwareDecoder];
    }
    AVCodecContext *ctx = (AVCodecContext *)_videoCodecCtx;
    if (!ctx) {
        return;
    }
    if (_videoWaitsForKeyframe) {
        if (!(pkt->flags & AV_PKT_FLAG_KEY)) {
            return;
        }
        _videoWaitsForKeyframe = NO;
    }
    int sent = avcodec_send_packet(ctx, pkt);
    if (sent == AVERROR(EAGAIN)) {
        // A device decoder takes the next packet only once the pictures
        // it has finished are taken
        [self receiveVideoFrames];
        sent = avcodec_send_packet(ctx, pkt);
    }
    if (sent < 0) {
        if (_decodesInHardware) {
            _needsSoftwareDecoder = YES;
        }
        return;
    }
    [self receiveVideoFrames];
}

- (void)receiveVideoFrames
{
    AVCodecContext *ctx = (AVCodecContext *)_videoCodecCtx;
    AVFrame *frame = (AVFrame *)_videoFrame;

    while (!_shouldStop && ![self seekPending] && !_needsSoftwareDecoder) {
        int ret = avcodec_receive_frame(ctx, frame);
        if (ret < 0) {
            if (ret != AVERROR(EAGAIN) && ret != AVERROR_EOF && _decodesInHardware) {
                _needsSoftwareDecoder = YES;
            }
            return;
        }
        double pts = [self secondsOfFrame:frame timeBase:_videoTimeBase];

        if (_audioStreamIndex < 0 && pts >= 0.0) {
            // Video-only: the frames are the position
            if (pts < _position - 0.05) {
                continue;   // before the seek target
            }
        } else if (pts >= 0.0 && pts < _position - 0.1 && _clockFromWall) {
            continue;
        }

        if (!frameQueuePush(_pictureQueue, frame, pts, pts)) {
            return;
        }
        [self sendHeldFramesAtEnd:NO];
    }
}

- (void)showPicture:(AVFrame *)frame at:(double)pts
{
    // With the sound device the sound written before it paces the
    // picture; it then shows at once
    if (pts >= 0.0 && _clockFromWall) {
        [self waitForMediaTime:pts lead:0.0];
        if (_shouldStop || [self seekPending]) {
            return;
        }
    }
    if (_audioStreamIndex < 0 && pts >= 0.0 && !_clockFromWall) {
        _position = pts;
    }
    if (_audioStreamIndex < 0 && pts >= 0.0) {
        _decodedUntil = pts;
    }
    [self deliverVideoFrame:frame];
}

- (void)deliverVideoFrame:(AVFrame *)frame
{
    if (_framePending
        || ![_delegate respondsToSelector:@selector(streamPlayer:didDecodeVideoFrameData:width:height:)]) {
        return;
    }
    if (frame->format == AV_PIX_FMT_VAAPI) {
        // The picture is in the card's memory: copied out only for frames
        // that are shown
        if (!_transferFrame) {
            _transferFrame = av_frame_alloc();
        }
        AVFrame *copy = (AVFrame *)_transferFrame;
        av_frame_unref(copy);
        if (!copy || av_hwframe_transfer_data(copy, frame, 0) < 0) {
            _needsSoftwareDecoder = YES;
            return;
        }
        frame = copy;
    }
    if (![self prepareScalerForFrame:frame]) {
        return;
    }
    uint8_t *dstData[1] = { _rgbBuffer };
    int dstLinesize[1] = { _rgbLinesize };
    sws_scale((struct SwsContext *)_swsCtx,
              (const uint8_t *const *)frame->data, frame->linesize,
              0, frame->height, dstData, dstLinesize);

    NSData *data = [NSData dataWithBytes:_rgbBuffer length:_rgbBufferSize];
    NSArray *payload = @[data, @(_outWidth), @(_outHeight)];
    _framePending = YES;
    [self postToMain:@selector(mainDidDecodeVideoFrame:) object:payload
          generation:_threadGeneration];
}

// Converts straight to the size the picture is shown at: scaling a 4K
// frame down here, on the playback thread, is far cheaper than handing a
// 4K picture to the main thread to copy and scale there for every frame.
- (BOOL)prepareScalerForFrame:(AVFrame *)frame
{
    int outWidth = 0;
    int outHeight = 0;
    StreamPlayerVideoOutputSize(frame->width, frame->height,
                                atomic_load(&_videoBoxWidth),
                                atomic_load(&_videoBoxHeight),
                                &outWidth, &outHeight);
    if (outWidth <= 0 || outHeight <= 0) {
        return NO;
    }
    // GNUstep draws 32-bit RGBA more reliably than 24-bit RGB
    struct SwsContext *sws = sws_getCachedContext((struct SwsContext *)_swsCtx,
        frame->width, frame->height, (enum AVPixelFormat)frame->format,
        outWidth, outHeight, AV_PIX_FMT_RGBA, SWS_BILINEAR, NULL, NULL, NULL);
    if (!sws) {
        NSLog(@"[StreamPlayer] cannot set up the video scaler");
        return NO;
    }
    _swsCtx = sws;
    if (outWidth != _outWidth || outHeight != _outHeight || !_rgbBuffer) {
        int size = av_image_get_buffer_size(AV_PIX_FMT_RGBA, outWidth, outHeight, 1);
        uint8_t *buffer = size > 0 ? av_malloc(size) : NULL;
        if (!buffer) {
            return NO;
        }
        av_free(_rgbBuffer);
        _rgbBuffer = buffer;
        _rgbBufferSize = size;
        _rgbLinesize = outWidth * 4;
        _outWidth = outWidth;
        _outHeight = outHeight;
    }
    return YES;
}

- (void)setVideoOutputSize:(NSSize)size
{
    atomic_store(&_videoBoxWidth, (int)MAX(0.0, floor(size.width)));
    atomic_store(&_videoBoxHeight, (int)MAX(0.0, floor(size.height)));
}

- (void)drainDecoders
{
    if (_codecCtx) {
        avcodec_send_packet((AVCodecContext *)_codecCtx, NULL);
        [self receiveAudioFrames];
    }
    if (_videoCodecCtx) {
        avcodec_send_packet((AVCodecContext *)_videoCodecCtx, NULL);
        [self receiveVideoFrames];
    }
    [self sendHeldFramesAtEnd:YES];
}

- (void)countDecodeError:(int)code generation:(NSUInteger)generation
{
    // A few broken packets are normal in network streams; many mean the
    // stream is unplayable.
    if (++_decodeErrorCount > 10) {
        _shouldStop = YES;
        [self postToMain:@selector(mainDidFail:)
                  object:streamError(code, NSLocalizedString(@"Too many decode errors", @""))
              generation:generation];
    }
}

#pragma mark - Delegate delivery on the main thread

- (void)postToMain:(SEL)selector object:(id)object generation:(NSUInteger)generation
{
    NSArray *message = object ? @[@(generation), object] : @[@(generation)];
    // Also in the modal and tracking modes, so video keeps running while a
    // dialog is up or the position slider is dragged
    [self performSelectorOnMainThread:selector
                           withObject:message
                        waitUntilDone:NO
                                modes:@[NSDefaultRunLoopMode,
                                        @"NSModalPanelRunLoopMode",
                                        @"NSEventTrackingRunLoopMode"]];
}

- (BOOL)isCurrentMessage:(NSArray *)message
{
    return [[message objectAtIndex:0] unsignedIntegerValue] == _generation;
}

- (void)mainDidStop:(NSArray *)message
{
    if ([self isCurrentMessage:message]
        && [_delegate respondsToSelector:@selector(streamPlayerDidStop:)]) {
        [_delegate streamPlayerDidStop:self];
    }
}

- (void)mainDidStart:(NSArray *)message
{
    if ([self isCurrentMessage:message]) {
        [self notifyStart];
    }
}

- (void)mainDidFail:(NSArray *)message
{
    if ([self isCurrentMessage:message]
        && [_delegate respondsToSelector:@selector(streamPlayer:didFailWithError:)]) {
        [_delegate streamPlayer:self didFailWithError:[message objectAtIndex:1]];
    }
}

- (void)mainDidUpdateMetadata:(NSArray *)message
{
    if ([self isCurrentMessage:message]
        && [_delegate respondsToSelector:@selector(streamPlayer:didUpdateMetadata:)]) {
        [_delegate streamPlayer:self didUpdateMetadata:[message objectAtIndex:1]];
    }
}

- (void)mainDidChangeBuffering:(NSArray *)message
{
    if ([self isCurrentMessage:message]
        && [_delegate respondsToSelector:@selector(streamPlayer:didChangeBuffering:)]) {
        [_delegate streamPlayer:self didChangeBuffering:[[message objectAtIndex:1] boolValue]];
    }
}

- (void)mainDidLoseAudioDevice:(NSArray *)message
{
    if ([self isCurrentMessage:message]
        && [_delegate respondsToSelector:@selector(streamPlayerDidLoseAudioDevice:)]) {
        [_delegate streamPlayerDidLoseAudioDevice:self];
    }
}

- (void)mainDidDecodeVideoFrame:(NSArray *)message
{
    _framePending = NO;
    if (![self isCurrentMessage:message]) {
        return;
    }
    NSArray *payload = [message objectAtIndex:1];
    [_delegate streamPlayer:self
    didDecodeVideoFrameData:[payload objectAtIndex:0]
                      width:[[payload objectAtIndex:1] intValue]
                     height:[[payload objectAtIndex:2] intValue]];
}

@end
