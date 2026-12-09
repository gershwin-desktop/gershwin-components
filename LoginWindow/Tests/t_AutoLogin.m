/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../LWAutoLogin.m"

static NSDictionary *user(BOOL noPassword)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:
        [NSNumber numberWithBool:noPassword], @"noPassword",
        [NSNumber numberWithInt:5000], @"uid", nil];
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];

    /* The Live ISO case: dscli init made one passwordless admin. */
    NSDictionary *live = [NSDictionary dictionaryWithObject:user(YES) forKey:@"admin"];
    PASS_EQUAL(LWRuleAutoLoginUser(live), @"admin", "sole passwordless admin logs in");
    PASS_EQUAL(LWRulePrefillUser(live), @"admin", "sole passwordless admin is prefilled");

    NSDictionary *withPassword = [NSDictionary dictionaryWithObject:user(NO) forKey:@"admin"];
    PASS(LWRuleAutoLoginUser(withPassword) == nil, "a password turns autologin off");
    PASS(LWRulePrefillUser(withPassword) == nil, "a password turns the prefill off");

    NSDictionary *noFlag = [NSDictionary dictionaryWithObject:[NSDictionary dictionary] forKey:@"admin"];
    PASS(LWRuleAutoLoginUser(noFlag) == nil, "missing noPassword means a password");

    NSDictionary *shared = [NSDictionary dictionaryWithObjectsAndKeys:
        user(YES), @"admin", user(NO), @"alice", nil];
    PASS(LWRuleAutoLoginUser(shared) == nil, "a second account turns autologin off");
    PASS_EQUAL(LWRulePrefillUser(shared), @"admin", "prefill does not care about other accounts");

    NSDictionary *other = [NSDictionary dictionaryWithObject:user(YES) forKey:@"bob"];
    PASS(LWRuleAutoLoginUser(other) == nil, "only an account named admin logs in");
    PASS(LWRuleAutoLoginUser(nil) == nil, "no Users.plist, no autologin");
    PASS(LWRulePrefillUser(nil) == nil, "no Users.plist, no prefill");

    PASS(LWFstabJoinsDirectory(@"srv:/Local\t/Network\tnfs\trw\t0\t0\n"), "nfs /Network line joins");
    PASS(LWFstabJoinsDirectory(@"/dev/sda1 / ext4 defaults 0 1\nsrv:/Local  /Network nfs rw 0 0"), "second line joins");
    PASS(!LWFstabJoinsDirectory(@"# srv:/Local /Network nfs rw 0 0\n"), "commented line does not join");
    PASS(!LWFstabJoinsDirectory(@"/dev/sda1 / ext4 defaults 0 1\n"), "plain fstab does not join");
    PASS(!LWFstabJoinsDirectory(@""), "empty fstab does not join");

    NSString *marker = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"t_AutoLogin.%d", getpid()]];
    PASS(!LWAutoLoginDoneThisBoot(marker, @"boot-a"), "no marker: not done this boot");
    PASS(LWRecordAutoLogin(marker, @"boot-a"), "marker written");
    PASS(LWAutoLoginDoneThisBoot(marker, @"boot-a"), "marker of this boot: done");
    PASS(!LWAutoLoginDoneThisBoot(marker, @"boot-b"), "marker of an earlier boot counts for nothing");
    [[NSFileManager defaultManager] removeFileAtPath:marker handler:nil];

    PASS([LWBootIdentity() length] > 0, "this system has a boot identity");
    PASS_EQUAL(LWBootIdentity(), LWBootIdentity(), "boot identity is stable");

    [arp release];
    return 0;
}
