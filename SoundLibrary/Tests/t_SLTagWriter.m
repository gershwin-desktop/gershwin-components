/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLTagWriter.m - converting a song into each format FFmpeg can
 * encode here, then writing tags into the result: the tags read back,
 * the other tags stay, and the sound is not touched.  Works on files it
 * makes in a scratch folder. */

#import <Foundation/Foundation.h>
#include <math.h>
#include <unistd.h>
#import "Testing.h"
#import "SLConverter.h"
#import "SLTagWriter.h"

static void put16(NSMutableData *d, uint16_t v)
{
  uint8_t b[2] = { v & 0xff, v >> 8 };
  [d appendBytes: b length: 2];
}

static void put32(NSMutableData *d, uint32_t v)
{
  uint8_t b[4] = { v & 0xff, (v >> 8) & 0xff, (v >> 16) & 0xff, v >> 24 };
  [d appendBytes: b length: 4];
}

// Two seconds of a 440 Hz tone, 44.1 kHz stereo, 16 bit
static NSData *toneWAV(void)
{
  uint32_t frames = 88200;
  NSMutableData *d = [NSMutableData data];
  [d appendBytes: "RIFF" length: 4];
  put32(d, 36 + frames * 4);
  [d appendBytes: "WAVEfmt " length: 8];
  put32(d, 16);
  put16(d, 1);
  put16(d, 2);
  put32(d, 44100);
  put32(d, 44100 * 4);
  put16(d, 4);
  put16(d, 16);
  [d appendBytes: "data" length: 4];
  put32(d, frames * 4);
  for (uint32_t i = 0; i < frames; i++) {
    int16_t s = (int16_t)(sin(2 * M_PI * 440 * i / 44100.0) * 12000);
    put16(d, (uint16_t)s);
    put16(d, (uint16_t)s);
  }
  return d;
}

