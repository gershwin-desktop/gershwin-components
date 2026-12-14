/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLConverter.h"

#include <libavformat/avformat.h>
#include <libavcodec/avcodec.h>
#include <libavutil/audio_fifo.h>
#include <libavutil/channel_layout.h>
#include <libavutil/opt.h>
#include <libswresample/swresample.h>

typedef struct {
    const char *name;
    const char *extension;
    const char *muxer;
    const char *encoders[3];
    BOOL lossy;
} FormatInfo;

static const FormatInfo kFormats[] = {
    // NULL: FFmpeg picks the muxer it registers for the extension
    [SLAudioFormatAAC] = {"AAC", "m4a", NULL, {"aac", NULL}, YES},
    [SLAudioFormatMP3] = {"MP3", "mp3", "mp3", {"libmp3lame", NULL}, YES},
    [SLAudioFormatFLAC] = {"FLAC", "flac", "flac", {"flac", NULL}, NO},
    [SLAudioFormatVorbis] = {"Ogg Vorbis", "ogg", "ogg", {"libvorbis", NULL}, YES},
    [SLAudioFormatOpus] = {"Opus", "opus", "opus", {"libopus", NULL}, YES},
    [SLAudioFormatWAV] = {"WAV", "wav", "wav", {"pcm_s16le", NULL}, NO},
    [SLAudioFormatAIFF] = {"AIFF", "aiff", "aiff", {"pcm_s16be", NULL}, NO},
};
static const int kFormatCount = sizeof(kFormats) / sizeof(kFormats[0]);

static const AVCodec *encoderOf(SLAudioFormat format)
{
    if (format < 0 || format >= kFormatCount) {
        return NULL;
    }
    for (int i = 0; kFormats[format].encoders[i]; i++) {
        const AVCodec *codec = avcodec_find_encoder_by_name(kFormats[format].encoders[i]);
        if (codec) {
            return codec;
        }
    }
    return NULL;
}

static NSError *convertError(NSString *reason)
{
    return [NSError errorWithDomain:@"SLConverter" code:1
                           userInfo:@{NSLocalizedDescriptionKey: reason}];
}

// What an encoder takes; FFmpeg 7.1 asks for this through a function,
// older ones keep it in the codec
static const int *sampleRatesOf(const AVCodecContext *ctx, const AVCodec *codec)
{
#if LIBAVCODEC_VERSION_INT >= AV_VERSION_INT(61, 13, 100)
    const void *list = NULL;
    if (avcodec_get_supported_config(ctx, codec, AV_CODEC_CONFIG_SAMPLE_RATE, 0, &list, NULL) < 0) {
        return NULL;
    }
    return list;
#else
    (void)ctx;
    return codec->supported_samplerates;
#endif
}

static const enum AVSampleFormat *sampleFormatsOf(const AVCodecContext *ctx, const AVCodec *codec)
{
#if LIBAVCODEC_VERSION_INT >= AV_VERSION_INT(61, 13, 100)
    const void *list = NULL;
    if (avcodec_get_supported_config(ctx, codec, AV_CODEC_CONFIG_SAMPLE_FORMAT, 0, &list, NULL) < 0) {
        return NULL;
    }
    return list;
#else
    (void)ctx;
    return codec->sample_fmts;
#endif
}

static int chooseSampleRate(const AVCodecContext *ctx, const AVCodec *codec, int wanted)
{
    const int *rates = sampleRatesOf(ctx, codec);
    if (rates == NULL) {
        return wanted;
    }
    int best = rates[0];
    for (int i = 0; rates[i]; i++) {
        if (rates[i] == wanted) {
            return wanted;
        }
        // Otherwise the nearest one above, else the highest
        if ((rates[i] > wanted && (best < wanted || rates[i] < best)) || (best < wanted && rates[i] > best)) {
            best = rates[i];
        }
    }
    return best;
}

@implementation SLConverter

+ (NSArray *)availableFormats
{
    NSMutableArray *formats = [NSMutableArray array];
    for (int f = 0; f < kFormatCount; f++) {
        NSString *sample = [@"sample." stringByAppendingString:@(kFormats[f].extension)];
        if (encoderOf(f) && av_guess_format(kFormats[f].muxer, [sample UTF8String], NULL)) {
            [formats addObject:@(f)];
        }
    }
    return formats;
}

