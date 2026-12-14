/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLTagWriter.h"
#import "SLTagMapping.h"

#include <libavformat/avformat.h>
#include <libavutil/hash.h>
#include <unistd.h>
#include <sys/stat.h>

static NSError *writeError(NSString *reason)
{
    return [NSError errorWithDomain:@"SLTagWriter" code:1
                           userInfo:@{NSLocalizedDescriptionKey: reason}];
}

// The muxer for a file, by its extension; nil for files not written
static const char *muxerFor(NSString *path)
{
    NSString *ext = [[path pathExtension] lowercaseString];
    if ([ext isEqual:@"mp3"]) {
        return "mp3";
    }
    if ([ext isEqual:@"m4a"] || [ext isEqual:@"m4b"]) {
        // The muxer FFmpeg registers for the extension, which writes the
        // tag atoms players read in these files
        const AVOutputFormat *format = av_guess_format(NULL, "sample.m4a", NULL);
        return format ? format->name : NULL;
    }
    if ([ext isEqual:@"flac"]) {
        return "flac";
    }
    if ([ext isEqual:@"ogg"] || [ext isEqual:@"oga"]) {
        return "ogg";
    }
    if ([ext isEqual:@"opus"]) {
        return "opus";
    }
    return NULL;
}

static NSDictionary *dictionaryOf(AVDictionary *d, NSMutableDictionary *into)
{
    // av_dict_iterate needs FFmpeg 6.1; this walk works with the 5.x
    // libraries that Debian stable still ships.
    AVDictionaryEntry *e = NULL;
    while ((e = av_dict_get(d, "", e, AV_DICT_IGNORE_SUFFIX))) {
        NSString *key = [NSString stringWithUTF8String:e->key];
        NSString *value = [NSString stringWithUTF8String:e->value];
        if (key && value) {
            into[key] = value;
        }
    }
    return into;
}

/// What a file's sound and pictures are, to compare a copy with: the
/// number and a digest of the sound packets, and the pictures' bytes
@interface SLMediaFingerprint : NSObject
@property (nonatomic, assign) int64_t packets;
@property (nonatomic, copy) NSData *digest;
@property (nonatomic, copy) NSArray *pictures;
@end

@implementation SLMediaFingerprint
@end

static SLMediaFingerprint *fingerprintOf(NSString *path)
{
    AVFormatContext *fmt = NULL;
    if (avformat_open_input(&fmt, [path fileSystemRepresentation], NULL, NULL) < 0) {
        return nil;
    }
    if (avformat_find_stream_info(fmt, NULL) < 0) {
        avformat_close_input(&fmt);
        return nil;
    }
    int audio = av_find_best_stream(fmt, AVMEDIA_TYPE_AUDIO, -1, -1, NULL, 0);
    if (audio < 0) {
        avformat_close_input(&fmt);
        return nil;
    }
    struct AVHashContext *hash = NULL;
    if (av_hash_alloc(&hash, "SHA256") < 0) {
        avformat_close_input(&fmt);
        return nil;
    }
    av_hash_init(hash);
    SLMediaFingerprint *print = [[SLMediaFingerprint alloc] init];
    NSMutableArray *pictures = [NSMutableArray array];
    for (unsigned i = 0; i < fmt->nb_streams; i++) {
        AVStream *st = fmt->streams[i];
        if ((st->disposition & AV_DISPOSITION_ATTACHED_PIC) && st->attached_pic.size > 0) {
            [pictures addObject:[NSData dataWithBytes:st->attached_pic.data length:st->attached_pic.size]];
        }
    }
    AVPacket *pkt = av_packet_alloc();
    int64_t count = 0;
    while (av_read_frame(fmt, pkt) >= 0) {
        if (pkt->stream_index == audio) {
            av_hash_update(hash, pkt->data, pkt->size);
            count++;
        }
        av_packet_unref(pkt);
    }
    av_packet_free(&pkt);
    uint8_t out[64];
    int size = av_hash_get_size(hash);
    av_hash_final(hash, out);
    av_hash_freep(&hash);
    avformat_close_input(&fmt);
    print.packets = count;
    print.digest = [NSData dataWithBytes:out length:(NSUInteger)size];
    print.pictures = pictures;
    return print;
}

@implementation SLTagWriter

+ (BOOL)canWriteFile:(NSString *)path
{
    return muxerFor(path) != NULL;
}

+ (NSDictionary *)tagsOfFile:(NSString *)path
{
    AVFormatContext *fmt = NULL;
    if (avformat_open_input(&fmt, [path fileSystemRepresentation], NULL, NULL) < 0) {
        return nil;
    }
    avformat_find_stream_info(fmt, NULL);
    NSMutableDictionary *tags = [NSMutableDictionary dictionary];
    int audio = av_find_best_stream(fmt, AVMEDIA_TYPE_AUDIO, -1, -1, NULL, 0);
    if (audio >= 0) {
        dictionaryOf(fmt->streams[audio]->metadata, tags);
    }
    dictionaryOf(fmt->metadata, tags);
    avformat_close_input(&fmt);
    return tags;
}

