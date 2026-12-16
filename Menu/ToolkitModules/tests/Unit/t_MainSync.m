/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* gad_main_call, which runs a function on the toolkit's main loop for the
   thread that talks to Menu: the function works on a copy of the caller's
   argument, a call the loop reaches only after the caller gave up is not
   run, and a late result is handed to destroy. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../../core/mainsync.c"

typedef struct
{
  unsigned long xid;
  int refresh;
} Request;

static int gCalls;
static int gDestroyed;
static const void *gSeenArg;
static Request gSeenCopy;

static int (*gHeldFn)(void *);
static void *gHeldData;
static int gRunAtOnce;

/* Stands in for g_idle_add: runs the call at once (an idle main loop), or
   keeps it for later (a busy one). */
static unsigned fake_idle_add(int (*fn)(void *), void *data)
{
  if (gRunAtOnce)
    {
      fn(data);
    }
  else
    {
      gHeldFn = fn;
      gHeldData = data;
    }
  return 1;
}

static void *record_call(void *arg)
{
  gCalls++;
  gSeenArg = arg;
  gSeenCopy = *(const Request *)arg;
  return strdup("a menu tree for the window");
}

static void destroy_result(void *result)
{
  gDestroyed++;
  free(result);
}

/* Calls from a stack frame that is gone once it returns, as the module's
   poller thread does. */
static void *call_from_short_lived_frame(unsigned long xid, int timeout_ms, const void **where)
{
  Request request = { xid, 1 };
  *where = &request;
  return gad_main_call(record_call, &request, sizeof request, destroy_result, timeout_ms);
}

/* Writes over the stack where the caller's request was. */
static unsigned long scribble_stack(void)
{
  volatile unsigned long noise[64];
  unsigned long sum = 0;
  for (int i = 0; i < 64; i++)
    {
      noise[i] = 0xdeadbeefUL + (unsigned long)i;
      sum += noise[i];
    }
  return sum;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  gad_main_call_init(fake_idle_add);

  START_SET("an idle main loop")
    gRunAtOnce = 1;
    gCalls = gDestroyed = 0;
    const void *callerArg = NULL;
    char *result = call_from_short_lived_frame(0x2a00007, 250, &callerArg);
    PASS(result != NULL
         && [[NSString stringWithUTF8String: result] isEqualToString: @"a menu tree for the window"],
         "the result comes back to the caller");
    PASS(gCalls == 1, "the function runs once");
    PASS(gSeenArg != callerArg, "it works on a copy, not on the caller's memory");
    PASS(gSeenCopy.xid == 0x2a00007 && gSeenCopy.refresh == 1, "the copy holds the caller's values");
    PASS(gDestroyed == 0, "a result the caller got is not destroyed");
    free(result);
  END_SET("an idle main loop")

  START_SET("a main loop busy past the timeout")
    gRunAtOnce = 0;
    gCalls = gDestroyed = 0;
    gHeldFn = NULL;
    const void *callerArg = NULL;
    void *result = call_from_short_lived_frame(0x31, 20, &callerArg);
    PASS(result == NULL, "the caller gives up after the timeout");
    PASS(gHeldFn != NULL, "the call is still queued on the loop");
    PASS(scribble_stack() != 0, "the caller's stack frame is reused");
    gHeldFn(gHeldData);
    PASS(gCalls == 0, "the loop does not run a call nobody waits for");
    PASS(gDestroyed == 0, "and so has no result to destroy");
  END_SET("a main loop busy past the timeout")

  [pool release];
  return 0;
}