+ (NSString *)nameOfFormat:(SLAudioFormat)format
{
    return format >= 0 && format < kFormatCount ? @(kFormats[format].name) : @"";
}

+ (NSString *)extensionOfFormat:(SLAudioFormat)format
{
    return format >= 0 && format < kFormatCount ? @(kFormats[format].extension) : @"";
}

+ (BOOL)formatIsLossy:(SLAudioFormat)format
{
    return format >= 0 && format < kFormatCount && kFormats[format].lossy;
}

typedef struct {
    AVFormatContext *in;
    AVCodecContext *dec;
    AVFormatContext *out;
    AVCodecContext *enc;
    SwrContext *swr;
    AVAudioFifo *fifo;
    AVFrame *frame;
    AVPacket *packet;
    int stream;
    int64_t samplesWritten;
} Job;

static void freeJob(Job *j)
{
    avcodec_free_context(&j->dec);
    avcodec_free_context(&j->enc);
    avformat_close_input(&j->in);
    if (j->out) {
        if (!(j->out->oformat->flags & AVFMT_NOFILE)) {
            avio_closep(&j->out->pb);
        }
        avformat_free_context(j->out);
        j->out = NULL;
    }
    swr_free(&j->swr);
    if (j->fifo) {
        av_audio_fifo_free(j->fifo);
        j->fifo = NULL;
    }
    av_frame_free(&j->frame);
    av_packet_free(&j->packet);
}

// Sends one frame (NULL: the end) to the encoder and writes what comes out
static int encodeFrame(Job *j, AVFrame *frame)
{
    int ret = avcodec_send_frame(j->enc, frame);
    if (ret < 0) {
        return ret;
    }
    AVPacket *pkt = av_packet_alloc();
    while ((ret = avcodec_receive_packet(j->enc, pkt)) >= 0) {
        av_packet_rescale_ts(pkt, j->enc->time_base, j->out->streams[0]->time_base);
        pkt->stream_index = 0;
        ret = av_interleaved_write_frame(j->out, pkt);
        if (ret < 0) {
            av_packet_free(&pkt);
            return ret;
        }
    }
    av_packet_free(&pkt);
    return (ret == AVERROR(EAGAIN) || ret == AVERROR_EOF) ? 0 : ret;
}

// Encodes whole encoder frames from the FIFO; at the end the rest too
static int drainFifo(Job *j, BOOL final)
{
    int size = j->enc->frame_size > 0 && !(j->enc->codec->capabilities & AV_CODEC_CAP_VARIABLE_FRAME_SIZE)
        ? j->enc->frame_size : 4096;
    while (av_audio_fifo_size(j->fifo) >= size || (final && av_audio_fifo_size(j->fifo) > 0)) {
        int n = FFMIN(size, av_audio_fifo_size(j->fifo));
        AVFrame *f = av_frame_alloc();
        f->nb_samples = n;
        f->format = j->enc->sample_fmt;
        f->sample_rate = j->enc->sample_rate;
        av_channel_layout_copy(&f->ch_layout, &j->enc->ch_layout);
        if (av_frame_get_buffer(f, 0) < 0 || av_audio_fifo_read(j->fifo, (void **)f->data, n) < n) {
            av_frame_free(&f);
            return AVERROR(ENOMEM);
        }
        f->pts = j->samplesWritten;
        j->samplesWritten += n;
        int ret = encodeFrame(j, f);
        av_frame_free(&f);
        if (ret < 0) {
            return ret;
        }
    }
    return 0;
}

// Resamples decoded audio (NULL: what the resampler still holds) into the FIFO
static int queueSamples(Job *j, AVFrame *decoded)
{
    int in = decoded ? decoded->nb_samples : 0;
    int outCount = (int)swr_get_out_samples(j->swr, in) + 32;
    uint8_t **buffer = NULL;
    if (av_samples_alloc_array_and_samples(&buffer, NULL, j->enc->ch_layout.nb_channels, outCount,
                                           j->enc->sample_fmt, 0) < 0) {
        return AVERROR(ENOMEM);
    }
    int got = swr_convert(j->swr, buffer, outCount,
                          decoded ? (const uint8_t **)decoded->extended_data : NULL, in);
    int ret = got < 0 ? got : 0;
    if (got > 0 && av_audio_fifo_write(j->fifo, (void **)buffer, got) < got) {
        ret = AVERROR(ENOMEM);
    }
    av_freep(&buffer[0]);
    av_freep(&buffer);
    return ret;
}

