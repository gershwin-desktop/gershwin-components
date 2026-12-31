/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AUSignature.h"
#import "AUError.h"
#import "BWToolPath.h"

@implementation AUSignature
{
    AUSignatureState _state;
    NSString *_fingerprint;
}

@synthesize state = _state;
@synthesize fingerprint = _fingerprint;

+ (instancetype)signatureWithState:(AUSignatureState)state fingerprint:(NSString *)fingerprint
{
    AUSignature *signature = [[self alloc] init];
    signature->_state = state;
    signature->_fingerprint = [fingerprint copy];
    return signature;
}

+ (NSString *)gpgPath
{
    NSString *gpg = BWToolPath(@"gpg");
    return gpg != nil ? gpg : BWToolPath(@"gpg2");
}

+ (AUSignatureVerdict)verdictForOld:(AUSignature *)old new:(AUSignature *)updated
{
    if ([updated state] == AUSignatureInvalid) {
        return AUSignatureReject;
    }
    if ([old state] != AUSignatureValid) {
        return AUSignatureAccept;
    }
    if ([updated state] == AUSignatureAbsent) {
        return AUSignatureLost;
    }
    return [[old fingerprint] isEqualToString:[updated fingerprint]]
        ? AUSignatureAccept : AUSignatureKeyChanged;
}

static NSError *cannotCheck(NSString *why)
{
    return AUMakeError(AUErrorSignature,
                       NSLocalizedString(@"The signature could not be checked.", @""), why);
}

static NSString *runGPG(NSString *gpg, NSString *home, NSArray *arguments)
{
    NSTask *task = [[NSTask alloc] init];
    NSPipe *output = [NSPipe pipe];
    NSMutableArray *all = [NSMutableArray arrayWithObjects:@"--homedir", home, @"--batch",
                                                          @"--no-autostart", @"--status-fd", @"1",
                                                          nil];
    [all addObjectsFromArray:arguments];
    [task setLaunchPath:gpg];
    [task setArguments:all];
    [task setStandardOutput:output];
    [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    [task launch];
    NSData *data = [[output fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

+ (instancetype)signatureOfAppImage:(AUAppImage *)image
                             atPath:(NSString *)path
                             helper:(AUHelper *)helper
                              error:(NSError **)error
{
    if ([image signature] == nil) {
        return [self signatureWithState:AUSignatureAbsent fingerprint:nil];
    }
    NSString *gpg = [self gpgPath];
    if (gpg == nil) {
        if (error != NULL) {
            *error = cannotCheck(NSLocalizedString(
                @"This application is signed, but the program gpg is not installed. "
                @"Install gpg and try again.", @""));
        }
        return nil;
    }
    if ([image signingKey] == nil) {
        return [self signatureWithState:AUSignatureInvalid fingerprint:nil];
    }
    NSString *digest = [helper sha256OfFile:path zeroing:[image zeroedRanges] error:error];
    if (digest == nil) {
        return nil;
    }

    /* A keyring of its own: the key inside the file must not join the
       user's keys. */
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *home = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [@"AppImageUpdate-gpg-" stringByAppendingString:[[NSProcessInfo processInfo] globallyUniqueString]]];
    NSDictionary *private = @{ NSFilePosixPermissions: @0700 };
    if (![fm createDirectoryAtPath:home withIntermediateDirectories:NO
                        attributes:private error:NULL]) {
        if (error != NULL) {
            *error = cannotCheck(NSLocalizedString(@"No temporary folder could be made.", @""));
        }
        return nil;
    }
    NSString *keyFile = [home stringByAppendingPathComponent:@"key.asc"];
    NSString *signatureFile = [home stringByAppendingPathComponent:@"signature.asc"];
    NSString *dataFile = [home stringByAppendingPathComponent:@"digest"];
    [[image signingKey] writeToFile:keyFile atomically:NO];
    [[image signature] writeToFile:signatureFile atomically:NO];
    /* appimagetool signs the text of the digest. */
    [[digest dataUsingEncoding:NSASCIIStringEncoding] writeToFile:dataFile atomically:NO];

    runGPG(gpg, home, @[ @"--import", keyFile ]);
    NSString *status = runGPG(gpg, home, @[ @"--verify", signatureFile, dataFile ]);
    [fm removeItemAtPath:home error:NULL];

    for (NSString *line in [status componentsSeparatedByString:@"\n"]) {
        NSArray *parts = [line componentsSeparatedByString:@" "];
        if ([parts count] > 2 && [[parts objectAtIndex:1] isEqualToString:@"VALIDSIG"]) {
            return [self signatureWithState:AUSignatureValid
                                fingerprint:[parts objectAtIndex:2]];
        }
    }
    return [self signatureWithState:AUSignatureInvalid fingerprint:nil];
}

@end
