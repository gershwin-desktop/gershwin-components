/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Client of the file panel service.  No class of its own: a process can carry
 * more than one toolkit module (a Qt program whose theme runs GTK loads the GTK
 * module too), and the Objective-C runtime has room for one class of a name. */

#import <Foundation/Foundation.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include "filepanel.h"
#include "panelclient.h"

/* Long enough for any user; the default would give up on a panel left open. */
static const NSTimeInterval kPanelTimeout = 1.0e9;

static unsigned (*gIdleAdd)(int (*)(void *), void *);
static atomic_int gCounter;

typedef struct PanelCall
{
  atomic_int refs;
  pthread_mutex_t lock;
  pthread_cond_t cond;
  int state; /* 0 asking, 1 the server answered, -1 it did not */
  int abandoned;
  int wait_ms;
  void *request; /* NSDictionary, retained */
  char id[32];
  void (*done)(GadPanelReply *, void *);
  void *ctx;
  GadPanelReply *reply;
} PanelCall;

void gad_panel_init(unsigned (*idle_add)(int (*)(void *), void *))
{
  gIdleAdd = idle_add;
}

static void call_release(PanelCall *call)
{
  if (atomic_fetch_sub(&call->refs, 1) != 1)
    {
      return;
    }
  if (call->request != NULL)
    {
      NSDictionary *request = (__bridge_transfer NSDictionary *)call->request;
      (void)request;
    }
  gad_panel_reply_free(call->reply);
  pthread_mutex_destroy(&call->lock);
  pthread_cond_destroy(&call->cond);
  free(call);
}

void gad_panel_reply_free(GadPanelReply *reply)
{
  if (reply == NULL)
    {
      return;
    }
  for (int i = 0; i < reply->npaths; i++)
    {
      free(reply->paths[i]);
    }
  free(reply->paths);
  free(reply);
}

static NSString *ServerName(void)
{
  /* Test seam: lets the test suite run a mock server next to a real Workspace. */
  const char *name = getenv([GWFilePanelServerNameVariable UTF8String]);
  return name != NULL && name[0] != '\0' ? [NSString stringWithUTF8String:name]
                                          : GWFilePanelServerName;
}

static NSString *String(const char *text)
{
  return text != NULL ? [NSString stringWithUTF8String:text] : nil;
}

static NSDictionary *DictionaryForRequest(const GadPanelRequest *r, NSString *requestID)
{
  static NSString *const modes[] = { @"Open", @"Save", @"ChooseFolder" };
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  d[@"RequestID"] = requestID;
  d[@"Mode"] = modes[r->mode >= GAD_PANEL_OPEN && r->mode <= GAD_PANEL_FOLDER ? r->mode : 0];
  d[@"AllowsMultiple"] = @(r->allows_multiple != 0);
  d[@"CanChooseFolders"] = @(r->can_choose_folders != 0);
  d[@"ConfirmOverwrite"] = @(r->confirm_overwrite != 0);
  d[@"PID"] = @((int)getpid());
  d[@"AppName"] = [[NSProcessInfo processInfo] processName];
  if ([String(r->title) length] > 0)
    {
      d[@"Title"] = String(r->title);
    }
  if ([String(r->prompt) length] > 0)
    {
      d[@"Prompt"] = String(r->prompt);
    }
  if ([String(r->folder) length] > 0)
    {
      d[@"Folder"] = String(r->folder);
    }
  if ([String(r->name) length] > 0)
    {
      d[@"Name"] = String(r->name);
    }
  if ([String(r->file) length] > 0)
    {
      d[@"File"] = String(r->file);
    }
  if (r->parent_window != 0)
    {
      d[@"ParentWindow"] = @(r->parent_window);
    }
  if (r->nfilters > 0)
    {
      NSMutableArray *filters = [NSMutableArray array];
      for (int i = 0; i < r->nfilters; i++)
        {
          NSMutableArray *patterns = [NSMutableArray array];
          for (int p = 0; p < r->filters[i].npatterns; p++)
            {
              NSString *pattern = String(r->filters[i].patterns[p]);
              if (pattern != nil)
                {
                  [patterns addObject:pattern];
                }
            }
          NSMutableDictionary *filter = [NSMutableDictionary
            dictionaryWithObjectsAndKeys:String(r->filters[i].name) ?: @"", @"Name", patterns,
                                         @"Patterns", nil];
          if (r->filters[i].nmime_types > 0)
            {
              NSMutableArray *types = [NSMutableArray array];
              for (int m = 0; m < r->filters[i].nmime_types; m++)
                {
                  NSString *type = String(r->filters[i].mime_types[m]);
                  if (type != nil)
                    {
                      [types addObject:type];
                    }
                }
              filter[@"MIMETypes"] = types;
            }
          [filters addObject:filter];
        }
      d[@"Filters"] = filters;
      if (r->current_filter >= 0 && r->current_filter < r->nfilters)
        {
          d[@"CurrentFilter"] = @(r->current_filter);
        }
    }
  return d;
}

