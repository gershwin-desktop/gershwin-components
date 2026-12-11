/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLEqualizer.h"
#import "SLTrack.h"
#import "SLLoudness.h"
#include <math.h>
#include <pthread.h>

const float SLEqualizerBandFrequencies[SLEqualizerBandCount] = {
    32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000
};
const float SLEqualizerRange = 12.0f;

// An octave wide: neighbouring bands overlap a little, so a curve set on
// the sliders comes out smooth
static const double kBandQ = 1.41;

@implementation SLEqualizerPreset
{
    float _bands[SLEqualizerBandCount];
}

static float clampGain(float g)
{
    if (isnan(g)) {
        return 0.0f;
    }
    return fmaxf(-SLEqualizerRange, fminf(SLEqualizerRange, g));
}

- (instancetype)initWithName:(NSString *)name preamp:(float)preamp bands:(const float *)bands
{
    self = [super init];
    if (self) {
        _name = [name copy];
        _preamp = clampGain(preamp);
        for (NSUInteger i = 0; i < SLEqualizerBandCount; i++) {
            _bands[i] = bands ? clampGain(bands[i]) : 0.0f;
        }
    }
    return self;
}

- (instancetype)init
{
    return [self initWithName:@"" preamp:0 bands:NULL];
}

- (id)copyWithZone:(NSZone *)zone
{
    return [[SLEqualizerPreset alloc] initWithName:_name preamp:_preamp bands:_bands];
}

- (void)setPreamp:(float)preamp
{
    _preamp = clampGain(preamp);
}

- (float)gainOfBand:(NSUInteger)band
{
    return band < SLEqualizerBandCount ? _bands[band] : 0.0f;
}

- (void)setGain:(float)gain ofBand:(NSUInteger)band
{
    if (band < SLEqualizerBandCount) {
        _bands[band] = clampGain(gain);
    }
}

- (BOOL)isFlat
{
    if (fabsf(_preamp) > 0.01f) {
        return NO;
    }
    for (NSUInteger i = 0; i < SLEqualizerBandCount; i++) {
        if (fabsf(_bands[i]) > 0.01f) {
            return NO;
        }
    }
    return YES;
}

- (BOOL)isEqual:(id)other
{
    if (![other isKindOfClass:[SLEqualizerPreset class]]) {
        return NO;
    }
    SLEqualizerPreset *p = other;
    if (![_name isEqual:p.name] || fabsf(_preamp - p.preamp) > 0.001f) {
        return NO;
    }
    for (NSUInteger i = 0; i < SLEqualizerBandCount; i++) {
        if (fabsf(_bands[i] - [p gainOfBand:i]) > 0.001f) {
            return NO;
        }
    }
    return YES;
}

- (NSUInteger)hash
{
    return [_name hash];
}

- (NSDictionary *)propertyList
{
    NSMutableArray *bands = [NSMutableArray array];
    for (NSUInteger i = 0; i < SLEqualizerBandCount; i++) {
        [bands addObject:@(_bands[i])];
    }
    return @{@"Name": _name ?: @"", @"Preamp": @(_preamp), @"Bands": bands};
}

