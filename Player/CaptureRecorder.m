/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "CaptureRecorder.h"

#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/opt.h>
#include <libswscale/swscale.h>

#define CAPTURE_CHANNELS 2

static const AVCodec *h264Encoder(void)
{
    // By name: the generic lookup may hand out a hardware encoder that only
    // fails once it is opened
    const AVCodec *codec = avcodec_find_encoder_by_name("libx264");
    return codec ? codec : avcodec_find_encoder_by_name("libopenh264");
}

static NSError *recorderError(NSString *what, int code)
{
    char text[AV_ERROR_MAX_STRING_SIZE] = "";
    if (code < 0) {
        av_strerror(code, text, sizeof(text));
    }
    NSString *message = [NSString stringWithFormat:@"%@ %s", what, text];
    return [NSError errorWithDomain:@"CaptureRecorder" code:code
                           userInfo:@{NSLocalizedDescriptionKey: message}];
}

@implementation CaptureRecorder

+ (BOOL)canRecordHighQuality
{
    return h264Encoder() != NULL;
}

- (BOOL)addVideoForCamera:(const AVCodecParameters *)camera
                  quality:(CaptureQuality)quality
          framesPerSecond:(double)rate
                    error:(NSError **)error
{
    _videoStream = avformat_new_stream(_format, NULL);
    if (!_videoStream) {
        *error = recorderError(@"Cannot add the video track.", 0);
        return NO;
    }
    if (quality == CaptureQualityMaximum && camera->codec_id == AV_CODEC_ID_MJPEG) {
        avcodec_parameters_copy(_videoStream->codecpar, camera);
        _videoStream->codecpar->codec_tag = 0;
        return YES;
    }

    const AVCodec *codec = (quality == CaptureQualityHigh)
        ? h264Encoder() : avcodec_find_encoder(AV_CODEC_ID_MJPEG);
    _videoEncoder = codec ? avcodec_alloc_context3(codec) : NULL;
    if (!_videoEncoder) {
        *error = recorderError(@"No video encoder.", 0);
        return NO;
    }
    _videoEncoder->width = camera->width;
    _videoEncoder->height = camera->height;
    _videoEncoder->time_base = (AVRational){ 1, 90000 };
    _videoEncoder->framerate = av_d2q(rate, 1000);
    if (quality == CaptureQualityHigh) {
        _videoEncoder->pix_fmt = AV_PIX_FMT_YUV420P;
        // Must keep up with the camera, or the preview stutters
        av_opt_set(_videoEncoder->priv_data, "preset", "veryfast", 0);
        _videoEncoder->bit_rate = (int64_t)camera->width * camera->height * 5;
        _videoEncoder->gop_size = (int)rate * 2;
    } else {
        _videoEncoder->pix_fmt = AV_PIX_FMT_YUVJ422P;
        _videoEncoder->flags |= AV_CODEC_FLAG_QSCALE;
        _videoEncoder->global_quality = FF_QP2LAMBDA * 2;
    }
    if (_format->oformat->flags & AVFMT_GLOBALHEADER) {
        _videoEncoder->flags |= AV_CODEC_FLAG_GLOBAL_HEADER;
    }
    int result = avcodec_open2(_videoEncoder, codec, NULL);
    if (result < 0) {
        *error = recorderError(@"Cannot start the video encoder.", result);
        return NO;
    }
    avcodec_parameters_from_context(_videoStream->codecpar, _videoEncoder);
    _videoFrame = av_frame_alloc();
    _videoFrame->format = _videoEncoder->pix_fmt;
    _videoFrame->width = _videoEncoder->width;
    _videoFrame->height = _videoEncoder->height;
    result = av_frame_get_buffer(_videoFrame, 0);
    if (result < 0) {
        *error = recorderError(@"No memory for video.", result);
        return NO;
    }
    return YES;
}

