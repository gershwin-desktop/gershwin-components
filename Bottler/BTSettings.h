/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/** What the person can choose in the preferences; both are on until switched off. */
@interface BTSettings : NSObject

/** Only on Linux has the computer the libraries Wine needs without layers. */
+ (BOOL)canTurnLayersOff;
/** New applications are made in layers that share one Windows. */
+ (BOOL)usesLayers;
+ (void)setUsesLayers:(BOOL)usesLayers;
/** What the layers share is installed for all users of the computer. */
+ (BOOL)installsForAllUsers;
+ (void)setInstallsForAllUsers:(BOOL)installsForAllUsers;

@end
