/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The file panel client (core/panelclient.m) against the stand-in server
 * (tests/mock-filepanel-server.m): what a module fills in reaches the server under the keys
 * of core/filepanel.h, the answer comes back, a cancel gets through, and
 * without a server the module learns so within the wait it gave. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include <stdatomic.h>
#include <time.h>
#include "panelclient.h"
#import "filepanel.h"

/* The stand-in for Workspace, in a process of its own as the real one is. */
static NSTask *StartServer(NSString *name, NSString *record, NSString *delay)
{
  NSString *path = [[[[NSFileManager defaultManager] currentDirectoryPath]
    stringByAppendingPathComponent:@"../../obj/mock-filepanel-server"] stringByStandardizingPath];
  NSMutableDictionary *env = [[[[NSProcessInfo processInfo] environment] mutableCopy] autorelease];
  NSTask *task = [[NSTask new] autorelease];
  env[@"GAD_FILEPANEL_SERVER_NAME"] = name;
  env[@"MOCK_PANEL_PATHS"] = @"/tmp/report.txt:relative";
  env[@"MOCK_PANEL_FILTER"] = @"1";
  env[@"MOCK_PANEL_DELAY"] = delay;
  env[@"MOCK_PANEL_RECORD"] = record;
  [task setLaunchPath:path];
  [task setEnvironment:env];
  [task setStandardOutput:[NSFileHandle fileHandleWithNullDevice]];
  [task launch];
  [NSThread sleepForTimeInterval:1.0];
  return task;
}

static atomic_int gDone;
static GadPanelReply *gReply;

/* Stands in for g_idle_add: an idle main loop runs the call at once. */
static unsigned run_now(int (*fn)(void *), void *data)
{
  fn(data);
  return 1;
}

static void got_reply(GadPanelReply *reply, void *ctx)
{
  (void)ctx;
  gReply = reply;
  atomic_store(&gDone, 1);
}

static BOOL WaitForReply(double seconds)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
  while (!atomic_load(&gDone) && [end timeIntervalSinceNow] > 0)
    {
      usleep(10000);
    }
  return atomic_load(&gDone) != 0;
}

static double Now(void)
{
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return (double)t.tv_sec + t.tv_nsec / 1e9;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  char *patterns[] = { "*.txt", "*.text" };
  GadPanelFilter filters[] = { { "Text", patterns, 2 }, { "All", patterns, 0 } };
  GadPanelRequest r;
  char requestID[32] = "";
  int started;
  NSString *name = [NSString stringWithFormat:@"io.github.gershwin-desktop.FilePanelServer.Test%d",
                             (int)getpid()];
  setenv("GAD_FILEPANEL_SERVER_NAME", [name UTF8String], 1);
  gad_panel_init(run_now);

  memset(&r, 0, sizeof r);
  r.mode = GAD_PANEL_SAVE;
  r.title = "Save It";
  r.prompt = "Export";
  r.filters = filters;
  r.nfilters = 2;
  r.current_filter = 1;
  r.folder = "/tmp";
  r.name = "report.txt";
  r.parent_window = 0x200007;

  START_SET("no server")
  double start = Now();
  started = gad_panel_run(&r, 200, requestID, got_reply, NULL);
  PASS(!started, "without a server the module shows the toolkit's dialog");
  PASS(Now() - start < 1.0, "and learns so within about the wait it gave");
  END_SET("no server")

  NSString *record = [NSTemporaryDirectory()
    stringByAppendingPathComponent:[NSString stringWithFormat:@"t_FilePanel-%d.plist", (int)getpid()]];
  NSString *cancelRecord = [record stringByAppendingString:@".cancel"];
  NSTask *server = StartServer(name, record, @"0.2");

  START_SET("a panel")
  started = gad_panel_run(&r, 2000, requestID, got_reply, NULL);
  PASS(started, "the server answers");
  PASS(WaitForReply(5), "the answer comes back");
  NSDictionary *q = [NSDictionary dictionaryWithContentsOfFile:record];
  PASS_EQUAL(q[@"Mode"], @"Save", "the mode");
  PASS_EQUAL(q[@"RequestID"], [NSString stringWithUTF8String:requestID], "the request id");
  PASS_EQUAL(q[@"Title"], @"Save It", "the title");
  PASS_EQUAL(q[@"Prompt"], @"Export", "the accept label");
  PASS_EQUAL(q[@"Folder"], @"/tmp", "the folder");
  PASS_EQUAL(q[@"Name"], @"report.txt", "the name");
  PASS_EQUAL(q[@"ConfirmOverwrite"], @NO, "overwriting confirmed by the program");
  PASS_EQUAL(q[@"AllowsMultiple"], @NO, "one item");
  PASS_EQUAL(q[@"ParentWindow"], @0x200007, "the parent window");
  PASS_EQUAL(q[@"CurrentFilter"], @1, "the current filter");
  PASS_EQUAL(q[@"PID"], @((int)getpid()), "the process");
  PASS_EQUAL(q[@"Filters"], (@[ @{ @"Name" : @"Text", @"Patterns" : @[ @"*.txt", @"*.text" ] },
                                @{ @"Name" : @"All", @"Patterns" : @[] } ]),
             "the filters");
  PASS(q[@"File"] == nil, "no file to preselect");
  PASS(gReply && gReply->ok && gReply->npaths == 1 && strcmp(gReply->paths[0], "/tmp/report.txt") == 0,
       "the absolute paths chosen, and only those");
  PASS(gReply && gReply->current_filter == 1, "the filter chosen");
  gad_panel_reply_free(gReply);
  gReply = NULL;
  END_SET("a panel")

  START_SET("cancel")
  atomic_store(&gDone, 0);
  [server terminate];
  [server waitUntilExit];
  server = StartServer(name, record, @"30");
  r.mode = GAD_PANEL_OPEN;
  r.allows_multiple = 1;
  started = gad_panel_run(&r, 2000, requestID, got_reply, NULL);
  PASS(started, "the server answers");
  [NSThread sleepForTimeInterval:0.3];
  gad_panel_cancel(requestID);
  PASS(WaitForReply(5), "a cancelled panel answers at once");
  NSDictionary *q2 = [NSDictionary dictionaryWithContentsOfFile:record];
  PASS_EQUAL(q2[@"AllowsMultiple"], @YES, "more than one item");
  PASS_EQUAL([NSString stringWithContentsOfFile:cancelRecord encoding:NSUTF8StringEncoding error:NULL],
             [NSString stringWithUTF8String:requestID], "the server learns which");
  PASS(gReply && !gReply->ok && gReply->npaths == 0, "a cancelled panel chose nothing");
  gad_panel_reply_free(gReply);
  END_SET("cancel")

  [server terminate];
  [server waitUntilExit];
  [[NSFileManager defaultManager] removeItemAtPath:record error:NULL];
  [[NSFileManager defaultManager] removeItemAtPath:cancelRecord error:NULL];

  [pool release];
  return 0;
}
