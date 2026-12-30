/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The image's contents are only known after the download, so the file name is
 * what can be checked beforehand.  nil when the name does not say. */
NSString *CLMArchitectureOfImageName(NSString *name);

/* One spelling per processor: Linux, the BSDs and image names differ. */
NSString *CLMNormalizedArchitecture(NSString *machine);

NSString *CLMMachineArchitecture(void);