// Copies every stream of path into temp with the tags; the copy is a
// remux, so no sound is decoded or encoded again
static NSString *remux(NSString *path, NSString *temp, NSDictionary *changes, const char *muxer)
{
    AVFormatContext *in = NULL;
    AVFormatContext *out = NULL;
    NSString *failure = nil;
    AVPacket *pkt = av_packet_alloc();
    int *map = NULL;
    do {
        if (avformat_open_input(&in, [path fileSystemRepresentation], NULL, NULL) < 0
            || avformat_find_stream_info(in, NULL) < 0) {
            failure = NSLocalizedString(@"The file cannot be read.", nil);
            break;
        }
        if (in->nb_chapters > 0) {
            failure = NSLocalizedString(@"Tags in files with chapters are not written.", nil);
            break;
        }
        BOOL ogg = strcmp(muxer, "ogg") == 0 || strcmp(muxer, "opus") == 0;
        int audio = av_find_best_stream(in, AVMEDIA_TYPE_AUDIO, -1, -1, NULL, 0);
        if (audio < 0) {
            failure = NSLocalizedString(@"The file holds no sound.", nil);
            break;
        }
        if (avformat_alloc_output_context2(&out, NULL, muxer, [temp fileSystemRepresentation]) < 0 || out == NULL) {
            failure = NSLocalizedString(@"The file's kind cannot be written.", nil);
            break;
        }
        map = calloc(in->nb_streams, sizeof(int));
        for (unsigned i = 0; i < in->nb_streams; i++) {
            AVStream *ist = in->streams[i];
            // Ogg carries pictures in its comments, which FFmpeg turns
            // into picture streams it cannot write back: such a file is
            // left alone rather than losing its picture
            if (ogg && (int)i != audio) {
                failure = NSLocalizedString(@"Tags in Ogg files with pictures are not written.", nil);
                break;
            }
            // Anything else beside the sound and its pictures (a second
            // sound, a chapter or time code track) might not survive
            // the copy, so the file is left alone
            if ((int)i != audio && !(ist->disposition & AV_DISPOSITION_ATTACHED_PIC)) {
                failure = NSLocalizedString(@"The file holds more than one song's sound and pictures.", nil);
                break;
            }
            AVStream *ost = avformat_new_stream(out, NULL);
            if (ost == NULL || avcodec_parameters_copy(ost->codecpar, ist->codecpar) < 0) {
                failure = NSLocalizedString(@"The file cannot be copied.", nil);
                break;
            }
            ost->codecpar->codec_tag = 0;
            ost->time_base = ist->time_base;
            ost->disposition = ist->disposition;
            av_dict_copy(&ost->metadata, ist->metadata, 0);
            map[i] = ost->index;
        }
        if (failure) {
            break;
        }
        // The file's tags, and for Ogg the sound stream's, which hold them
        NSMutableDictionary *existing = [NSMutableDictionary dictionary];
        dictionaryOf(in->metadata, existing);
        AVDictionary **target = &out->metadata;
        if (ogg) {
            dictionaryOf(in->streams[audio]->metadata, existing);
            target = &out->streams[map[audio]]->metadata;
            av_dict_free(target);
        }
        NSDictionary *merged = SLMergeTags(existing, changes);
        for (NSString *key in merged) {
            av_dict_set(target, [key UTF8String], [merged[key] UTF8String], 0);
        }
        if (avio_open(&out->pb, [temp fileSystemRepresentation], AVIO_FLAG_WRITE) < 0) {
            failure = NSLocalizedString(@"The folder cannot be written to.", nil);
            break;
        }
        if (avformat_write_header(out, NULL) < 0) {
            failure = NSLocalizedString(@"The file's kind cannot be written.", nil);
            break;
        }
        int ret = 0;
        while ((ret = av_read_frame(in, pkt)) >= 0) {
            AVStream *ist = in->streams[pkt->stream_index];
            AVStream *ost = out->streams[map[pkt->stream_index]];
            av_packet_rescale_ts(pkt, ist->time_base, ost->time_base);
            pkt->stream_index = ost->index;
            pkt->pos = -1;
            if (av_interleaved_write_frame(out, pkt) < 0) {
                failure = NSLocalizedString(@"The copy could not be written.", nil);
                break;
            }
        }
        if (failure) {
            break;
        }
        if (av_write_trailer(out) < 0) {
            failure = NSLocalizedString(@"The copy could not be finished.", nil);
        }
    } while (0);
    av_packet_free(&pkt);
    free(map);
    avformat_close_input(&in);
    if (out) {
        avio_closep(&out->pb);
        avformat_free_context(out);
    }
    return failure;
}

+ (BOOL)writeTags:(NSDictionary *)tags toFile:(NSString *)path error:(NSError **)error
{
    const char *muxer = muxerFor(path);
    if (muxer == NULL) {
        if (error) {
            *error = writeError(NSLocalizedString(@"Tags are not written into files of this kind.", nil));
        }
        return NO;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = [path stringByDeletingLastPathComponent];
    NSString *temp = [dir stringByAppendingPathComponent:
        [NSString stringWithFormat:@".%@.sltags-%d.%@", [[path lastPathComponent] stringByDeletingPathExtension],
                                   (int)getpid(), [path pathExtension]]];
    [fm removeItemAtPath:temp error:NULL];
    NSString *failure = remux(path, temp, tags, muxer);
    if (failure == nil) {
        SLMediaFingerprint *before = fingerprintOf(path);
        SLMediaFingerprint *after = fingerprintOf(temp);
        if (before == nil || after == nil || before.packets != after.packets
            || ![before.digest isEqual:after.digest] || ![before.pictures isEqual:after.pictures]) {
            failure = NSLocalizedString(@"The copy did not hold the same sound, so the file was left alone.", nil);
        }
    }
    if (failure == nil) {
        // The file keeps its permissions
        struct stat st;
        if (stat([path fileSystemRepresentation], &st) == 0) {
            chmod([temp fileSystemRepresentation], st.st_mode & 07777);
        }
        if (rename([temp fileSystemRepresentation], [path fileSystemRepresentation]) != 0) {
            failure = NSLocalizedString(@"The file could not be replaced.", nil);
        }
    }
    if (failure) {
        [fm removeItemAtPath:temp error:NULL];
        if (error) {
            *error = writeError(failure);
        }
        return NO;
    }
    return YES;
}

@end