- (BOOL)addSoundAtRate:(int)sampleRate quality:(CaptureQuality)quality error:(NSError **)error
{
    _audioStream = avformat_new_stream(_format, NULL);
    if (!_audioStream) {
        *error = recorderError(@"Cannot add the sound track.", 0);
        return NO;
    }
    _audioStream->time_base = (AVRational){ 1, sampleRate };
    if (quality == CaptureQualityMaximum) {
        AVCodecParameters *par = _audioStream->codecpar;
        par->codec_type = AVMEDIA_TYPE_AUDIO;
        par->codec_id = AV_CODEC_ID_PCM_S16LE;
        par->format = AV_SAMPLE_FMT_S16;
        par->sample_rate = sampleRate;
        par->block_align = CAPTURE_CHANNELS * 2;
        par->bits_per_coded_sample = 16;
        av_channel_layout_default(&par->ch_layout, CAPTURE_CHANNELS);
        return YES;
    }

    const AVCodec *codec = avcodec_find_encoder(AV_CODEC_ID_AAC);
    _audioEncoder = codec ? avcodec_alloc_context3(codec) : NULL;
    if (!_audioEncoder) {
        *error = recorderError(@"No AAC encoder.", 0);
        return NO;
    }
    _audioEncoder->sample_fmt = AV_SAMPLE_FMT_FLTP;
    _audioEncoder->sample_rate = sampleRate;
    _audioEncoder->time_base = (AVRational){ 1, sampleRate };
    _audioEncoder->bit_rate = 192000;
    av_channel_layout_default(&_audioEncoder->ch_layout, CAPTURE_CHANNELS);
    if (_format->oformat->flags & AVFMT_GLOBALHEADER) {
        _audioEncoder->flags |= AV_CODEC_FLAG_GLOBAL_HEADER;
    }
    int result = avcodec_open2(_audioEncoder, codec, NULL);
    if (result < 0) {
        *error = recorderError(@"Cannot start the sound encoder.", result);
        return NO;
    }
    avcodec_parameters_from_context(_audioStream->codecpar, _audioEncoder);
    _audioFrame = av_frame_alloc();
    _audioFrame->format = AV_SAMPLE_FMT_FLTP;
    _audioFrame->nb_samples = _audioEncoder->frame_size;
    _audioFrame->sample_rate = sampleRate;
    av_channel_layout_copy(&_audioFrame->ch_layout, &_audioEncoder->ch_layout);
    result = av_frame_get_buffer(_audioFrame, 0);
    if (result < 0) {
        *error = recorderError(@"No memory for sound.", result);
        return NO;
    }
    return YES;
}

- (instancetype)initWithPath:(NSString *)path
                     quality:(CaptureQuality)quality
                      camera:(const AVCodecParameters *)camera
             framesPerSecond:(double)rate
                       sound:(BOOL)sound
                  sampleRate:(int)sampleRate
                       error:(NSError **)error
{
    self = [super init];
    if (!self) {
        return nil;
    }
    _path = [path copy];
    _lastVideoTime = -1;
    _samples = [[NSMutableData alloc] init];
    _packet = av_packet_alloc();
    int result = avformat_alloc_output_context2(&_format, NULL, "mov",
                                                [path fileSystemRepresentation]);
    if (result < 0) {
        *error = recorderError(@"Cannot create a movie.", result);
        [self release];
        return nil;
    }
    if (![self addVideoForCamera:camera quality:quality framesPerSecond:rate error:error]
        || (sound && ![self addSoundAtRate:sampleRate quality:quality error:error])) {
        [self release];
        return nil;
    }
    result = avio_open(&_format->pb, [path fileSystemRepresentation], AVIO_FLAG_WRITE);
    if (result >= 0) {
        result = avformat_write_header(_format, NULL);
    }
    if (result < 0) {
        *error = recorderError(@"Cannot write the movie file.", result);
        [self release];
        return nil;
    }
    return self;
}

- (void)freeContexts
{
    if (_format) {
        if (_format->pb) {
            avio_closep(&_format->pb);
        }
        avformat_free_context(_format);
        _format = NULL;
    }
    avcodec_free_context(&_videoEncoder);
    avcodec_free_context(&_audioEncoder);
    av_frame_free(&_videoFrame);
    av_frame_free(&_audioFrame);
    av_packet_free(&_packet);
    sws_freeContext(_scaler);
    _scaler = NULL;
}

- (void)dealloc
{
    [self freeContexts];
    [_samples release];
    [_path release];
    [super dealloc];
}

- (NSString *)path
{
    return _path;
}

- (BOOL)copiesVideo
{
    return _videoEncoder == NULL;
}

// Frame NULL drains the encoder at the end
- (BOOL)encode:(AVFrame *)frame with:(AVCodecContext *)encoder to:(AVStream *)stream
{
    if (avcodec_send_frame(encoder, frame) < 0) {
        return NO;
    }
    while (avcodec_receive_packet(encoder, _packet) == 0) {
        av_packet_rescale_ts(_packet, encoder->time_base, stream->time_base);
        _packet->stream_index = stream->index;
        if (av_interleaved_write_frame(_format, _packet) < 0) {
            return NO;
        }
    }
    return YES;
}

