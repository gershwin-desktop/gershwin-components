/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Loads ICC display profiles into the X server's video card gamma tables.
 * Shared with gershwin-apply-settings through libColorProfileBackend
 * (Libraries/ColorProfileBackend) so the profiles the user chose are loaded
 * again at login, because the gamma tables do not survive an X restart.
 *
 * The profile's calibration curves (its vcgt tag) are read with lcms2 and
 * set on the display's CRTC through XRandR; no other program is needed.  A
 * profile without calibration curves leaves the display uncalibrated, as
 * it describes a display that needs none. */
@interface ProfileApplier : NSObject

/* Loads the profile without recording it as active, for callers that only
 * restore what the pane recorded already. */
+ (BOOL)loadProfile:(NSString *)profilePath forOutput:(NSString *)displayName;

/* The red, green and blue gamma ramps a profile asks for, each an NSData of
 * `size` unsigned shorts, or nil when the file is no ICC profile. */
+ (NSArray *)calibrationRampsOfProfile:(NSString *)profilePath size:(NSUInteger)size;

/* Straight ramps, the gamma table of an uncalibrated display. */
+ (NSArray *)linearRampsOfSize:(NSUInteger)size;

/* Sets the ramps on the CRTC that drives the named output, resampled to
 * its gamma size. */
+ (BOOL)setRamps:(NSArray *)ramps onOutput:(NSString *)displayName;

- (BOOL)applyProfile:(NSString *)profilePath forDisplay:(NSString *)displayName;
- (BOOL)revertForDisplay:(NSString *)displayName;
- (NSString *)activeProfileForDisplay:(NSString *)displayName;

@end