static GadPanelReply *ReplyFromDictionary(NSDictionary *d)
{
  GadPanelReply *reply = calloc(1, sizeof *reply);
  if (reply == NULL)
    {
      return NULL;
    }
  reply->current_filter = -1;
  if (![d isKindOfClass:[NSDictionary class]])
    {
      return reply;
    }
  id filter = d[@"CurrentFilter"];
  if ([filter isKindOfClass:[NSNumber class]])
    {
      reply->current_filter = [filter intValue];
    }
  NSArray *paths = d[@"Paths"];
  if (![d[@"Result"] isEqual:@"OK"] || ![paths isKindOfClass:[NSArray class]])
    {
      return reply;
    }
  reply->ok = 1;
  /* By index, not by enumeration: a server that sends the array by reference
     (the toolkit's Distributed Objects do for anything inside a reply that
     was not copied on purpose) can answer these, but not a fast enumeration,
     whose buffers do not travel. */
  NSUInteger count = [paths count];
  reply->paths = calloc(count + 1, sizeof(char *));
  for (NSUInteger i = 0; reply->paths != NULL && i < count; i++)
    {
      id path = [paths objectAtIndex:i];
      if ([path isKindOfClass:[NSString class]] && [path isAbsolutePath])
        {
          reply->paths[reply->npaths++] = strdup([path fileSystemRepresentation]);
        }
    }
  return reply;
}

static int DeliverReply(void *data)
{
  PanelCall *call = data;
  GadPanelReply *reply = call->reply;
  call->reply = NULL;
  call->done(reply, call->ctx);
  call_release(call);
  return 0;
}

static id Connect(NSTimeInterval timeout, NSConnection **connection)
{
  @try
    {
      NSConnection *c = [NSConnection connectionWithRegisteredName:ServerName() host:nil];
      if (c == nil)
        {
          return nil;
        }
      [c setRequestTimeout:timeout];
      [c setReplyTimeout:timeout];
      id proxy = [c rootProxy];
      if (proxy == nil)
        {
          return nil;
        }
      [proxy setProtocolForProxy:@protocol(GWFilePanelServer)];
      *connection = c;
      return proxy;
    }
  @catch (NSException *e)
    {
      return nil;
    }
}

static void *ReachableThread(void *data)
{
  int *wait_ms = data;
  GSRegisterCurrentThread();
  @autoreleasepool
    {
      NSConnection *connection = nil;
      *wait_ms = Connect(*wait_ms / 1000.0, &connection) != nil;
    }
  GSUnregisterCurrentThread();
  return NULL;
}

int gad_panel_reachable(int wait_ms)
{
  /* On a thread of its own, as the panels: the caller may be the program's
     main thread, which Foundation does not know and must not get to know, or
     Foundation's clean-up fails when the program ends. */
  pthread_t thread;
  int answer = wait_ms;
  if (pthread_create(&thread, NULL, ReachableThread, &answer) != 0)
    {
      return 0;
    }
  pthread_join(thread, NULL);
  return answer;
}

