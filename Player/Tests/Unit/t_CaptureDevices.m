/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_CaptureDevices.m - which camera mode is recorded and which microphone
 * belongs to a camera.  Headless, no hardware. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "CaptureDevices.h"

static NSValue *mode(int w, int h, double fps, BOOL mjpeg)
{
  CaptureMode m = { w, h, fps, mjpeg };
  return [CaptureDevices valueWithMode: m];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  CaptureMode best;

  PASS(![CaptureDevices bestMode: &best ofModes: @[]], "no modes, no choice");

  PASS([CaptureDevices bestMode: &best ofModes:
         (@[mode(640, 480, 30, NO), mode(1920, 1080, 30, YES),
            mode(1280, 720, 60, YES)])]
       && best.width == 1920 && best.mjpeg, "the largest picture wins");

  PASS([CaptureDevices bestMode: &best ofModes:
         (@[mode(1920, 1080, 5, NO), mode(1280, 720, 30, YES)])]
       && best.width == 1280, "a slide show rate does not count");

  PASS([CaptureDevices bestMode: &best ofModes:
         (@[mode(1920, 1080, 30, NO), mode(1920, 1080, 30, YES)])]
       && best.mjpeg, "compressed preferred at the same size");

  PASS([CaptureDevices bestMode: &best ofModes:
         (@[mode(3840, 2160, 30, YES), mode(1920, 1080, 30, YES)])]
       && best.width == 1920, "nothing above 1080p");

  NSArray *mics = [CaptureDevices microphonesFromProcPCM:
    @"00-00: USB Audio : USB Audio : capture 1\n"
    @"01-00: HDA Analog (*) :  : playback 1 : capture 1\n"
    @"01-03: HDMI1 (*) :  : playback 1\n"];
  PASS([mics count] == 2, "playback-only devices are no microphones");
  PASS_EQUAL([[mics objectAtIndex: 0] path], @"plughw:0,0", "ALSA path");
  PASS_EQUAL([[mics objectAtIndex: 1] name], @"HDA Analog", "name without marks");

  CaptureDevice *camera = [CaptureDevice deviceWithName: @"C" path: @"/dev/video0"
                                               hardware: @"usb/4-1"];
  NSArray *paired = @[[CaptureDevice deviceWithName: @"a" path: @"a" hardware: nil],
                      [CaptureDevice deviceWithName: @"b" path: @"b" hardware: @"usb/4-1"]];
  PASS_EQUAL([[CaptureDevices microphoneForCamera: camera from: paired] path], @"b",
             "the sound of the same hardware");
  CaptureDevice *other = [CaptureDevice deviceWithName: @"D" path: @"/dev/video2"
                                              hardware: @"usb/3-4"];
  PASS([CaptureDevices microphoneForCamera: other from: paired] == nil,
       "no guess when nothing matches");

  [pool release];
  return 0;
}
