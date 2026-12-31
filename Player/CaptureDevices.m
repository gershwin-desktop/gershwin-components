/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "CaptureDevices.h"

#include <fcntl.h>
#include <unistd.h>
#include <stdlib.h>
#include <string.h>
#include <limits.h>
#include <sys/ioctl.h>
#if defined(CAPTURE_NO_CAMERAS)
// NextBSD has no Video4Linux devices
#elif defined(__OpenBSD__) || defined(__NetBSD__)
#include <sys/videoio.h>
#else
#include <linux/videodev2.h>    // on FreeBSD: the v4l_compat port
#endif

#define CAPTURE_MAX_WIDTH  1920
#define CAPTURE_MAX_HEIGHT 1080
// Below this a camera mode is a slide show, not video
#define CAPTURE_MIN_RATE   15.0

@implementation CaptureDevice

@synthesize name = _name;
@synthesize path = _path;
@synthesize hardware = _hardware;

+ (instancetype)deviceWithName:(NSString *)name path:(NSString *)path
                      hardware:(NSString *)hardware
{
    CaptureDevice *device = [[[CaptureDevice alloc] init] autorelease];
    device->_name = [name copy];
    device->_path = [path copy];
    device->_hardware = [hardware copy];
    return device;
}

- (void)dealloc
{
    [_name release];
    [_path release];
    [_hardware release];
    [super dealloc];
}

@end

// The USB device (not the interface) behind a sysfs device link
static NSString *hardwareOfSysfs(NSString *link)
{
    char real[PATH_MAX];
    if (realpath([link fileSystemRepresentation], real) == NULL) {
        return nil;
    }
    return [[NSString stringWithUTF8String:real] stringByDeletingLastPathComponent];
}

@implementation CaptureDevices

+ (NSValue *)valueWithMode:(CaptureMode)mode
{
    return [NSValue valueWithBytes:&mode objCType:@encode(CaptureMode)];
}

+ (BOOL)bestMode:(CaptureMode *)best ofModes:(NSArray *)modes
{
    BOOL found = NO;
    for (NSValue *value in modes) {
        CaptureMode m;
        [value getValue:&m];
        if (m.width > CAPTURE_MAX_WIDTH || m.height > CAPTURE_MAX_HEIGHT
            || m.framesPerSecond < CAPTURE_MIN_RATE) {
            continue;
        }
        if (found) {
            long area = (long)m.width * m.height;
            long bestArea = (long)best->width * best->height;
            BOOL better = area > bestArea
                || (area == bestArea && m.mjpeg && !best->mjpeg)
                || (area == bestArea && m.mjpeg == best->mjpeg
                    && m.framesPerSecond > best->framesPerSecond);
            if (!better) {
                continue;
            }
        }
        *best = m;
        found = YES;
    }
    return found;
}

#if defined(CAPTURE_NO_CAMERAS)

+ (NSArray *)cameras
{
    return @[];
}

+ (NSArray *)modesOfCamera:(NSString *)path
{
    return @[];
}

#else

static int openCamera(NSString *path, struct v4l2_capability *cap)
{
    int fd = open([path fileSystemRepresentation], O_RDWR | O_NONBLOCK);
    if (fd < 0) {
        return -1;
    }
    if (ioctl(fd, VIDIOC_QUERYCAP, cap) != 0) {
        close(fd);
        return -1;
    }
    // A camera has several nodes; only the capturing one can be recorded
    uint32_t caps = (cap->capabilities & V4L2_CAP_DEVICE_CAPS)
        ? cap->device_caps : cap->capabilities;
    if (!(caps & V4L2_CAP_VIDEO_CAPTURE)) {
        close(fd);
        return -1;
    }
    return fd;
}

+ (NSArray *)cameras
{
    NSMutableArray *cameras = [NSMutableArray array];
    int i;
    for (i = 0; i < 64; i++) {
        NSString *path = [NSString stringWithFormat:@"/dev/video%d", i];
        struct v4l2_capability cap;
        int fd = openCamera(path, &cap);
        if (fd < 0) {
            continue;
        }
        close(fd);
        NSString *name = [NSString stringWithUTF8String:(const char *)cap.card];
        // "USB3 Video: USB3 Video" says the same twice
        NSRange colon = [name rangeOfString:@": "];
        if (colon.location != NSNotFound) {
            name = [name substringToIndex:colon.location];
        }
        // Infrared sensors and the like have no picture format we record
        if ([[self modesOfCamera:path] count] == 0) {
            continue;
        }
        // Menus and the remembered choice go by name, so it must be unique
        NSString *base = name;
        int number = 2;
        while ([[cameras valueForKey:@"name"] containsObject:name]) {
            name = [NSString stringWithFormat:@"%@ %d", base, number++];
        }
        NSString *sysfs = [NSString stringWithFormat:@"/sys/class/video4linux/video%d/device", i];
        [cameras addObject:[CaptureDevice deviceWithName:name path:path
                                                hardware:hardwareOfSysfs(sysfs)]];
    }
    return cameras;
}