- (BOOL)writeVideoPacket:(AVPacket *)packet time:(long long)time
{
    if (!_format) {
        return NO;
    }
    // Dongles send empty or cut pictures while starting; a movie holding
    // them makes players complain, so they are left out
    if (_videoStream->codecpar->codec_id == AV_CODEC_ID_MJPEG
        && (packet->size < 2 || packet->data[0] != 0xff || packet->data[1] != 0xd8)) {
        return YES;
    }
    // Movie times must rise even when two pictures arrive at once
    long long pts = av_rescale_q(time, AV_TIME_BASE_Q, _videoStream->time_base);
    if (pts <= _lastVideoTime) {
        pts = _lastVideoTime + 1;
    }
    _lastVideoTime = pts;
    AVPacket *copy = av_packet_clone(packet);
    if (!copy) {
        return NO;
    }
    copy->pts = copy->dts = pts;
    copy->duration = 0;
    copy->pos = -1;
    copy->stream_index = _videoStream->index;
    BOOL ok = av_interleaved_write_frame(_format, copy) >= 0;
    av_packet_free(&copy);
    return ok;
}

- (BOOL)writeVideoFrame:(AVFrame *)frame time:(long long)time
{
    if (!_format) {
        return NO;
    }
    _scaler = sws_getCachedContext(_scaler, frame->width, frame->height,
        (enum AVPixelFormat)frame->format, _videoEncoder->width, _videoEncoder->height,
        _videoEncoder->pix_fmt, SWS_BILINEAR, NULL, NULL, NULL);
    if (!_scaler || av_frame_make_writable(_videoFrame) < 0) {
        return NO;
    }
    sws_scale(_scaler, (const uint8_t *const *)frame->data, frame->linesize, 0, frame->height,
              _videoFrame->data, _videoFrame->linesize);
    long long pts = av_rescale_q(time, AV_TIME_BASE_Q, _videoEncoder->time_base);
    if (pts <= _lastVideoTime) {
        pts = _lastVideoTime + 1;
    }
    _lastVideoTime = pts;
    _videoFrame->pts = pts;
    _videoFrame->quality = _videoEncoder->global_quality;
    return [self encode:_videoFrame with:_videoEncoder to:_videoStream];
}

- (BOOL)writeSamples:(const void *)samples frames:(int)frames time:(long long)time
{
    if (!_format || !_audioStream) {
        return _format != NULL;
    }
    // Only the start is placed by the clock; after that the samples count,
    // so that jitter of the reads does not make gaps
    if (!_audioStarted) {
        _audioStarted = YES;
        _audioSamples = av_rescale(time, _audioStream->codecpar->sample_rate, AV_TIME_BASE);
    }
    int bytes = frames * CAPTURE_CHANNELS * 2;
    if (!_audioEncoder) {
        if (av_new_packet(_packet, bytes) < 0) {
            return NO;
        }
        memcpy(_packet->data, samples, bytes);
        AVRational rate = { 1, _audioStream->codecpar->sample_rate };
        _packet->pts = _packet->dts = av_rescale_q(_audioSamples, rate, _audioStream->time_base);
        _packet->duration = av_rescale_q(frames, rate, _audioStream->time_base);
        _packet->stream_index = _audioStream->index;
        _audioSamples += frames;
        return av_interleaved_write_frame(_format, _packet) >= 0;
    }

    [_samples appendBytes:samples length:bytes];
    int count = _audioEncoder->frame_size;
    int chunk = count * CAPTURE_CHANNELS * 2;
    while ((int)[_samples length] >= chunk) {
        if (av_frame_make_writable(_audioFrame) < 0) {
            return NO;
        }
        const int16_t *in = [_samples bytes];
        int i, c;
        for (c = 0; c < CAPTURE_CHANNELS; c++) {
            float *out = (float *)_audioFrame->data[c];
            for (i = 0; i < count; i++) {
                out[i] = in[i * CAPTURE_CHANNELS + c] / 32768.0f;
            }
        }
        _audioFrame->pts = _audioSamples;
        _audioSamples += count;
        [_samples replaceBytesInRange:NSMakeRange(0, chunk) withBytes:NULL length:0];
        if (![self encode:_audioFrame with:_audioEncoder to:_audioStream]) {
            return NO;
        }
    }
    return YES;
}

- (BOOL)finish
{
    if (!_format) {
        return NO;
    }
    BOOL ok = YES;
    if (_videoEncoder) {
        ok = [self encode:NULL with:_videoEncoder to:_videoStream];
    }
    if (_audioEncoder) {
        ok = [self encode:NULL with:_audioEncoder to:_audioStream] && ok;
    }
    ok = av_write_trailer(_format) >= 0 && ok;
    ok = avio_closep(&_format->pb) >= 0 && ok;
    [self freeContexts];
    return ok;
}

@end