+ (instancetype)presetWithPropertyList:(id)plist
{
    if (![plist isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    NSString *name = plist[@"Name"];
    NSArray *bands = plist[@"Bands"];
    if (![name isKindOfClass:[NSString class]] || [name length] == 0
        || ![bands isKindOfClass:[NSArray class]] || [bands count] != SLEqualizerBandCount) {
        return nil;
    }
    float values[SLEqualizerBandCount];
    for (NSUInteger i = 0; i < SLEqualizerBandCount; i++) {
        id b = bands[i];
        if (![b respondsToSelector:@selector(floatValue)]) {
            return nil;
        }
        values[i] = [b floatValue];
    }
    id preamp = plist[@"Preamp"];
    float pre = [preamp respondsToSelector:@selector(floatValue)] ? [preamp floatValue] : 0.0f;
    return [[self alloc] initWithName:name preamp:pre bands:values];
}

+ (NSArray *)builtInPresets
{
    static NSArray *presets;
    @synchronized (self) {
        if (presets) {
            return presets;
        }
        // Gains from 32 Hz up to 16 kHz.  The preamp leaves headroom where
        // the curve lifts much, so loud songs do not clip.
        struct { const char *name; float preamp; float b[SLEqualizerBandCount]; } table[] = {
            {"Flat", 0, {0, 0, 0, 0, 0, 0, 0, 0, 0, 0}},
            {"Acoustic", -1, {4, 4, 3, 1, 1.5, 1.5, 3, 3.5, 3, 2}},
            {"Bass Lift", -3, {5.5, 4.5, 3.5, 2, 1, 0, 0, 0, 0, 0}},
            {"Bass Cut", 0, {-5.5, -4.5, -3.5, -2, -1, 0, 0, 0, 0, 0}},
            {"Classical", 0, {4, 3, 2.5, 2, -1, -1, 0, 2, 3, 3.5}},
            {"Dance", -2, {3.5, 6, 4.5, 0, 1.5, 3, 4.5, 4, 3, 0}},
            {"Deep", -2, {4.5, 3.5, 1.5, 1, 2.5, 2, 1.5, -2, -3.5, -4.5}},
            {"Electronic", -2, {4, 3.5, 1, 0, -2, 2, 1, 1.5, 4, 4.5}},
            {"Hip Hop", -2, {4.5, 4, 1.5, 3, -1, -1, 1.5, -0.5, 2, 3}},
            {"Jazz", -1, {3.5, 2.5, 1, 2, -1.5, -1.5, 0, 1, 2.5, 3.5}},
            {"Late Night", 0, {-2, -1, 0, 1, 2, 1.5, 0.5, -1, -2, -3}},
            {"Loudness", -3, {5.5, 4, 0, 0, -2, 0, -1, -4.5, 5, 1}},
            {"Lounge", 0, {-3, -1.5, -0.5, 1.5, 4, 2.5, 0, -1.5, 2, 1}},
            {"Piano", 0, {2.5, 1.5, 0, 2, 2.5, 1.5, 3, 3.5, 2.5, 3}},
            {"Pop", 0, {-1.5, -1, 0, 2, 4, 4, 2, 0, -1, -1.5}},
            {"R&B", -2, {2.5, 6.5, 5.5, 1.5, -2, -1.5, 2, 2.5, 3, 3.5}},
            {"Rock", -2, {5, 4, 3, 1.5, -0.5, -1, 0.5, 2.5, 3.5, 4.5}},
            {"Small Speakers", -2, {5.5, 4, 3.5, 2.5, 1, 0, -1, -2, -3, -4}},
            {"Spoken Word", 0, {-3.5, -0.5, 0, 0.5, 3.5, 4.5, 4.5, 4, 2.5, 0}},
            {"Treble Lift", -3, {0, 0, 0, 0, 0, 1, 2.5, 3.5, 4.5, 5.5}},
            {"Treble Cut", 0, {0, 0, 0, 0, 0, -1, -2.5, -3.5, -4.5, -5.5}},
            {"Vocal Lift", -1, {-1.5, -3, -3, 1.5, 3.5, 3.5, 3, 1.5, 0, -1.5}},
        };
        NSMutableArray *list = [NSMutableArray array];
        for (size_t i = 0; i < sizeof(table) / sizeof(table[0]); i++) {
            [list addObject:[[SLEqualizerPreset alloc] initWithName:@(table[i].name)
                                                             preamp:table[i].preamp
                                                              bands:table[i].b]];
        }
        presets = [list copy];
    }
    return presets;
}

+ (SLEqualizerPreset *)presetNamed:(NSString *)name userPresets:(NSArray *)userPresets
{
    if ([name length] == 0) {
        return nil;
    }
    for (SLEqualizerPreset *p in userPresets) {
        if ([p.name isEqual:name]) {
            return p;
        }
    }
    for (SLEqualizerPreset *p in [self builtInPresets]) {
        if ([p.name isEqual:name]) {
            return p;
        }
    }
    return nil;
}

@end

float SLGainOfTrack(SLTrack *track, BOOL leveling)
{
    double factor = 1.0 + MAX(-255, MIN(255, track.volumeAdjustment)) / 255.0;
    if (factor <= 0.001) {
        return -60.0f;
    }
    double gain = 20.0 * log10(factor);
    if (leveling && track) {
        gain += SLLevelingGainForLoudness(SLLoudnessOfTrack(track));
    }
    return (float)gain;
}

#pragma mark - The sound shaper

// One peaking filter (the audio equalizer cookbook form), normalized so
// a0 is 1
typedef struct {
    double b0, b1, b2, a1, a2;
} Biquad;

typedef struct {
    double x1, x2, y1, y2;
} BiquadState;

@implementation SLSoundShaper
{
    pthread_mutex_t _lock;
    // Main thread side: what was asked for, and a count that tells the
    // playback thread to pick it up
    SLEqualizerPreset *_preset;
    float _gain;
    unsigned _generation;

    // Playback thread side
    unsigned _appliedGeneration;
    int _appliedRate;
    int _bandCount;
    Biquad _filters[SLEqualizerBandCount];
    BiquadState _state[2][SLEqualizerBandCount];
    float _factor;
}

+ (float)factorForDecibels:(float)dB
{
    if (isnan(dB)) {
        return 1.0f;
    }
    dB = fmaxf(-60.0f, fminf(24.0f, dB));
    return powf(10.0f, dB / 20.0f);
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        pthread_mutex_init(&_lock, NULL);
        _factor = 1.0f;
        _appliedGeneration = (unsigned)-1;
    }
    return self;
}

- (void)dealloc
{
    pthread_mutex_destroy(&_lock);
}

- (SLEqualizerPreset *)preset
{
    pthread_mutex_lock(&_lock);
    SLEqualizerPreset *p = _preset;
    pthread_mutex_unlock(&_lock);
    return p;
}

- (void)setPreset:(SLEqualizerPreset *)preset
{
    SLEqualizerPreset *copy = [preset copy];
    pthread_mutex_lock(&_lock);
    _preset = copy;
    _generation++;
    pthread_mutex_unlock(&_lock);
}

- (float)gain
{
    pthread_mutex_lock(&_lock);
    float g = _gain;
    pthread_mutex_unlock(&_lock);
    return g;
}

- (void)setGain:(float)gain
{
    pthread_mutex_lock(&_lock);
    _gain = gain;
    _generation++;
    pthread_mutex_unlock(&_lock);
}

static Biquad peakingFilter(double frequency, double gainDB, double rate)
{
    double A = pow(10.0, gainDB / 40.0);
    double w0 = 2.0 * M_PI * frequency / rate;
    double alpha = sin(w0) / (2.0 * kBandQ);
    double cw = cos(w0);
    double a0 = 1.0 + alpha / A;
    Biquad f;
    f.b0 = (1.0 + alpha * A) / a0;
    f.b1 = (-2.0 * cw) / a0;
    f.b2 = (1.0 - alpha * A) / a0;
    f.a1 = (-2.0 * cw) / a0;
    f.a2 = (1.0 - alpha / A) / a0;
    return f;
}

// Playback thread: takes up what the main thread asked for.  The filter
// memory is kept across changes so moving a slider does not click.
- (void)updateForRate:(int)rate
{
    pthread_mutex_lock(&_lock);
    if (_generation == _appliedGeneration && rate == _appliedRate) {
        pthread_mutex_unlock(&_lock);
        return;
    }
    SLEqualizerPreset *preset = _preset;
    float gain = _gain;
    _appliedGeneration = _generation;
    pthread_mutex_unlock(&_lock);

    if (rate != _appliedRate) {
        memset(_state, 0, sizeof(_state));
    }
    _appliedRate = rate;
    _bandCount = 0;
    float total = gain;
    if (preset && ![preset isFlat]) {
        total += preset.preamp;
        for (NSUInteger i = 0; i < SLEqualizerBandCount; i++) {
            float g = [preset gainOfBand:i];
            // A band at or above half the sample rate cannot be shaped
            if (fabsf(g) < 0.01f || SLEqualizerBandFrequencies[i] >= rate * 0.45) {
                continue;
            }
            _filters[_bandCount++] = peakingFilter(SLEqualizerBandFrequencies[i], g, rate);
        }
    }
    _factor = [SLSoundShaper factorForDecibels:total];
}

- (void)processSamples:(int16_t *)samples frames:(int)frames sampleRate:(int)sampleRate
{
    if (sampleRate <= 0 || frames <= 0) {
        return;
    }
    [self updateForRate:sampleRate];
    if (_bandCount == 0 && _factor == 1.0f) {
        return;
    }
    int bands = _bandCount;
    float factor = _factor;
    for (int i = 0; i < frames; i++) {
        for (int ch = 0; ch < 2; ch++) {
            double x = samples[i * 2 + ch] * factor;
            for (int b = 0; b < bands; b++) {
                Biquad *f = &_filters[b];
                BiquadState *s = &_state[ch][b];
                double y = f->b0 * x + f->b1 * s->x1 + f->b2 * s->x2 - f->a1 * s->y1 - f->a2 * s->y2;
                s->x2 = s->x1;
                s->x1 = x;
                s->y2 = s->y1;
                // Denormals after a quiet passage would slow the thread
                if (fabs(y) < 1e-15) {
                    y = 0.0;
                }
                s->y1 = y;
                x = y;
            }
            if (x > 32767.0) {
                x = 32767.0;
            } else if (x < -32768.0) {
                x = -32768.0;
            }
            samples[i * 2 + ch] = (int16_t)lrint(x);
        }
    }
}

@end