static int decodeAndQueue(Job *j, AVPacket *packet)
{
    int ret = avcodec_send_packet(j->dec, packet);
    if (ret < 0 && ret != AVERROR_EOF) {
        // A damaged packet is passed over, as players do
        return 0;
    }
    while ((ret = avcodec_receive_frame(j->dec, j->frame)) >= 0) {
        ret = queueSamples(j, j->frame);
        av_frame_unref(j->frame);
        if (ret < 0 || (ret = drainFifo(j, NO)) < 0) {
            return ret;
        }
    }
    return (ret == AVERROR(EAGAIN) || ret == AVERROR_EOF) ? 0 : ret;
}

+ (SLAudioFormat)preferredFormat
{
    NSArray *available = [self availableFormats];
    id stored = [[NSUserDefaults standardUserDefaults] objectForKey:@"SoundLibraryConvertFormat"];
    NSNumber *format = stored ? @([stored integerValue]) : @(SLAudioFormatAAC);
    if ([available containsObject:format] || [available count] == 0) {
        return (SLAudioFormat)[format integerValue];
    }
    return (SLAudioFormat)[available[0] integerValue];
}

+ (int)preferredBitRate
{
    NSInteger kbps = [[NSUserDefaults standardUserDefaults] integerForKey:@"SoundLibraryConvertBitRate"];
    return [[self bitRates] containsObject:@(kbps)] ? (int)kbps : 256;
}

+ (NSArray *)bitRates
{
    return @[@96, @128, @160, @192, @256, @320];
}

