/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A query made in the New System Log Query panel finds what was typed as
   plain text, keeps to the chosen priority and survives being saved in the
   defaults and read back. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "LogQuery.h"

static LogEntry *Entry(NSString *process, NSString *message, LogPriority priority)
{
  return [[[LogEntry alloc] initWithTimestamp: [NSDate date] process: process message: message
                                     priority: priority] autorelease];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("built from the panel")
  LogQuery *q = [LogQuery queryNamed: @"Disk" processContains: @" udisks " messageContains: @""
                       worstPriority: -1];
  PASS([q matchesLogEntry: Entry(@"udisksd", @"mounted", LogPriorityInfo)],
       "a process containing the text matches");
  PASS([q matchesLogEntry: Entry(@"UDisks2", @"mounted", LogPriorityDebug)],
       "the process is matched in any case");
  PASS(![q matchesLogEntry: Entry(@"sshd", @"udisks", LogPriorityInfo)],
       "another process does not match");
  PASS([q priorityLevels] == nil, "every priority is shown when none was chosen");

  q = [LogQuery queryNamed: @"Odd" processContains: @"" messageContains: @"a.b (x)*"
             worstPriority: -1];
  PASS([q matchesLogEntry: Entry(@"app", @"failed at a.b (x)* again", LogPriorityInfo)],
       "typed text is looked for as it is");
  PASS(![q matchesLogEntry: Entry(@"app", @"failed at aXb x again", LogPriorityInfo)],
       "typed text is not read as a pattern");

  q = [LogQuery queryNamed: @"Warn" processContains: nil messageContains: nil
             worstPriority: LogPriorityWarning];
  PASS([q matchesLogEntry: Entry(@"app", @"x", LogPriorityError)], "a worse priority matches");
  PASS([q matchesLogEntry: Entry(@"app", @"x", LogPriorityWarning)], "the chosen priority matches");
  PASS(![q matchesLogEntry: Entry(@"app", @"x", LogPriorityNotice)], "a milder priority does not");
  END_SET("built from the panel")

  START_SET("kept in the defaults")
  LogQuery *mine = [LogQuery queryNamed: @"Mine" processContains: @"cron" messageContains: @"(root)"
                          worstPriority: LogPriorityError];
  NSDictionary *plist = [mine propertyList];
  NSData *data = [NSPropertyListSerialization dataWithPropertyList: plist
      format: NSPropertyListXMLFormat_v1_0 options: 0 error: NULL];
  PASS(data != nil, "the saved form can be written as a property list");
  id read = [NSPropertyListSerialization propertyListWithData: data
      options: NSPropertyListImmutable format: NULL error: NULL];
  LogQuery *back = [[[LogQuery alloc] initWithPropertyList: read] autorelease];
  PASS_EQUAL([back name], @"Mine", "the name comes back");
  PASS([back matchesLogEntry: Entry(@"CRON", @"(root) CMD", LogPriorityCritical)],
       "the query read back finds what it found before");
  PASS(![back matchesLogEntry: Entry(@"CRON", @"(root) CMD", LogPriorityInfo)],
       "and keeps its priority");
  PASS([[LogQuery alloc] initWithPropertyList: [NSDictionary dictionary]] == nil,
       "a list without a name is no query");
  PASS([[LogQuery alloc] initWithPropertyList: (NSDictionary *)@"junk"] == nil,
       "something that is no list is no query");
  [mine setUserDefined: YES];
  PASS([[[mine copy] autorelease] isUserDefined], "a copy is still the user's");
  END_SET("kept in the defaults")

  [pool release];
  return 0;
}
