/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* syslog -F raw prints one "[Key Value]" field list per ASL message; the
   level, time, sender and pid must come from the fields, not be guessed. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "LogSource.h"

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    ASLLogSource *source = [[ASLLogSource alloc] initWithName:@"ASL"];

    START_SET("raw line")
    LogEntry *e = [source parseRawLine:@"[ASLMessageID 129659] [Time 1797185984] [TimeNanoSec 500000000] [Level 3] [PID 28756] [UID 4294967294] [Host NextBSD] [Sender ipconfigd] [Facility daemon] [Message DHCP lease on wlan0 lost]"];
    PASS(e != nil, "a raw line parses");
    PASS_EQUAL([e process], @"ipconfigd", "the process is the sender");
    PASS([e pid] == 28756, "the pid is read");
    PASS([e priority] == LogPriorityError, "the ASL level is the priority");
    PASS_EQUAL([e facility], @"daemon", "the facility is read");
    PASS_EQUAL([e message], @"DHCP lease on wlan0 lost", "the message keeps its spaces");
    PASS([[e timestamp] timeIntervalSince1970] == 1797185984.5, "the time includes the nanoseconds");
    PASS_EQUAL([e sourceName], [ASLLogSource storePath], "the entry belongs to the ASL store");
    END_SET("raw line")

    START_SET("escaped brackets")
    LogEntry *e = [source parseRawLine:@"[Time 1] [Level 5] [Sender kernel] [Message a \\[b\\] c\\\\d]"];
    PASS_EQUAL([e message], @"a [b] c\\d", "escaped brackets and backslashes are decoded");
    END_SET("escaped brackets")

    START_SET("not a message")
    PASS([source parseRawLine:@"NOTE:  Most system logs have moved to a new logging system."] == nil,
         "the banner syslog prints first is skipped");
    PASS([source parseRawLine:@""] == nil, "an empty line is skipped");
    PASS([source parseRawLine:@"[Time 1] [Sender x] [Message trunc"] == nil,
         "a truncated message field is skipped");
    END_SET("not a message")

    START_SET("log file names")
    PASS(LogSourceIsLogFileName(@"wland.stderr"), "launchd daemon stderr files are log files");
    PASS(LogSourceIsLogFileName(@"Xorg.0.log"), ".log files are log files");
    PASS(!LogSourceIsLogFileName(@"utx.lastlogin"), "other files are not");
    END_SET("log file names")

    [source release];
    [arp drain];
    return 0;
}
