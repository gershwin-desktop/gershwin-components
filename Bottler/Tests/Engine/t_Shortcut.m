/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "ObjectTesting.h"
#import "BTShortcut.h"
#import "BTTestShortcut.h"

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *program = @"C:\\Program Files\\B\u00fccher \u65e5\\book.exe";
    NSData *data = makeShortcut(program, @"C:\\Data", @"-a \"x y\"", @"C:\\icons.dll", -7, YES);
    BTShortcut *shortcut = [BTShortcut shortcutWithData:data];
    PASS_EQUAL([shortcut target], program, "target with letters of any language");
    PASS([[shortcut workingFolder] isEqual:@"C:\\Data"] && [[shortcut arguments] isEqual:@"-a \"x y\""],
         "folder and arguments");
    PASS([[shortcut iconPath] isEqual:@"C:\\icons.dll"] && [shortcut iconIndex] == -7, "icon by resource number");
    shortcut = [BTShortcut shortcutWithData:makeShortcut(@"C:\\caf\u00e9.exe", nil, nil, nil, 0, NO)];
    PASS_EQUAL([shortcut target], @"C:\\caf\u00e9.exe", "a target in the old form");
    PASS([shortcut arguments] == nil && [shortcut workingFolder] == nil && [shortcut iconPath] == nil,
         "what is not there is nil");
    shortcut = [BTShortcut shortcutWithData:makeShortcut(nil, nil, @"\0", nil, 0, YES)];
    PASS(shortcut != nil && [shortcut target] == nil && [shortcut arguments] == nil, "a shortcut to no file");
    PASS([BTShortcut shortcutWithData:[@"[InternetShortcut] URL=http://example.org and more text after it, enough"
        @" to be as long as a header of a shortcut" dataUsingEncoding:NSASCIIStringEncoding]] == nil, "another file");

    for (NSUInteger length = 0; length < [data length]; length++) {
        NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init];
        [BTShortcut shortcutWithData:[data subdataWithRange:NSMakeRange(0, length)]];
        [inner release];
    }
    srandom(1);
    for (int i = 0; i < 20000; i++) {
        NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init];
        NSMutableData *noisy = [NSMutableData dataWithData:data];
        for (int n = 0; n < 3; n++) {
            ((uint8_t *)[noisy mutableBytes])[20 + (NSUInteger)random() % ([noisy length] - 20)] = (uint8_t)random();
        }
        [BTShortcut shortcutWithData:noisy];
        [inner release];
    }
    PASS(YES, "short and damaged files do no harm");

    PASS_EQUAL([BTShortcut argumentsInText:@"--started \"C:\\My Files\\\" plain  a\\b"],
               (@[@"--started", @"C:\\My Files\" plain  a\\b"]), "a backslash protects the quotation mark");
    PASS_EQUAL([BTShortcut argumentsInText:@"\"C:\\My Files\\\\\" x \"\""], (@[@"C:\\My Files\\", @"x", @""]),
               "two before it stand for one");
    PASS_EQUAL([BTShortcut argumentsInText:nil], @[], "no arguments");
    [pool release];
    return 0;
}
