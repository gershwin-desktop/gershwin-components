/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PlayerMediaInfo.h"

#include <libavformat/avformat.h>

// Tags as FFmpeg names them, whatever the container (ID3, Vorbis comments,
// MP4 atoms, RIFF INFO)
static void addTags(AVDictionary *metadata, NSMutableDictionary *tags)
{
    AVDictionaryEntry *entry = NULL;
    while ((entry = av_dict_get(metadata, "", entry, AV_DICT_IGNORE_SUFFIX)) != NULL) {
        NSString *key = [[NSString stringWithUTF8String:entry->key] lowercaseString];
        NSString *value = [NSString stringWithUTF8String:entry->value];
        // The container's tags win over those of a single stream
        if (key && [value length] > 0 && ![tags objectForKey:key]) {
            [tags setObject:value forKey:key];
        }
    }
}

@implementation PlayerMediaInfo

+ (instancetype)infoForItem:(NSString *)item
{
    return [self infoForItem:item probingStreams:NO];
}

+ (instancetype)detailedInfoForItem:(NSString *)item
{
    return [self infoForItem:item probingStreams:YES];
}

+ (instancetype)infoForItem:(NSString *)item probingStreams:(BOOL)probe
{
    if ([item rangeOfString:@"://"].location != NSNotFound && ![item hasPrefix:@"file://"]) {
        return nil;
    }
    AVFormatContext *ctx = NULL;
    if (avformat_open_input(&ctx, [item fileSystemRepresentation], NULL, NULL) < 0) {
        return nil;
    }

    if (probe && avformat_find_stream_info(ctx, NULL) < 0) {
        avformat_close_input(&ctx);
        return nil;
    }

    NSMutableDictionary *tags = [NSMutableDictionary dictionary];
    NSInteger sampleRate = 0;
    NSData *artwork = nil;
    addTags(ctx->metadata, tags);
    unsigned int i;
    for (i = 0; i < ctx->nb_streams; i++) {
        AVStream *stream = ctx->streams[i];
        // Ogg and Opus keep their tags on the audio stream
        addTags(stream->metadata, tags);
        if (stream->codecpar->codec_type == AVMEDIA_TYPE_AUDIO && sampleRate == 0) {
            sampleRate = stream->codecpar->sample_rate;
        }
        if ((stream->disposition & AV_DISPOSITION_ATTACHED_PIC)
            && artwork == nil && stream->attached_pic.size > 0) {
            artwork = [NSData dataWithBytes:stream->attached_pic.data
                                     length:stream->attached_pic.size];
        }
    }
    NSMutableArray *chapters = [NSMutableArray arrayWithCapacity:ctx->nb_chapters];
    for (i = 0; i < ctx->nb_chapters; i++) {
        AVChapter *chapter = ctx->chapters[i];
        double base = av_q2d(chapter->time_base);
        AVDictionaryEntry *title = av_dict_get(chapter->metadata, "title", NULL, 0);
        NSString *name = title ? [NSString stringWithUTF8String:title->value] : nil;
        [chapters addObject:@{@"title": name ?: @"",
                              @"start": @(chapter->start * base),
                              @"end": @(chapter->end * base)}];
    }
    NSTimeInterval duration = ctx->duration > 0 ? (NSTimeInterval)ctx->duration / AV_TIME_BASE : 0;
    NSInteger bitRate = ctx->bit_rate > 0 ? (NSInteger)ctx->bit_rate : 0;
    avformat_close_input(&ctx);

    PlayerMediaInfo *info = [[[self alloc] init] autorelease];
    info->_duration = duration;
    info->_bitRate = bitRate;
    info->_sampleRate = sampleRate;
    info->_tags = [tags copy];
    info->_artwork = [artwork retain];
    info->_chapters = [chapters copy];
    return info;
}

- (void)dealloc
{
    [_tags release];
    [_artwork release];
    [_chapters release];
    [super dealloc];
}

- (NSString *)title { return [_tags objectForKey:@"title"]; }
- (NSString *)artist { return [_tags objectForKey:@"artist"] ?: [_tags objectForKey:@"album_artist"]; }
- (NSString *)album { return [_tags objectForKey:@"album"]; }
- (NSString *)genre { return [_tags objectForKey:@"genre"]; }
- (NSString *)composer { return [_tags objectForKey:@"composer"]; }
- (NSData *)artwork { return _artwork; }
- (NSArray *)chapters { return _chapters; }
- (NSString *)albumArtist { return [_tags objectForKey:@"album_artist"]; }
- (NSDictionary *)tags { return _tags; }
- (NSTimeInterval)duration { return _duration; }
- (NSInteger)bitRate { return _bitRate; }
- (NSInteger)sampleRate { return _sampleRate; }

@end
