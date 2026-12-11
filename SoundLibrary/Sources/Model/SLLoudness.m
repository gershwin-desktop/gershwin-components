/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLLoudness.h"
#import "SLTrack.h"
#include <math.h>

const double SLLoudnessTarget = -16.0;

// ReplayGain 2 aims at -18 LUFS, R128 tags at -23 LUFS
static const double kReplayGainReference = -18.0;
static const double kR128Reference = -23.0;

typedef struct {
    double b0, b1, b2, a1, a2;
    double x1[2], x2[2], y1[2], y2[2];
} KFilter;

static double runFilter(KFilter *f, int ch, double x)
{
    double y = f->b0 * x + f->b1 * f->x1[ch] + f->b2 * f->x2[ch] - f->a1 * f->y1[ch] - f->a2 * f->y2[ch];
    f->x2[ch] = f->x1[ch];
    f->x1[ch] = x;
    f->y2[ch] = f->y1[ch];
    f->y1[ch] = fabs(y) < 1e-25 ? 0.0 : y;
    return y;
}

@implementation SLLoudnessMeter
{
    KFilter _shelf;
    KFilter _highPass;
    int _rate;
    // Blocks of 400 ms that overlap by three quarters: the sums of the
    // four 100 ms quarters make each block
    int _quarterFrames;
    int _quarterFill;
    double _quarterSum;
    double _quarters[4];
    int _quartersSeen;
    NSMutableData *_blocks;   // double: mean square of each block
}

- (instancetype)initWithSampleRate:(int)rate
{
    self = [super init];
    if (self) {
        _rate = rate > 0 ? rate : 44100;
        _quarterFrames = MAX(1, _rate / 10);
        _blocks = [NSMutableData data];
        // The weighting of BS.1770: a shelf that lifts what is above
        // about 1.7 kHz by 4 dB, then a high pass at about 38 Hz.  Both
        // are designed in the analog domain and mapped to this rate.
        double K = tan(M_PI * 1681.974450955533 / _rate);
        double Vh = pow(10.0, 3.999843853973347 / 20.0);
        double Vb = pow(Vh, 0.4996667741545416);
        double Q = 0.7071752369554196;
        double a0 = 1.0 + K / Q + K * K;
        _shelf.b0 = (Vh + Vb * K / Q + K * K) / a0;
        _shelf.b1 = 2.0 * (K * K - Vh) / a0;
        _shelf.b2 = (Vh - Vb * K / Q + K * K) / a0;
        _shelf.a1 = 2.0 * (K * K - 1.0) / a0;
        _shelf.a2 = (1.0 - K / Q + K * K) / a0;

        K = tan(M_PI * 38.13547087602444 / _rate);
        Q = 0.5003270373238773;
        a0 = 1.0 + K / Q + K * K;
        _highPass.b0 = 1.0;
        _highPass.b1 = -2.0;
        _highPass.b2 = 1.0;
        _highPass.a1 = 2.0 * (K * K - 1.0) / a0;
        _highPass.a2 = (1.0 - K / Q + K * K) / a0;
    }
    return self;
}

- (void)addSamples:(const int16_t *)samples frames:(int)frames
{
    for (int i = 0; i < frames; i++) {
        for (int ch = 0; ch < 2; ch++) {
            double x = samples[i * 2 + ch] / 32768.0;
            double y = runFilter(&_highPass, ch, runFilter(&_shelf, ch, x));
            _quarterSum += y * y;
        }
        if (++_quarterFill == _quarterFrames) {
            _quarters[_quartersSeen % 4] = _quarterSum;
            _quartersSeen++;
            _quarterSum = 0;
            _quarterFill = 0;
            if (_quartersSeen >= 4) {
                double sum = _quarters[0] + _quarters[1] + _quarters[2] + _quarters[3];
                double meanSquare = sum / (4.0 * _quarterFrames);
                [_blocks appendBytes:&meanSquare length:sizeof(meanSquare)];
            }
        }
    }
}

static double loudnessOf(double meanSquare)
{
    return -0.691 + 10.0 * log10(meanSquare);
}

- (double)integratedLoudness
{
    const double *blocks = [_blocks bytes];
    NSUInteger count = [_blocks length] / sizeof(double);
    // Blocks under -70 LUFS are silence
    double sum = 0;
    NSUInteger n = 0;
    for (NSUInteger i = 0; i < count; i++) {
        if (blocks[i] > 0 && loudnessOf(blocks[i]) > -70.0) {
            sum += blocks[i];
            n++;
        }
    }
    if (n == 0) {
        return NAN;
    }
    // Then those more than 10 LU under the loudness of the rest
    double relativeGate = loudnessOf(sum / n) - 10.0;
    double gatedSum = 0;
    NSUInteger gated = 0;
    for (NSUInteger i = 0; i < count; i++) {
        if (blocks[i] > 0) {
            double l = loudnessOf(blocks[i]);
            if (l > -70.0 && l > relativeGate) {
                gatedSum += blocks[i];
                gated++;
            }
        }
    }
    return gated ? loudnessOf(gatedSum / gated) : NAN;
}

@end

double SLLevelingGainForLoudness(double lufs)
{
    if (isnan(lufs)) {
        return 0.0;
    }
    // Lifting a quiet song far would clip its peaks
    return fmax(-15.0, fmin(6.0, SLLoudnessTarget - lufs));
}

static double leadingNumber(id value, BOOL *found)
{
    *found = NO;
    if (![value isKindOfClass:[NSString class]]) {
        return 0;
    }
    NSScanner *scanner = [NSScanner scannerWithString:value];
    double d = 0;
    if ([scanner scanDouble:&d] && isfinite(d)) {
        *found = YES;
    }
    return d;
}

double SLLoudnessFromTags(NSDictionary *tags)
{
    BOOL found;
    for (NSString *key in tags) {
        NSString *lower = [key lowercaseString];
        if ([lower isEqual:@"replaygain_track_gain"]) {
            double gain = leadingNumber(tags[key], &found);
            if (found) {
                return kReplayGainReference - gain;
            }
        }
    }
    for (NSString *key in tags) {
        if ([[key lowercaseString] isEqual:@"r128_track_gain"]) {
            // A whole number of 1/256 dB
            double gain = leadingNumber(tags[key], &found);
            if (found) {
                return kR128Reference - gain / 256.0;
            }
        }
    }
    return NAN;
}

NSInteger SLStoredLoudness(double lufs)
{
    if (isnan(lufs) || isinf(lufs)) {
        return 0;
    }
    NSInteger stored = (NSInteger)lround(lufs * 100.0);
    // 0 means not measured; a song at exactly 0 LUFS is near enough
    return stored == 0 ? -1 : stored;
}

double SLLoudnessOfTrack(SLTrack *track)
{
    return track.loudness == 0 ? NAN : track.loudness / 100.0;
}
