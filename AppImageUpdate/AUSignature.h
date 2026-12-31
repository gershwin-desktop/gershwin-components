/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "AUAppImage.h"
#import "AUHelper.h"

typedef NS_ENUM(NSInteger, AUSignatureState) {
    AUSignatureAbsent,
    AUSignatureValid,
    AUSignatureInvalid
};

/* What to do with a new file, given both signatures. */
typedef NS_ENUM(NSInteger, AUSignatureVerdict) {
    AUSignatureAccept,
    /* The old one was signed and the new one is not. */
    AUSignatureLost,
    /* Signed with another key than the old one. */
    AUSignatureKeyChanged,
    /* The new signature does not match: never keep it. */
    AUSignatureReject
};

@interface AUSignature : NSObject

@property (nonatomic, readonly) AUSignatureState state;
/* The fingerprint of the signing key, when the signature is valid. */
@property (nonatomic, readonly) NSString *fingerprint;

+ (instancetype)signatureWithState:(AUSignatureState)state fingerprint:(NSString *)fingerprint;

/* The path of gpg, nil when it is not installed. */
+ (NSString *)gpgPath;

/* The state of the signature of an AppImage, checked with gpg against the key
   inside it. nil with an error when it cannot be checked. */
+ (instancetype)signatureOfAppImage:(AUAppImage *)image
                             atPath:(NSString *)path
                             helper:(AUHelper *)helper
                              error:(NSError **)error;

+ (AUSignatureVerdict)verdictForOld:(AUSignature *)old new:(AUSignature *)updated;

@end
