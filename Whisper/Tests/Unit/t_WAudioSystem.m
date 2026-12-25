/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * How the microphone is opened and the start cue played on each supported
 * system; the answers for all of them are checked wherever this runs.
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WAudioSystem.h"

static void check(NSString *name, const char *format, NSString *device,
                  NSString *tool, NSString *last)
{
    WAudioSystem *s = [WAudioSystem systemNamed:name];
    NSString *what = [NSString stringWithFormat:@"%@: ", name];

    PASS(s != nil, "%s is supported", [name UTF8String]);
    PASS_EQUAL([NSString stringWithUTF8String:[s captureFormat]],
               [NSString stringWithUTF8String:format],
               "%s capture format", [what UTF8String]);
    PASS_EQUAL([s captureDeviceForSoundSettings:nil cardsDirectory:@"/nonexistent"],
               device, "%s capture device", [what UTF8String]);
    PASS_EQUAL([s playerName], tool, "%s player", [what UTF8String]);
    PASS_EQUAL([[s playerArgumentsForFile:@"/x.wav"] lastObject], last,
               "%s player target", [what UTF8String]);
}

/* The Linux input, with the given cards plugged in. */
static NSString *input(NSDictionary *settings, NSArray *cards)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [[NSProcessInfo processInfo] globallyUniqueString]];

    for (NSString *card in cards)
        [fm createDirectoryAtPath:[dir stringByAppendingPathComponent:card]
            withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *device = [[WAudioSystem systemNamed:@"Linux"]
        captureDeviceForSoundSettings:settings cardsDirectory:dir];
    [fm removeItemAtPath:dir error:NULL];
    return device;
}

static void checkLinuxInput(void)
{
    NSArray *cards = [NSArray arrayWithObjects:@"PCH", @"Mic", nil];
    NSDictionary *plain = [NSDictionary dictionaryWithObject:@"PCH.6"
                                                      forKey:@"defaultInput"];
    NSDictionary *jack = [NSDictionary dictionaryWithObjectsAndKeys:
        @"PCH.6", @"defaultInput", [NSNumber numberWithBool:YES], @"UseJack",
        @"Mic", @"JackInputCard", nil];

    PASS_EQUAL(input(plain, cards), @"plughw:CARD=PCH,DEV=6",
               "the input chosen in the Sound preferences");
    PASS_EQUAL(input(jack, cards), @"default",
               "JACK's input while its card is plugged in");
    PASS_EQUAL(input(jack, [NSArray arrayWithObject:@"PCH"]),
               @"plughw:CARD=PCH,DEV=6",
               "not JACK's stand-in while its card is away");
    PASS_EQUAL(input(plain, [NSArray array]), @"default",
               "a card that is gone is no choice");
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    check(@"Linux", "alsa", @"default", @"aplay", @"/x.wav");
    /* nil: the input is the one chosen in the Sound preferences */
    check(@"FreeBSD", "oss", nil, @"ffmpeg", @"/dev/dsp");
    check(@"DragonFly", "oss", nil, @"ffmpeg", @"/dev/dsp");
    check(@"NetBSD", "oss", nil, @"ffmpeg", @"/dev/dsp");
    check(@"NextBSD", "oss", @"/dev/dsp", @"ffmpeg", @"/dev/dsp");
    check(@"OpenBSD", "sndio", @"default", @"ffmpeg", @"default");
    PASS([WAudioSystem systemNamed:@"Plan9"] == nil,
         "an unknown system is not guessed at");
    checkLinuxInput();
    PASS([WAudioSystem currentSystem] != nil, "this system is supported");

    [pool drain];
    return 0;
}
