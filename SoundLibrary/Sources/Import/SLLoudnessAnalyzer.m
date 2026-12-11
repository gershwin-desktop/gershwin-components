/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLLoudnessAnalyzer.h"
#import "SLLoudness.h"
#import "SLLibrary.h"
#import "SLTrack.h"
#include <math.h>
#include <libavformat/avformat.h>
#include <libavcodec/avcodec.h>
#include <libswresample/swresample.h>
#include <libavutil/channel_layout.h>

// Songs whose loudness is passed to the library at once: each pass makes
// the window redraw, so not every song on its own
static const NSUInteger kBatchSize = 20;

@implementation SLLoudnessAnalyzer
{
    SLLibrary *_library;
    NSThread *_thread;
    BOOL _stopRequested;
    // Files that could not be measured, so they are not tried again and
    // again in this run
    NSMutableSet *_failed;
}

- (instancetype)initWithLibrary:(SLLibrary *)library
{
    self = [super init];
    if (self) {
        _library = library;
        _failed = [NSMutableSet set];
    }
    return self;
}

- (BOOL)running
{
    return _thread != nil;
}

- (void)start
{
    if (_thread) {
        return;
    }
    NSMutableArray *jobs = [NSMutableArray array];
    for (SLTrack *t in [_library tracks]) {
        NSString *path = [t path];
        if (t.loudness == 0 && path && ![_failed containsObject:path]) {
            [jobs addObject:@[t, path]];
        }
    }
    if ([jobs count] == 0) {
        return;
    }
    _stopRequested = NO;
    _thread = [[NSThread alloc] initWithTarget:self selector:@selector(measure:) object:jobs];
    [_thread setName:@"SoundLibrary loudness"];
    [_thread start];
}

- (void)stop
{
    _stopRequested = YES;
}

// Background thread: only paths go in, numbers come out; the songs are
// touched on the main thread
- (void)measure:(NSArray *)jobs
{
    NSMutableArray *done = [NSMutableArray array];
    for (NSArray *job in jobs) {
        if (_stopRequested) {
            break;
        }
        @autoreleasepool {
            double lufs = [SLLoudnessAnalyzer loudnessOfFile:job[1]];
            [done addObject:@[job[0], job[1], @(lufs)]];
        }
        if ([done count] >= kBatchSize) {
            [self performSelectorOnMainThread:@selector(apply:) withObject:[done copy] waitUntilDone:NO];
            [done removeAllObjects];
        }
    }
    [self performSelectorOnMainThread:@selector(finish:) withObject:[done copy] waitUntilDone:NO];
}

- (void)apply:(NSArray *)results
{
    NSMutableArray *changed = [NSMutableArray array];
    for (NSArray *r in results) {
        SLTrack *t = r[0];
        double lufs = [r[2] doubleValue];
        if (isnan(lufs)) {
            [_failed addObject:r[1]];
            continue;
        }
        // The song may have gone, or been given a loudness by its tags
        if (t.loudness == 0 && [[t path] isEqual:r[1]]) {
            t.loudness = SLStoredLoudness(lufs);
            [changed addObject:t];
        }
    }
    if ([changed count] > 0) {
        [_library tracksDidChange:changed];
    }
}

- (void)finish:(NSArray *)results
{
    [self apply:results];
    BOOL stopped = _stopRequested;
    _thread = nil;
    // Songs added meanwhile are measured too
    if (!stopped) {
        [self start];
    }
}

+ (double)loudnessOfFile:(NSString *)path
{
    AVFormatContext *fmt = NULL;
    if (avformat_open_input(&fmt, [path fileSystemRepresentation], NULL, NULL) < 0) {
        return NAN;
    }
    double result = NAN;
    AVCodecContext *ctx = NULL;
    SwrContext *swr = NULL;
    AVPacket *pkt = av_packet_alloc();
    AVFrame *frame = av_frame_alloc();
    int16_t *buffer = NULL;
    int bufferFrames = 0;
    SLLoudnessMeter *meter = nil;
    const AVCodec *codec = NULL;
    int stream = -1;

    if (avformat_find_stream_info(fmt, NULL) < 0) {
        goto done;
    }
    stream = av_find_best_stream(fmt, AVMEDIA_TYPE_AUDIO, -1, -1, &codec, 0);
    if (stream < 0 || codec == NULL) {
        goto done;
    }
    ctx = avcodec_alloc_context3(codec);
    if (!ctx || avcodec_parameters_to_context(ctx, fmt->streams[stream]->codecpar) < 0
        || avcodec_open2(ctx, codec, NULL) < 0 || ctx->sample_rate <= 0) {
        goto done;
    }
    AVChannelLayout stereo = AV_CHANNEL_LAYOUT_STEREO;
    if (swr_alloc_set_opts2(&swr, &stereo, AV_SAMPLE_FMT_S16, ctx->sample_rate,
                            &ctx->ch_layout, ctx->sample_fmt, ctx->sample_rate, 0, NULL) < 0
        || swr_init(swr) < 0) {
        goto done;
    }
    meter = [[SLLoudnessMeter alloc] initWithSampleRate:ctx->sample_rate];

    BOOL draining = NO;
    while (!draining) {
        if (av_read_frame(fmt, pkt) < 0) {
            draining = YES;
            avcodec_send_packet(ctx, NULL);
        } else {
            BOOL ours = pkt->stream_index == stream;
            if (ours) {
                avcodec_send_packet(ctx, pkt);
            }
            av_packet_unref(pkt);
            if (!ours) {
                continue;
            }
        }
        while (avcodec_receive_frame(ctx, frame) == 0) {
            if (frame->nb_samples > bufferFrames) {
                free(buffer);
                bufferFrames = frame->nb_samples;
                buffer = malloc((size_t)bufferFrames * 2 * sizeof(int16_t));
                if (!buffer) {
                    goto done;
                }
            }
            uint8_t *out[] = {(uint8_t *)buffer};
            int got = swr_convert(swr, out, bufferFrames, (const uint8_t **)frame->data, frame->nb_samples);
            if (got > 0) {
                [meter addSamples:buffer frames:got];
            }
            av_frame_unref(frame);
        }
    }
    result = [meter integratedLoudness];

done:
    free(buffer);
    av_frame_free(&frame);
    av_packet_free(&pkt);
    swr_free(&swr);
    avcodec_free_context(&ctx);
    avformat_close_input(&fmt);
    return result;
}

@end
