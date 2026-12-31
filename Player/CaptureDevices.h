/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef CaptureDevices_h
#define CaptureDevices_h

#import <Foundation/Foundation.h>

/// One picture format a camera offers.
typedef struct {
    int width;
    int height;
    double framesPerSecond;
    BOOL mjpeg;    // NO: uncompressed YUYV
} CaptureMode;

/// A camera (or capture dongle) or a microphone.
@interface CaptureDevice : NSObject
{
    NSString *_name;
    NSString *_path;
    NSString *_hardware;
}
/// What menus show.
@property (nonatomic, readonly) NSString *name;
/// What FFmpeg opens: /dev/video0, or plughw:0,0.
@property (nonatomic, readonly) NSString *path;
/// The USB device a camera or microphone belongs to, to pair the sound of a
/// capture dongle with its picture; nil when unknown.
@property (nonatomic, readonly) NSString *hardware;
+ (instancetype)deviceWithName:(NSString *)name path:(NSString *)path
                      hardware:(NSString *)hardware;
@end

@interface CaptureDevices : NSObject
+ (NSArray *)cameras;
+ (NSArray *)microphones;
/// FFmpeg's name of the sound input of this system (alsa, oss or sndio).
+ (NSString *)microphoneFormatName;
/// The microphone on the same hardware as the camera, or nil.
+ (CaptureDevice *)microphoneForCamera:(CaptureDevice *)camera
                                  from:(NSArray *)microphones;
/// The capture devices in the text of /proc/asound/pcm.
+ (NSArray *)microphonesFromProcPCM:(NSString *)pcm;
/// The modes PATH offers; empty when it is not a camera.
+ (NSArray *)modesOfCamera:(NSString *)path;
/// The mode to record with: the largest picture up to 1920 x 1080 at a
/// usable frame rate, compressed preferred as USB carries it at full rate.
/// NO when there is none.
+ (BOOL)bestMode:(CaptureMode *)best ofModes:(NSArray *)modes;
+ (NSValue *)valueWithMode:(CaptureMode)mode;
@end

#endif /* CaptureDevices_h */
