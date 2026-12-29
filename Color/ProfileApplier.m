/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ProfileApplier.h"

#include <X11/Xlib.h>
#include <X11/extensions/Xrandr.h>
#ifndef CPB_WITHOUT_LCMS2
#include <lcms2.h>
#endif

/* The size of the ramps read from a profile before they are resampled to a
 * CRTC's own gamma size, which XRandR reports per display. */
static const NSUInteger kRampSize = 1024;

static NSData *
LinearRamp(NSUInteger size)
{
    NSMutableData *d = [NSMutableData dataWithLength:size * sizeof(unsigned short)];
    unsigned short *v = [d mutableBytes];
    NSUInteger i;

    for (i = 0; i < size; i++) {
        v[i] = size > 1 ? (unsigned short)((i * 65535 + (size - 1) / 2) / (size - 1)) : 65535;
    }
    return d;
}

/* The ramp at the CRTC's size: each entry takes the nearest source entry,
 * interpolated linearly between its neighbors. */
static void
Resample(NSData *ramp, unsigned short *out, int size)
{
    const unsigned short *in = [ramp bytes];
    NSUInteger n = [ramp length] / sizeof(unsigned short);
    int i;

    for (i = 0; i < size; i++) {
        double pos = size > 1 ? (double)i * (n - 1) / (size - 1) : 0;
        NSUInteger lo = (NSUInteger)pos;
        NSUInteger hi = lo + 1 < n ? lo + 1 : lo;
        double f = pos - lo;
        out[i] = (unsigned short)(in[lo] + (in[hi] - (double)in[lo]) * f + 0.5);
    }
}

@implementation ProfileApplier
{
    NSMutableDictionary *_activeProfiles;
}

- (id)init
{
    self = [super init];
    if (self) {
        _activeProfiles = [[NSMutableDictionary alloc] init];

        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        NSDictionary *saved = [defaults dictionaryForKey:@"ColorActiveProfiles"];
        if (saved) {
            [_activeProfiles addEntriesFromDictionary:saved];
        }
    }
    return self;
}

- (void)dealloc
{
    [_activeProfiles release];
    [super dealloc];
}

+ (NSArray *)linearRampsOfSize:(NSUInteger)size
{
    NSData *r = LinearRamp(size);
    return [NSArray arrayWithObjects:r, r, r, nil];
}

+ (NSArray *)calibrationRampsOfProfile:(NSString *)profilePath size:(NSUInteger)size
{
#ifdef CPB_WITHOUT_LCMS2
    (void)profilePath;
    (void)size;
    return nil;
#else
    cmsHPROFILE profile;
    cmsToneCurve **curves;
    NSMutableArray *ramps;
    int c;

    if (profilePath == nil || size < 2) {
        return nil;
    }
    profile = cmsOpenProfileFromFile([profilePath fileSystemRepresentation], "r");
    if (profile == NULL) {
        return nil;
    }
    curves = cmsIsTag(profile, cmsSigVcgtTag)
        ? (cmsToneCurve **)cmsReadTag(profile, cmsSigVcgtTag) : NULL;
    if (curves == NULL || curves[0] == NULL || curves[1] == NULL || curves[2] == NULL) {
        cmsCloseProfile(profile);
        return [self linearRampsOfSize:size];
    }
    ramps = [NSMutableArray arrayWithCapacity:3];
    for (c = 0; c < 3; c++) {
        NSMutableData *d = [NSMutableData dataWithLength:size * sizeof(unsigned short)];
        unsigned short *v = [d mutableBytes];
        NSUInteger i;

        for (i = 0; i < size; i++) {
            float y = cmsEvalToneCurveFloat(curves[c], (float)i / (size - 1));
            y = y < 0 ? 0 : (y > 1 ? 1 : y);
            v[i] = (unsigned short)(y * 65535.0f + 0.5f);
        }
        [ramps addObject:d];
    }
    /* The curves belong to the profile and go with it. */
    cmsCloseProfile(profile);
    return ramps;
#endif
}

/* X errors (an output that went away between the query and the set) must
   not end the pane or the login tool. */
static int sXError;

static int
IgnoreXError(Display *dpy, XErrorEvent *e)
{
    (void)dpy;
    (void)e;
    sXError = 1;
    return 0;
}

+ (BOOL)setRamps:(NSArray *)ramps onOutput:(NSString *)displayName
{
    Display *dpy;
    XRRScreenResources *res;
    RRCrtc crtc = None;
    int (*oldHandler)(Display *, XErrorEvent *);
    BOOL ok = NO;
    int i;

    if ([ramps count] != 3 || displayName == nil) {
        return NO;
    }
    dpy = XOpenDisplay(NULL);
    if (dpy == NULL) {
        return NO;
    }
    res = XRRGetScreenResourcesCurrent(dpy, DefaultRootWindow(dpy));
    for (i = 0; res != NULL && i < res->noutput && crtc == None; i++) {
        XRROutputInfo *info = XRRGetOutputInfo(dpy, res, res->outputs[i]);
        if (info != NULL) {
            if (info->crtc != None
                && [displayName isEqualToString:[NSString stringWithUTF8String:info->name]]) {
                crtc = info->crtc;
            }
            XRRFreeOutputInfo(info);
        }
    }
    if (crtc != None) {
        int size = XRRGetCrtcGammaSize(dpy, crtc);
        if (size > 1) {
            XRRCrtcGamma *gamma = XRRAllocGamma(size);
            if (gamma != NULL) {
                Resample([ramps objectAtIndex:0], gamma->red, size);
                Resample([ramps objectAtIndex:1], gamma->green, size);
                Resample([ramps objectAtIndex:2], gamma->blue, size);
                sXError = 0;
                oldHandler = XSetErrorHandler(IgnoreXError);
                XRRSetCrtcGamma(dpy, crtc, gamma);
                XSync(dpy, False);
                XSetErrorHandler(oldHandler);
                ok = !sXError;
                XRRFreeGamma(gamma);
            }
        }
    }
    if (res != NULL) {
        XRRFreeScreenResources(res);
    }
    XCloseDisplay(dpy);
    return ok;
}

+ (BOOL)loadProfile:(NSString *)profilePath forOutput:(NSString *)displayName
{
    NSArray *ramps = [self calibrationRampsOfProfile:profilePath size:kRampSize];

    if (ramps == nil) {
        return NO;
    }
    return [self setRamps:ramps onOutput:displayName];
}

- (BOOL)applyProfile:(NSString *)profilePath forDisplay:(NSString *)displayName
{
    if (!profilePath || !displayName) return NO;

    if (![[self class] loadProfile:profilePath forOutput:displayName]) {
        return NO;
    }
    [_activeProfiles setObject:profilePath forKey:displayName];
    [self saveActiveProfiles];
    return YES;
}

- (BOOL)revertForDisplay:(NSString *)displayName
{
    if (!displayName) return NO;

    if (![[self class] setRamps:[[self class] linearRampsOfSize:kRampSize]
                       onOutput:displayName]) {
        return NO;
    }
    [_activeProfiles removeObjectForKey:displayName];
    [self saveActiveProfiles];
    return YES;
}

- (NSString *)activeProfileForDisplay:(NSString *)displayName
{
    return [_activeProfiles objectForKey:displayName];
}

- (void)saveActiveProfiles
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:_activeProfiles forKey:@"ColorActiveProfiles"];
    [defaults synchronize];
}

@end
