/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ObjectTesting.h"
#import <Foundation/Foundation.h>
#include "../../SoundBalance.c"

static const char *stereo =
    "Simple mixer control 'Master',0\n"
    "  Capabilities: pvolume pswitch pswitch-joined\n"
    "  Playback channels: Front Left - Front Right\n"
    "  Limits: Playback 0 - 87\n"
    "  Mono:\n"
    "  Front Left: Playback 61 [70%] [-19.50dB] [on]\n"
    "  Front Right: Playback 30 [35%] [-42.75dB] [on]\n";

static const char *mono =
    "Simple mixer control 'Speaker',0\n"
    "  Capabilities: pvolume pvolume-joined\n"
    "  Playback channels: Mono\n"
    "  Mono: Playback 40 [55%] [-10.00dB]\n";

static const char *combined =
    "Simple mixer control 'Line',0\n"
    "  Front Left: Capture 10 [12%] [on]\n"
    "  Front Right: Capture 10 [12%] [on]\n"
    "  Front Left: Playback 50 [80%] [on]\n"
    "  Front Right: Playback 50 [80%] [on]\n";

/* gnustep-2.0 makes short @"" literals tagged objects: one long literal
   keeps the constant string section the runtime links against. */
static NSString *const suiteName = @"balance and channel levels";

int
main(void)
{
	NSAutoreleasePool *pool = [NSAutoreleasePool new];

	NSLog(@"%@", suiteName);
	int l = -1, r = -1;

	START_SET("balance of levels")
	PASS(SoundBalanceOfLevels(70, 70) == 0.5f, "equal levels are the middle");
	PASS(SoundBalanceOfLevels(0, 0) == 0.5f, "silence is the middle");
	PASS(SoundBalanceOfLevels(80, 0) == 0.0f, "only the left channel is full left");
	PASS(SoundBalanceOfLevels(0, 80) == 1.0f, "only the right channel is full right");
	PASS(SoundBalanceOfLevels(80, 40) == 0.25f, "the right at half is a quarter");
	PASS(SoundBalanceOfLevels(40, 80) == 0.75f, "the left at half is three quarters");
	END_SET("balance of levels")

	START_SET("levels for a balance")
	SoundLevelsForBalance(70, 0.5f, &l, &r);
	PASS(l == 70 && r == 70, "the middle keeps both at the volume");
	SoundLevelsForBalance(70, 0.0f, &l, &r);
	PASS(l == 70 && r == 0, "full left silences the right");
	SoundLevelsForBalance(70, 1.0f, &l, &r);
	PASS(l == 0 && r == 70, "full right silences the left");
	SoundLevelsForBalance(80, 0.25f, &l, &r);
	PASS(l == 80 && r == 40, "a quarter halves the right");
	SoundLevelsForBalance(150, 2.0f, &l, &r);
	PASS(l == 0 && r == 100, "out of range values are clamped");
	SoundLevelsForBalance(50, 0.0f / 0.0f, &l, &r);
	PASS(l == 50 && r == 0, "no balance at all is taken as full left");
	END_SET("levels for a balance")

	START_SET("round trip")
	int level, step, worst = 0;
	for (level = 10; level <= 100; level += 10) {
		for (step = 0; step <= 20; step++) {
			float b = step / 20.0f;
			SoundLevelsForBalance(level, b, &l, &r);
			int back = (int)(SoundBalanceOfLevels(l, r) * 100.0f + 0.5f);
			int want = (int)(b * 100.0f + 0.5f);
			if (abs(back - want) > worst) {
				worst = abs(back - want);
			}
			/* setting it again from what was read keeps the volume */
			int l2, r2;
			SoundLevelsForBalance(l > r ? l : r, SoundBalanceOfLevels(l, r), &l2, &r2);
			if ((l > r ? l : r) != (l2 > r2 ? l2 : r2)) {
				worst = 100;
			}
		}
	}
	PASS(worst <= 5, "a balance read back is within 5 percent of the one set, at every volume (worst %d)", worst);
	END_SET("round trip")

	START_SET("amixer output")
	PASS(SoundParseChannelPercents(stereo, &l, &r) == 2 && l == 70 && r == 35, "a stereo control gives both channels");
	PASS(SoundParseChannelPercents(mono, &l, &r) == 1 && l == 55 && r == 55, "a mono control gives one level for both");
	PASS(SoundParseChannelPercents(combined, &l, &r) == 2 && l == 80 && r == 80, "the capture half of a control is passed over");
	PASS(SoundParseChannelPercents("Simple mixer control 'X',0\n", &l, &r) == 0, "a control without levels gives none");
	PASS(SoundParseChannelPercents(NULL, &l, &r) == 0, "no output gives none");
	END_SET("amixer output")

	[pool release];
	return 0;
}
