/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLLoudnessAnalyzer_h
#define SLLoudnessAnalyzer_h

#import <Foundation/Foundation.h>

@class SLLibrary;

/**
 * Measures, one at a time and in the background, the songs of the
 * library whose loudness is not known, so loudness leveling can even
 * them out.  Results reach the library on the main thread.
 */
@interface SLLoudnessAnalyzer : NSObject

- (instancetype)initWithLibrary:(SLLibrary *)library;
/// Looks for songs to measure; does nothing while it is measuring.
- (void)start;
- (void)stop;
@property (nonatomic, readonly) BOOL running;

/// The loudness of a file in LUFS, decoded with FFmpeg; NAN when it
/// cannot be read or is silent.  Any thread.
+ (double)loudnessOfFile:(NSString *)path;

@end

#endif /* SLLoudnessAnalyzer_h */
