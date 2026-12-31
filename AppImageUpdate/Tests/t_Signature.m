/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "AUSignature.h"
#import "TestELF.h"

static AUSignatureVerdict verdict(AUSignatureState a, NSString *f, AUSignatureState b, NSString *g)
{
    return [AUSignature verdictForOld:[AUSignature signatureWithState:a fingerprint:f]
                                  new:[AUSignature signatureWithState:b fingerprint:g]];
}

static void gpg(NSString *home, NSArray *arguments)
{
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:[AUSignature gpgPath]];
    [task setArguments:[@[ @"--homedir", home, @"--batch", @"--quiet", @"--pinentry-mode",
                           @"loopback", @"--passphrase", @"" ] arrayByAddingObjectsFromArray:arguments]];
    [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    [task launch];
    [task waitUntilExit];
}

int main(void)
{
    @autoreleasepool {
        START_SET("signature verdicts")
        PASS(verdict(AUSignatureAbsent, nil, AUSignatureAbsent, nil) == AUSignatureAccept, "never signed");
        PASS(verdict(AUSignatureAbsent, nil, AUSignatureValid, @"A") == AUSignatureAccept, "newly signed");
        PASS(verdict(AUSignatureValid, @"A", AUSignatureValid, @"A") == AUSignatureAccept, "same key");
        PASS(verdict(AUSignatureValid, @"A", AUSignatureValid, @"B") == AUSignatureKeyChanged, "other key");
        PASS(verdict(AUSignatureValid, @"A", AUSignatureAbsent, nil) == AUSignatureLost, "lost");
        PASS(verdict(AUSignatureAbsent, nil, AUSignatureInvalid, nil) == AUSignatureReject, "bad signature");
        PASS(verdict(AUSignatureValid, @"A", AUSignatureInvalid, nil) == AUSignatureReject, "bad now");
        END_SET("signature verdicts")

        START_SET("checking with gpg")
        NSString *helperPath = [[[NSFileManager defaultManager] currentDirectoryPath]
            stringByAppendingPathComponent:@"../Helper/obj/zsync2-update"];
        if ([AUSignature gpgPath] == nil
            || ![[NSFileManager defaultManager] isExecutableFileAtPath:helperPath]) {
            SKIP("needs gpg and the built helper")
        }
        AUHelper *helper = [[AUHelper alloc] initWithPath:helperPath];
        NSString *d = TestFolder();
        NSString *home = [d stringByAppendingPathComponent:@"home"];
        [[NSFileManager defaultManager] createDirectoryAtPath:home withIntermediateDirectories:NO
                                                   attributes:@{ NSFilePosixPermissions: @0700 }
                                                        error:NULL];
        NSString *keyFile = [d stringByAppendingPathComponent:@"key"];
        NSString *digestFile = [d stringByAppendingPathComponent:@"digest"];
        NSString *signatureFile = [d stringByAppendingPathComponent:@"sig"];
        NSString *path = [d stringByAppendingPathComponent:@"s.AppImage"];
        gpg(home, @[ @"--quick-gen-key", @"test@example.invalid", @"ed25519", @"sign" ]);
        gpg(home, @[ @"--armor", @"--output", keyFile, @"--export" ]);
        NSData *key = [NSData dataWithContentsOfFile:keyFile];

        NSArray *(^sections)(NSData *) = ^(NSData *signature) {
            NSMutableData *s = [NSMutableData dataWithData:signature];
            [s increaseLengthBy:1024 - [signature length]];
            NSMutableData *k = [NSMutableData dataWithData:key];
            [k increaseLengthBy:8192 - [key length]];
            return @[ @[ @".sha256_sig", s ], @[ @".sig_key", k ] ];
        };
        /* The digest covers the file with the two sections empty. */
        NSData *payload = [@"payload" dataUsingEncoding:NSASCIIStringEncoding];
        [TestAppImage(sections([NSData data]), payload) writeToFile:path atomically:NO];
        NSMutableData *empty = [NSMutableData dataWithData:TestAppImage(sections([NSData data]), payload)];
        /* The key section is there but the digest is made with it zeroed. */
        NSRange keyRange = NSMakeRange(64 + 1024, 8192);
        [empty resetBytesInRange:keyRange];
        [empty writeToFile:path atomically:NO];
        NSString *digest = [helper sha256OfFile:path zeroing:@[] error:NULL];
        [digest writeToFile:digestFile atomically:NO encoding:NSASCIIStringEncoding error:NULL];
        gpg(home, @[ @"--armor", @"--output", signatureFile, @"--detach-sign", digestFile ]);
        NSData *signature = [NSData dataWithContentsOfFile:signatureFile];

        [TestAppImage(sections(signature), payload) writeToFile:path atomically:NO];
        AUAppImage *image = [AUAppImage appImageAtPath:path];
        NSError *error = nil;
        AUSignature *checked = [AUSignature signatureOfAppImage:image atPath:path helper:helper
                                                          error:&error];
        PASS([checked state] == AUSignatureValid && [[checked fingerprint] length] >= 40,
             "a signed AppImage checks out");

        NSMutableData *tampered = [NSMutableData dataWithContentsOfFile:path];
        [tampered appendData:payload];
        [tampered writeToFile:path atomically:NO];
        checked = [AUSignature signatureOfAppImage:[AUAppImage appImageAtPath:path] atPath:path
                                            helper:helper error:&error];
        PASS([checked state] == AUSignatureInvalid, "a changed file does not");
        [[NSFileManager defaultManager] removeItemAtPath:d error:NULL];
        END_SET("checking with gpg")
    }
    return 0;
}
