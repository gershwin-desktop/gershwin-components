/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

extern NSString *const AUErrorDomain;

typedef NS_ENUM(NSInteger, AUErrorCode) {
    AUErrorNotFound = 1,
    AUErrorNotUpdatable,
    AUErrorNoUpdateInformation,
    AUErrorUnsupportedUpdateInformation,
    AUErrorNetwork,
    AUErrorServer,
    AUErrorBadControlFile,
    AUErrorNotWritable,
    AUErrorNoSpace,
    AUErrorDownload,
    AUErrorSignature,
    AUErrorCanceled,
    AUErrorBadPath
};

/* An error as an alert shows it: what happened in the description, what it
   means and what can be done in the recovery suggestion. */
NSError *AUMakeError(AUErrorCode code, NSString *title, NSString *explanation);
