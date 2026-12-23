/* t_TestedPrograms.m - the settings of single programs, also those shipped.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "BTTestFolder.h"
#import "Testing.h"
#import "BTTestedPrograms.h"

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSString *root = newTestFolder();
    NSString *(^put)(NSString *) = ^NSString *(NSString *text) {
        putFile(root, @"list.plist", text);
        return [root stringByAppendingPathComponent:@"list.plist"];
    };
    NSString *tested = @"Reason = r; ProgramVersion = \"1\"; WineVersion = \"2\"; Date = \"2026-12-23\";";
    NSError *error = nil;

    BTTestedPrograms *programs = [[BTTestedPrograms alloc] initWithPath:put([NSString stringWithFormat:
        @"{ \"Some.Pad\" = { %@ Environment = { A = \"b\"; }; }; }", tested]) error:&error];
    PASS_EQUAL([programs environmentForIdentifier:@"Some.Pad"], @{ @"A": @"b" }, "the setting of a program");
    PASS([programs environmentForIdentifier:@"Other.Pad"] == nil && [programs environmentForIdentifier:nil] == nil,
         "most have none");
    PASS([[programs partsForIdentifier:@"Some.Pad"] count] == 0, "or no part");
    [programs release];

    programs = [[BTTestedPrograms alloc] initWithPath:put([NSString stringWithFormat:
        @"{ \"Some.Pad\" = { %@ HiddenLibraries = (speech); }; }", tested]) error:&error];
    PASS_EQUAL([programs hiddenLibrariesForIdentifier:@"Some.Pad"], @[@"speech"], "a library to hide");
    [programs release];

    programs = [[BTTestedPrograms alloc] initWithPath:put([NSString stringWithFormat:
        @"{ \"Some.Pad\" = { %@ Parts = ({ Entry = net; Title = \"The Net\"; Megabytes = 889; }); }; }", tested]) error:&error];
    BTPartMatch *part = [[programs partsForIdentifier:@"Some.Pad"] lastObject];
    PASS([[part partIdentifier] isEqual:@"winetricks:net"] && [[part titleWithSize] isEqual:@"The Net (889 MB)"]
         && [programs environmentForIdentifier:@"Some.Pad"] == nil, "a part with its size");
    [programs release];

    programs = [[BTTestedPrograms alloc] initWithPath:put([NSString stringWithFormat:
        @"{ \"Some.Pad\" = { %@ Fails = YES; }; \"Other.Pad\" = { %@ HiddenLibraries = (speech); }; }", tested, tested])
        error:&error];
    PASS_EQUAL([programs failedIdentifiers], @[@"Some.Pad"], "a program that does not work");
    [programs release];

    NSArray *damaged = @[@"{ \"Some.Pad\" = ", @"{ \"Some.Pad\" = \"text\"; }",
        @"{ \"Some.Pad\" = { Environment = { A = \"b\"; }; }; }",
        [NSString stringWithFormat:@"{ \"Some.Pad\" = { %@ }; }", tested],
        [NSString stringWithFormat:@"{ \"Some.Pad\" = { %@ Fails = perhaps; }; }", tested],
        @"{ \"Some.Pad\" = { ProgramVersion = 1; WineVersion = 2; Date = 3; Environment = { A = b; }; }; }",
        [NSString stringWithFormat:@"{ \"Some.Pad\" = { %@ Environment = { A = (b); }; }; }", tested],
        [NSString stringWithFormat:@"{ \"Some.Pad\" = { %@ HiddenLibraries = speech; }; }", tested],
        [NSString stringWithFormat:@"{ \"Some.Pad\" = { %@ HiddenLibraries = ((speech)); }; }", tested],
        [NSString stringWithFormat:@"{ \"Some.Pad\" = { %@ Parts = ({ Entry = net; }); }; }", tested]];
    for (NSString *text in damaged) {
        error = nil;
        PASS([[BTTestedPrograms alloc] initWithPath:put(text) error:&error] == nil
             && [[error localizedDescription] rangeOfString:@"list.plist"].length > 0, "damaged or without its test");
    }
    PASS([[BTTestedPrograms alloc] initWithPath:[root stringByAppendingPathComponent:@"none"] error:NULL] == nil, "missing");

    NSString *shipped = [[[[NSString stringWithUTF8String:__FILE__] stringByDeletingLastPathComponent]
        stringByAppendingPathComponent:@"../../Resources/TestedPrograms.plist"] stringByStandardizingPath];
    programs = [[BTTestedPrograms alloc] initWithPath:shipped error:&error];
    PASS(programs != nil, "the file that is shipped says how each entry was tested");
    [programs release];

    [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
    [pool release];
    return 0;
}
