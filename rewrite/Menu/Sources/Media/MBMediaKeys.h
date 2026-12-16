/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Posted on the main thread after a key changed the output volume or mute
   state, and after one changed the brightness, so status items redraw
   there (Q362); the old Menu's names, which its extras observe. */
extern NSString *const MBMediaVolumeChangedNotification;
extern NSString *const MBMediaBrightnessChangedNotification;

/* The keysyms the media keys are grabbed by (NSNumbers): sound,
   microphone, brightness and the transport keys everywhere, the radio
   keys only where radios is YES (the BSDs: Linux's kernel switches the
   radios on these keys itself, Q341). */
NSArray *MBMediaKeysyms(BOOL radios);

/* The transport command (MPRIS's method name) of a keysym, nil for a key
   that is no transport key.  Play is the play/pause button most keyboards
   have. */
NSString *MBMediaTransportCommand(unsigned long keysym);

/* The output volume after a step of steps sixteenths from volume, on the
   grid of sixteenths, so up and down stay symmetric although the mixer
   hands back a little less or more than it was given (Q338). */
float MBMediaSteppedVolume(float volume, int steps);

/* The brightness after steps sixteenths of maximum from current; never
   below 1 % (at least 1): a dark panel looks like a dead screen (Q340). */
int MBMediaSteppedBrightness(int current, int maximum, int steps);

/* The media keys (Module "Media"): sound, microphone, brightness and
 * radios are done by their backends one at a time on a queue of their own,
 * never on the main thread (the sound backend runs mixer tools and none of
 * them is thread safe, Q338), created there first, since probing the
 * sound devices is slow (Q339); a key pressed before that waits for it.
 * The transport keys go to transport on the main thread. */
@interface MBMediaKeys : NSObject

/* The backends of this system: SoundBackendCreateDefault,
   BacklightBackendCreateDefault and, on the BSDs, the network backend. */
- (instancetype)init;

/* For the tests: the factories run on the queue; each may return nil (no
   such device, or no right to change it, Q343). */
- (instancetype)initWithSound:(id (^)(void))sound backlight:(id (^)(void))backlight
                       radios:(id (^)(void))radios;

/* Gets the transport commands, on the main thread. */
@property (nonatomic, copy) void (^transport)(NSString *command);

/* The keysyms to grab on this system. */
@property (nonatomic, readonly) NSArray *keysyms;

/* A media key was pressed; on the main thread. */
- (void)pressKeysym:(unsigned long)keysym;

/* For the tests: waits until the queue has run what it was given. */
- (void)waitUntilDone;

@end
