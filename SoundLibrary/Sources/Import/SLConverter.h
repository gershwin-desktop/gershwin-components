/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLConverter_h
#define SLConverter_h

#import <Foundation/Foundation.h>

/// The formats songs can be converted to.  The raw values are kept in
/// the defaults.
typedef NS_ENUM(NSInteger, SLAudioFormat) {
    SLAudioFormatAAC,
    SLAudioFormatMP3,
    SLAudioFormatFLAC,
    SLAudioFormatVorbis,
    SLAudioFormatOpus,
    SLAudioFormatWAV,
    SLAudioFormatAIFF
};

/**
 * Converts audio files with FFmpeg's encoders: decoded, resampled where
 * the encoder needs it, encoded and written with the tags given.  Only
 * the formats whose encoder this FFmpeg has are offered.
 */
@interface SLConverter : NSObject

/// NSNumber formats, in menu order.
+ (NSArray *)availableFormats;
+ (NSString *)nameOfFormat:(SLAudioFormat)format;
+ (NSString *)extensionOfFormat:(SLAudioFormat)format;
/// Whether the format throws sound away (and so takes a bit rate).
+ (BOOL)formatIsLossy:(SLAudioFormat)format;

/// The format and bit rate (kbps) the user chose to convert to, from
/// the defaults; a format this FFmpeg cannot write gives way to the
/// first it can.
+ (SLAudioFormat)preferredFormat;
+ (int)preferredBitRate;
/// The bit rates offered for lossy formats, NSNumber kbps.
+ (NSArray *)bitRates;

/// Writes source, converted, to destination (replacing nothing: an
/// existing file is an error).  kbps applies to lossy formats.  tags are
/// keyed as FFmpeg names them.  NO, with the reason, on failure, and no
/// file is left behind.
+ (BOOL)convertFile:(NSString *)source toFile:(NSString *)destination
             format:(SLAudioFormat)format bitRate:(int)kbps tags:(NSDictionary *)tags
              error:(NSError **)error;

@end

#endif /* SLConverter_h */