static NSString *tag(NSDictionary *tags, NSString *key)
{
  for (NSString *k in tags) {
    if ([k caseInsensitiveCompare: key] == NSOrderedSame) {
      return [tags objectForKey: k];
    }
  }
  return nil;
}

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_SLTagWriter-%d", (int)getpid()]];
  [fm createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];
  NSString *wav = [dir stringByAppendingPathComponent: @"Tone.wav"];
  [toneWAV() writeToFile: wav atomically: NO];

  START_SET("which files are written")
    PASS([SLTagWriter canWriteFile: @"/a/b.MP3"], "mp3, whatever the case");
    PASS([SLTagWriter canWriteFile: @"/a/b.m4a"], "m4a");
    PASS([SLTagWriter canWriteFile: @"/a/b.flac"], "flac");
    PASS([SLTagWriter canWriteFile: @"/a/b.ogg"], "ogg");
    PASS([SLTagWriter canWriteFile: @"/a/b.opus"], "opus");
    PASS(![SLTagWriter canWriteFile: @"/a/b.wav"], "not wav");
    NSError *error = nil;
    PASS(![SLTagWriter writeTags: @{@"title": @"X"} toFile: wav error: &error] && error != nil,
         "a wav file is refused, with a reason");
  END_SET("which files are written")

  START_SET("converting fails cleanly")
    NSError *error = nil;
    NSString *bad = [dir stringByAppendingPathComponent: @"Not a song.wav"];
    [@"nothing here" writeToFile: bad atomically: NO encoding: NSUTF8StringEncoding error: NULL];
    NSString *out = [dir stringByAppendingPathComponent: @"Out.flac"];
    PASS(![SLConverter convertFile: bad toFile: out format: SLAudioFormatFLAC bitRate: 0 tags: nil error: &error]
         && error != nil, "a file that is not a song is refused");
    PASS(![fm fileExistsAtPath: out], "and nothing is left behind");
    PASS(![SLConverter convertFile: wav toFile: wav format: SLAudioFormatWAV bitRate: 0 tags: nil error: &error],
         "an existing file is never replaced");
    PASS([fm fileExistsAtPath: wav], "and is still there");
  END_SET("converting fails cleanly")

  START_SET("the chosen format")
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setInteger: SLAudioFormatFLAC forKey: @"SoundLibraryConvertFormat"];
    [defaults setInteger: 192 forKey: @"SoundLibraryConvertBitRate"];
    PASS([SLConverter preferredFormat] == SLAudioFormatFLAC, "the format chosen");
    PASS([SLConverter preferredBitRate] == 192, "the bit rate chosen");
    [defaults setInteger: 99 forKey: @"SoundLibraryConvertFormat"];
    [defaults setInteger: 7 forKey: @"SoundLibraryConvertBitRate"];
    PASS([[SLConverter availableFormats] containsObject: @([SLConverter preferredFormat])],
         "a format that cannot be written gives way to one that can");
    PASS([SLConverter preferredBitRate] == 256, "a bit rate not offered gives way to 256 kbps");
    [defaults removeObjectForKey: @"SoundLibraryConvertFormat"];
    [defaults removeObjectForKey: @"SoundLibraryConvertBitRate"];
    PASS(![SLConverter formatIsLossy: SLAudioFormatFLAC] && [SLConverter formatIsLossy: SLAudioFormatMP3],
         "lossless and lossy formats");
  END_SET("the chosen format")

  NSArray *formats = [SLConverter availableFormats];
  PASS([formats count] > 0, "some formats can be converted to");
  for (NSNumber *n in formats) {
    SLAudioFormat format = (SLAudioFormat)[n integerValue];
    NSString *name = [SLConverter nameOfFormat: format];
    NSString *ext = [SLConverter extensionOfFormat: format];
    START_SET([name UTF8String])
      NSString *path = [dir stringByAppendingPathComponent:
        [NSString stringWithFormat: @"Tone %@.%@", name, ext]];
      NSError *error = nil;
      NSDictionary *first = @{@"title": @"Tone", @"artist": @"Generator", @"album": @"Tests",
                              @"comment": @"keep me"};
      BOOL ok = [SLConverter convertFile: wav toFile: path format: format
                                 bitRate: 128 tags: first error: &error];
      PASS(ok, "%s: converted (%s)", [name UTF8String],
           ok ? "" : [[error localizedDescription] UTF8String]);
      NSDictionary *tags = [SLTagWriter tagsOfFile: path];
      PASS(tags != nil, "%s: the result can be read", [name UTF8String]);
      if ([SLTagWriter canWriteFile: path]) {
        PASS_EQUAL(tag(tags, @"title"), @"Tone", "%s: the converted file has the title", [name UTF8String]);
        PASS_EQUAL(tag(tags, @"artist"), @"Generator", "%s: and the artist", [name UTF8String]);

        NSDictionary *changes = @{@"title": @"Renamed", @"album": @"", @"genre": @"Ambient",
                                  @"track": @"3/12"};
        ok = [SLTagWriter writeTags: changes toFile: path error: &error];
        PASS(ok, "%s: tags written (%s)", [name UTF8String],
             ok ? "" : [[error localizedDescription] UTF8String]);
        tags = [SLTagWriter tagsOfFile: path];
        PASS_EQUAL(tag(tags, @"title"), @"Renamed", "%s: the new title reads back", [name UTF8String]);
        PASS_EQUAL(tag(tags, @"genre"), @"Ambient", "%s: a new tag reads back", [name UTF8String]);
        PASS(tag(tags, @"album") == nil, "%s: an emptied tag is gone", [name UTF8String]);
        PASS_EQUAL(tag(tags, @"artist"), @"Generator", "%s: an unchanged tag stays", [name UTF8String]);
        PASS_EQUAL(tag(tags, @"comment"), @"keep me", "%s: a tag the library does not know stays",
                   [name UTF8String]);
        PASS([tag(tags, @"track") hasPrefix: @"3"], "%s: the track number reads back", [name UTF8String]);

        NSArray *leftovers = [[fm contentsOfDirectoryAtPath: dir error: NULL]
          filteredArrayUsingPredicate: [NSPredicate predicateWithFormat: @"self CONTAINS 'sltags'"]];
        PASS([leftovers count] == 0, "%s: no temporary file is left", [name UTF8String]);
      }
    END_SET([name UTF8String])
  }

  [fm removeItemAtPath: dir error: NULL];
  [arp release];
  return 0;
}
