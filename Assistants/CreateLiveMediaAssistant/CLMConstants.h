/*
 * Copyright (c) 2026 Gershwin
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/* Releases API URLs of the image sources, in pop-up order */
FOUNDATION_EXPORT NSArray<NSString *> *CLMAvailableRepositories(void);
/* The names shown for those sources, at the same indexes */
FOUNDATION_EXPORT NSArray<NSString *> *CLMAvailableRepositoryNames(void);

NS_ASSUME_NONNULL_END