+ (BOOL)convertFile:(NSString *)source toFile:(NSString *)destination
             format:(SLAudioFormat)format bitRate:(int)kbps tags:(NSDictionary *)tags
              error:(NSError **)error
{
    const AVCodec *encoder = encoderOf(format);
    if (encoder == NULL) {
        if (error) {
            *error = convertError(NSLocalizedString(@"This system has no encoder for that format.", nil));
        }
        return NO;
    }
    if ([[NSFileManager defaultManager] fileExistsAtPath:destination]) {
        if (error) {
            *error = convertError([NSString stringWithFormat:NSLocalizedString(@"%@ exists already.", nil), destination]);
        }
        return NO;
    }
    Job job = {0};
    Job *j = &job;
    NSString *failure = nil;
    do {
        if (avformat_open_input(&j->in, [source fileSystemRepresentation], NULL, NULL) < 0
            || avformat_find_stream_info(j->in, NULL) < 0) {
            failure = NSLocalizedString(@"The song's file cannot be read.", nil);
            break;
        }
        const AVCodec *decoder = NULL;
        j->stream = av_find_best_stream(j->in, AVMEDIA_TYPE_AUDIO, -1, -1, &decoder, 0);
        if (j->stream < 0 || decoder == NULL) {
            failure = NSLocalizedString(@"The file holds no sound this system can decode.", nil);
            break;
        }
        j->dec = avcodec_alloc_context3(decoder);
        avcodec_parameters_to_context(j->dec, j->in->streams[j->stream]->codecpar);
        if (avcodec_open2(j->dec, decoder, NULL) < 0) {
            failure = NSLocalizedString(@"The sound cannot be decoded.", nil);
            break;
        }
        if (avformat_alloc_output_context2(&j->out, NULL, kFormats[format].muxer,
                                           [destination fileSystemRepresentation]) < 0 || j->out == NULL) {
            failure = NSLocalizedString(@"The file cannot be made.", nil);
            break;
        }
        j->enc = avcodec_alloc_context3(encoder);
        int channels = j->dec->ch_layout.nb_channels >= 2 ? 2 : 1;
        av_channel_layout_default(&j->enc->ch_layout, channels);
        j->enc->sample_rate = chooseSampleRate(j->enc, encoder, j->dec->sample_rate > 0 ? j->dec->sample_rate : 44100);
        const enum AVSampleFormat *formats = sampleFormatsOf(j->enc, encoder);
        j->enc->sample_fmt = formats ? formats[0] : AV_SAMPLE_FMT_S16;
        // 16 bits are what the source almost always has; more would only grow the file
        for (int i = 0; formats && formats[i] != AV_SAMPLE_FMT_NONE; i++) {
            if (formats[i] == AV_SAMPLE_FMT_S16 && !kFormats[format].lossy) {
                j->enc->sample_fmt = AV_SAMPLE_FMT_S16;
            }
        }
        if (kFormats[format].lossy) {
            j->enc->bit_rate = (int64_t)(kbps > 0 ? kbps : 192) * 1000;
            // A low sample rate cannot carry a high bit rate (AAC holds
            // at most 6144 bits per channel in a frame of 1024 samples);
            // asking for more only makes the encoder complain
            int64_t most = (int64_t)6144 * channels * j->enc->sample_rate / 1024;
            if (format == SLAudioFormatAAC && j->enc->bit_rate > most) {
                j->enc->bit_rate = most;
            }
        }
        j->enc->time_base = (AVRational){1, j->enc->sample_rate};
        if (j->out->oformat->flags & AVFMT_GLOBALHEADER) {
            j->enc->flags |= AV_CODEC_FLAG_GLOBAL_HEADER;
        }
        if (avcodec_open2(j->enc, encoder, NULL) < 0) {
            failure = NSLocalizedString(@"The encoder does not take these settings.", nil);
            break;
        }
        AVStream *st = avformat_new_stream(j->out, NULL);
        if (st == NULL || avcodec_parameters_from_context(st->codecpar, j->enc) < 0) {
            failure = NSLocalizedString(@"The file cannot be made.", nil);
            break;
        }
        st->time_base = j->enc->time_base;
        // Ogg keeps its comments with the stream, the others with the file
        const char *muxer = j->out->oformat->name;
        BOOL streamTags = strcmp(muxer, "ogg") == 0 || strcmp(muxer, "opus") == 0;
        for (NSString *key in tags) {
            NSString *value = tags[key];
            if ([value isKindOfClass:[NSString class]] && [value length] > 0) {
                av_dict_set(streamTags ? &st->metadata : &j->out->metadata, [key UTF8String], [value UTF8String], 0);
            }
        }
        if (swr_alloc_set_opts2(&j->swr, &j->enc->ch_layout, j->enc->sample_fmt, j->enc->sample_rate,
                                &j->dec->ch_layout, j->dec->sample_fmt, j->dec->sample_rate, 0, NULL) < 0
            || swr_init(j->swr) < 0) {
            failure = NSLocalizedString(@"The sound cannot be resampled.", nil);
            break;
        }
        j->fifo = av_audio_fifo_alloc(j->enc->sample_fmt, j->enc->ch_layout.nb_channels, 4096);
        j->frame = av_frame_alloc();
        j->packet = av_packet_alloc();
        if (!(j->out->oformat->flags & AVFMT_NOFILE)
            && avio_open(&j->out->pb, [destination fileSystemRepresentation], AVIO_FLAG_WRITE) < 0) {
            failure = NSLocalizedString(@"The file cannot be written.", nil);
            break;
        }
        if (avformat_write_header(j->out, NULL) < 0) {
            failure = NSLocalizedString(@"The file cannot be written.", nil);
            break;
        }
        int ret = 0;
        while (ret >= 0 && av_read_frame(j->in, j->packet) >= 0) {
            if (j->packet->stream_index == j->stream) {
                ret = decodeAndQueue(j, j->packet);
            }
            av_packet_unref(j->packet);
        }
        if (ret >= 0) {
            ret = decodeAndQueue(j, NULL);
        }
        if (ret >= 0) {
            ret = queueSamples(j, NULL);
        }
        if (ret >= 0) {
            ret = drainFifo(j, YES);
        }
        if (ret >= 0) {
            ret = encodeFrame(j, NULL);
        }
        if (ret < 0 || av_write_trailer(j->out) < 0) {
            failure = NSLocalizedString(@"Converting failed partway.", nil);
            break;
        }
    } while (0);
    freeJob(j);
    if (failure) {
        [[NSFileManager defaultManager] removeItemAtPath:destination error:NULL];
        if (error) {
            *error = convertError(failure);
        }
        return NO;
    }
    return YES;
}

@end
