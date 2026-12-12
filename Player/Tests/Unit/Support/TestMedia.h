/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Writes a silent 8 kHz mono WAV of the given length to a unique temporary
 * path and returns that path.  The caller removes it. */
NSString *TestMediaWriteSilentWAV(NSString *tag, NSTimeInterval seconds);

/* Like TestMediaWriteSilentWAV, with the given tags in a RIFF INFO chunk
 * (keys: INAM title, IART artist, IPRD album, IGNR genre). */
NSString *TestMediaWriteTaggedWAV(NSString *tag, NSTimeInterval seconds,
                                  NSDictionary *info);

/* Writes a YUV4MPEG video of the given size, frame count and rate (gray
 * frames, no sound) to a unique temporary path and returns that path:
 * FFmpeg reads it without an encoder.  The caller removes it. */
NSString *TestMediaWriteY4M(NSString *tag, int width, int height,
                            int frames, int rate);

/* An http:// address on the loopback interface that takes the connection
 * and never answers, as a station that is slow to respond: unlike a
 * distant address, it neither fails early on a machine without a route
 * nor depends on the network at all.  The listener stays open until the
 * process ends. */
NSString *TestMediaSilentServerURL(void);

/* Runs the current run loop until the condition holds or the timeout
 * passes, and returns whether it holds: for waiting on something that
 * happens soon, but later on a busy machine. */
BOOL TestMediaWaitFor(NSTimeInterval timeout, BOOL (^condition)(void));