static void *PanelThread(void *data)
{
  PanelCall *call = data;
  int go;
  GSRegisterCurrentThread();
  @autoreleasepool
    {
      NSConnection *connection = nil;
      id proxy = Connect(call->wait_ms / 1000.0, &connection);
      /* Decided under the lock: a caller that gave up shows the toolkit's own
         dialog, so no panel may open after that. */
      pthread_mutex_lock(&call->lock);
      go = proxy != nil && !call->abandoned;
      call->state = go ? 1 : -1;
      pthread_cond_signal(&call->cond);
      pthread_mutex_unlock(&call->lock);
      if (go)
        {
          NSDictionary *answer = nil;
          [connection setRequestTimeout:kPanelTimeout];
          [connection setReplyTimeout:kPanelTimeout];
          @try
            {
              answer = [(id<GWFilePanelServer>)proxy
                runFilePanel:(__bridge NSDictionary *)call->request];
            }
          @catch (NSException *e)
            {
              NSLog(@"gad file panel: %@", e);
            }
          call->reply = ReplyFromDictionary(answer);
        }
    }
  GSUnregisterCurrentThread();
  /* Only once Foundation is done with this thread: the program may end as
     soon as it has the answer, and Foundation's clean-up at exit fails while
     a thread of it is still going away. */
  if (go)
    {
      atomic_fetch_add(&call->refs, 1);
      gIdleAdd(DeliverReply, call);
    }
  call_release(call);
  return NULL;
}

int gad_panel_run(const GadPanelRequest *request, int wait_ms, char *request_id,
                  void (*done)(GadPanelReply *, void *), void *ctx)
{
  if (gIdleAdd == NULL)
    {
      return 0;
    }
  PanelCall *call = calloc(1, sizeof *call);
  if (call == NULL)
    {
      return 0;
    }
  snprintf(call->id, sizeof call->id, "%d-%d", (int)getpid(), atomic_fetch_add(&gCounter, 1) + 1);
  @autoreleasepool
    {
      call->request = (__bridge_retained void *)DictionaryForRequest(
        request, [NSString stringWithUTF8String:call->id]);
    }
  call->done = done;
  call->ctx = ctx;
  call->wait_ms = wait_ms;
  /* one for this function, one for the thread */
  atomic_store(&call->refs, 2);
  pthread_mutex_init(&call->lock, NULL);
  pthread_cond_init(&call->cond, NULL);

  pthread_t thread;
  if (pthread_create(&thread, NULL, PanelThread, call) != 0)
    {
      atomic_store(&call->refs, 1);
      call_release(call);
      return 0;
    }
  pthread_detach(thread);

  struct timespec deadline;
  clock_gettime(CLOCK_REALTIME, &deadline);
  deadline.tv_nsec += wait_ms * 1000000L;
  deadline.tv_sec += deadline.tv_nsec / 1000000000L;
  deadline.tv_nsec %= 1000000000L;
  pthread_mutex_lock(&call->lock);
  while (call->state == 0 && pthread_cond_timedwait(&call->cond, &call->lock, &deadline) == 0)
    {
    }
  int state = call->state;
  if (state == 0)
    {
      /* The server is too slow to be of use: the toolkit shows its own dialog,
         and the thread must not open a panel when it gets through after all. */
      call->abandoned = 1;
    }
  pthread_mutex_unlock(&call->lock);
  if (state == 1)
    {
      strcpy(request_id, call->id);
    }
  call_release(call);
  return state == 1;
}

static void *CancelThread(void *data)
{
  char *request_id = data;
  GSRegisterCurrentThread();
  @autoreleasepool
    {
      NSConnection *connection = nil;
      id proxy = Connect(2.0, &connection);
      @try
        {
          [(id<GWFilePanelServer>)proxy cancelFilePanel:[NSString stringWithUTF8String:request_id]];
        }
      @catch (NSException *e)
        {
          NSLog(@"gad file panel: %@", e);
        }
    }
  free(request_id);
  GSUnregisterCurrentThread();
  return NULL;
}

void gad_panel_cancel(const char *request_id)
{
  char *copy = strdup(request_id);
  pthread_t thread;
  if (copy == NULL)
    {
      return;
    }
  if (pthread_create(&thread, NULL, CancelThread, copy) != 0)
    {
      free(copy);
      return;
    }
  pthread_detach(thread);
}
