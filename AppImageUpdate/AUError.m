/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AUError.h"

NSString *const AUErrorDomain = @"io.github.gershwin-desktop.AppImageUpdate";

NSError *AUMakeError(AUErrorCode code, NSString *title, NSString *explanation)
{
    NSDictionary *info = @{
        NSLocalizedDescriptionKey: title,
        NSLocalizedRecoverySuggestionErrorKey: explanation
    };
    return [NSError errorWithDomain:AUErrorDomain code:code userInfo:info];
}
