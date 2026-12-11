/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "BluetoothCommand.h"

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];

    START_SET("decoding")
    {
        /* "Kopfhoerer" with an o-umlaut, cut after the first byte of the
           umlaut, as a column width in bytes cuts it. */
        const char cut[] = { 'K', 'o', 'p', 'f', 'h', (char)0xc3 };
        NSString *text = [BluetoothCommand stringFromData:[NSData dataWithBytes:cut length:sizeof(cut)]];
        PASS_EQUAL(text, @"Kopfh", "a character cut in two is dropped, the rest kept");
        const char whole[] = { 'h', (char)0xc3, (char)0xb6, 'r' };
        PASS_EQUAL([BluetoothCommand stringFromData:[NSData dataWithBytes:whole length:sizeof(whole)]],
                   @"hör", "valid UTF-8 is read as such");
        PASS_EQUAL([BluetoothCommand stringFromData:nil], @"", "no data is no text");
    }
    END_SET("decoding")

    START_SET("running")
    {
        BluetoothCommandResult *r = [BluetoothCommand run:@"/bin/sh"
                                                arguments:[NSArray arrayWithObjects:@"-c",
                                                           @"echo out; echo err >&2; exit 3", nil]
                                                  timeout:10.0];
        PASS([r launched] && ![r timedOut], "the tool ran to its end");
        PASS([r status] == 3 && ![r succeeded], "the exit status is kept");
        PASS_EQUAL([r outputString], @"out\n", "standard output is collected");
        PASS_EQUAL([r errorString], @"err\n", "standard error is collected apart");

        r = [BluetoothCommand run:@"/bin/sh"
                        arguments:[NSArray arrayWithObjects:@"-c", @"printf %s \"$LC_ALL\"", nil]
                          timeout:10.0];
        PASS([r succeeded] && [[r outputString] isEqualToString:@"C"], "tools run in the C locale");

        r = [BluetoothCommand run:@"/bin/sh"
                        arguments:[NSArray arrayWithObjects:@"-c",
                                   @"head -c 200000 /dev/zero | tr '\\0' x", nil]
                          timeout:10.0];
        PASS([r succeeded] && [[r output] length] == 200000, "output larger than a pipe is read whole");

        NSDate *start = [NSDate date];
        r = [BluetoothCommand run:@"/bin/sh"
                        arguments:[NSArray arrayWithObjects:@"-c", @"exec sleep 30", nil]
                          timeout:1.0];
        PASS([r timedOut] && ![r succeeded], "a tool that hangs is stopped");
        PASS([[NSDate date] timeIntervalSinceDate:start] < 10.0, "and the caller is not held up");

        r = [BluetoothCommand run:@"/nonexistent/tool" arguments:nil timeout:1.0];
        PASS(![r launched] && ![r succeeded], "a missing tool is reported, not thrown");

        PASS_EQUAL([BluetoothCommand pathForTool:@"sh"] != nil ? @"found" : @"missing", @"found",
                   "a tool is found in the usual directories");
        PASS([BluetoothCommand pathForTool:@"no-such-bluetooth-tool"] == nil, "a missing tool is not found");
    }
    END_SET("running")

    [arp release];
    return 0;
}
