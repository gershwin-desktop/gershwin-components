/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Storage's window at a scale factor of 2.  Window frames are device
 * pixels there, so a minimum given in points would let the window
 * shrink to half its size, and a frame kept from a run at scale 1 is
 * read back at half its size in points.
 */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "STMainWindow.h"
#import "STAppearance.h"

static const CGFloat kScale = 2.0;

/* The window's content size in points for a frame in device pixels. */
static NSSize ContentPoints(NSWindow *window, NSRect frame)
{
    NSRect content = [window contentRectForFrameRect:frame];
    return content.size;
}

int main(void)
{
    @autoreleasepool {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        NSString *key = [@"NSWindow Frame " stringByAppendingString:STMainWindowAutosaveName];

        /* The scale factor comes from the defaults when the backend
         * starts, as -GSScaleFactor on the command line would give it. */
        NSMutableDictionary *arguments =
            [NSMutableDictionary dictionaryWithDictionary:[defaults volatileDomainForName:NSArgumentDomain]];
        [arguments setObject:[NSNumber numberWithDouble:kScale] forKey:@"GSScaleFactor"];
        [defaults removeVolatileDomainForName:NSArgumentDomain];
        [defaults setVolatileDomain:arguments forName:NSArgumentDomain];
        [defaults removeObjectForKey:key];
        [NSApplication sharedApplication];

        START_SET("the window at scale 2")
        NSWindow *window = STNewMainWindow();
        NSSize minimum = ContentPoints(window, NSMakeRect(0, 0, [window minSize].width, [window minSize].height));

        PASS(fabs([window userSpaceScaleFactor] - kScale) < 0.01, "the window is drawn at scale 2");
        PASS(minimum.width >= ST_WINDOW_MIN_WIDTH - 0.5 && minimum.height >= ST_WINDOW_MIN_HEIGHT - 0.5,
             "the minimum content size is %g x %g points, not less (it is %g x %g)", (double)ST_WINDOW_MIN_WIDTH,
             (double)ST_WINDOW_MIN_HEIGHT, (double)minimum.width, (double)minimum.height);
        PASS([window minSize].width >= ST_WINDOW_MIN_WIDTH * kScale,
             "the minimum frame given to the window manager is in device pixels");

        /* A frame kept by a run at scale 1, in that run's device pixels. */
        [window setFrameFromString:@"460 259 1000 660 0 0 1920 1178 "];
        NSSize restored = ContentPoints(window, [window frame]);
        NSRect visible = [[window screen] visibleFrame];
        if (NSWidth(visible) >= [window minSize].width && NSHeight(visible) >= [window minSize].height) {
            PASS(restored.width >= ST_WINDOW_MIN_WIDTH - 0.5 && restored.height >= ST_WINDOW_MIN_HEIGHT - 0.5,
                 "a frame kept at scale 1 comes back no smaller than the minimum (%g x %g points)",
                 (double)restored.width, (double)restored.height);
        } else {
            /* the minimum alone does not fit on a small test screen at
             * scale 2, so the screen decides the size there */
            PASS(restored.width > 0 && restored.height > 0, "a frame kept at scale 1 is read back");
        }
        [window close];
        END_SET("the window at scale 2")
    }
    return 0;
}
