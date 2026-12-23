/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "BTFontRules.h"

static NSString *text(NSArray *rules)
{
    NSError *error = nil;
    NSString *result = [BTFontRules registryTextWithRules:rules error:&error];
    return (result == nil) == ([[error localizedDescription] length] > 0) ? result : @"no error given";
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSString *reason = @"For the test";
    PASS_EQUAL(text(@[@{ @"Fonts": @[@"One Sans", @"Two"], @"InsteadOf": @[@"Arial", @"Arial UI"], @"Reason": reason }]),
        @"\n[Software\\\\Wine\\\\Fonts\\\\Replacements]\n"
        @"\"Arial\"=str(7):\"One Sans\\0Two\\0\"\n\"Arial UI\"=str(7):\"One Sans\\0Two\\0\"\n", "two names, two fonts");
    NSDictionary *good = @{ @"Fonts": @[@"One Sans"], @"InsteadOf": @[@"Arial"], @"Reason": reason };
    PASS(text(@[good, good]) == nil, "a font replaced twice");
    PASS(text(@[]) == nil && text(nil) == nil, "no rules");
    PASS(text(@[@{ @"Fonts": @[@"One"], @"InsteadOf": @[@"Arial"] }]) == nil, "without a reason");
    PASS(text(@[@{ @"Fonts": @"One", @"InsteadOf": @[@"Arial"], @"Reason": reason }]) == nil, "no list");
    PASS(text(@[@{ @"Fonts": @[@"A\"B"], @"InsteadOf": @[@"Arial"], @"Reason": reason }]) == nil, "a quote in a name");
    NSArray *shipped = [NSArray arrayWithContentsOfFile:@"../../Resources/Fonts.plist"];
    PASS([text(shipped) rangeOfString:@"\"Courier New\"=str(7):\"Source Code Pro\\0Nimbus Mono PS\\0\""].length > 0, "the rules shipped");
    [pool release];
    return 0;
}