static double bestRate(int fd, uint32_t format, int width, int height)
{
    double best = 0.0;
    struct v4l2_frmivalenum interval;
    memset(&interval, 0, sizeof(interval));
    interval.pixel_format = format;
    interval.width = width;
    interval.height = height;
    while (ioctl(fd, VIDIOC_ENUM_FRAMEINTERVALS, &interval) == 0) {
        if (interval.type == V4L2_FRMIVAL_TYPE_DISCRETE) {
            if (interval.discrete.numerator > 0) {
                best = MAX(best, (double)interval.discrete.denominator
                                 / interval.discrete.numerator);
            }
        } else if (interval.stepwise.min.numerator > 0) {
            return (double)interval.stepwise.min.denominator
                   / interval.stepwise.min.numerator;
        }
        interval.index++;
    }
    return best;
}

+ (NSArray *)modesOfCamera:(NSString *)path
{
    NSMutableArray *modes = [NSMutableArray array];
    struct v4l2_capability cap;
    int fd = openCamera(path, &cap);
    if (fd < 0) {
        return modes;
    }
    const uint32_t formats[] = { V4L2_PIX_FMT_MJPEG, V4L2_PIX_FMT_YUYV };
    int f;
    for (f = 0; f < 2; f++) {
        struct v4l2_frmsizeenum size;
        memset(&size, 0, sizeof(size));
        size.pixel_format = formats[f];
        while (ioctl(fd, VIDIOC_ENUM_FRAMESIZES, &size) == 0
               && size.type == V4L2_FRMSIZE_TYPE_DISCRETE) {
            CaptureMode m;
            m.width = size.discrete.width;
            m.height = size.discrete.height;
            m.framesPerSecond = bestRate(fd, formats[f], m.width, m.height);
            m.mjpeg = (formats[f] == V4L2_PIX_FMT_MJPEG);
            [modes addObject:[self valueWithMode:m]];
            size.index++;
        }
    }
    close(fd);
    return modes;
}

#endif

+ (NSString *)microphoneFormatName
{
#if defined(__linux__)
    return @"alsa";
#elif defined(__OpenBSD__)
    return @"sndio";
#else
    return @"oss";
#endif
}

+ (NSArray *)microphonesFromProcPCM:(NSString *)pcm
{
    NSMutableArray *microphones = [NSMutableArray array];
    for (NSString *line in [pcm componentsSeparatedByString:@"\n"]) {
        NSArray *fields = [line componentsSeparatedByString:@" : "];
        if ([fields count] < 3 || [line rangeOfString:@"capture "].location == NSNotFound) {
            continue;
        }
        int card = 0, device = 0;
        if (sscanf([line UTF8String], "%d-%d:", &card, &device) != 2) {
            continue;
        }
        NSString *head = [fields objectAtIndex:0];
        NSRange colon = [head rangeOfString:@": "];
        NSString *name = [head substringFromIndex:NSMaxRange(colon)];
        name = [name stringByReplacingOccurrencesOfString:@" (*)" withString:@""];
        NSString *sysfs = [NSString stringWithFormat:@"/sys/class/sound/card%d/device", card];
        [microphones addObject:[CaptureDevice
            deviceWithName:name
                      path:[NSString stringWithFormat:@"plughw:%d,%d", card, device]
                  hardware:hardwareOfSysfs(sysfs)]];
    }
    return microphones;
}

+ (NSArray *)microphones
{
#if defined(__linux__)
    NSString *pcm = [NSString stringWithContentsOfFile:@"/proc/asound/pcm"
                                              encoding:NSUTF8StringEncoding error:NULL];
    return [self microphonesFromProcPCM:pcm];
#elif defined(__OpenBSD__)
    return @[[CaptureDevice deviceWithName:NSLocalizedString(@"Default Microphone", @"")
                                      path:@"default" hardware:nil]];
#else
    NSMutableArray *microphones = [NSMutableArray array];
    int i;
    for (i = 0; i < 32; i++) {
        NSString *path = [NSString stringWithFormat:@"/dev/dsp%d", i];
        if ([[NSFileManager defaultManager] fileExistsAtPath:path]) {
            [microphones addObject:[CaptureDevice deviceWithName:[path lastPathComponent]
                                                            path:path hardware:nil]];
        }
    }
    return microphones;
#endif
}

+ (CaptureDevice *)microphoneForCamera:(CaptureDevice *)camera
                                  from:(NSArray *)microphones
{
    if ([camera hardware] == nil) {
        return nil;
    }
    for (CaptureDevice *microphone in microphones) {
        if ([[microphone hardware] isEqualToString:[camera hardware]]) {
            return microphone;
        }
    }
    return nil;
}

@end
