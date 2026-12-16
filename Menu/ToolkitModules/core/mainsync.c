/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#define _GNU_SOURCE
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "gad.h"

static unsigned (*gIdleAdd)(int (*)(void *), void *);

void gad_main_call_init(unsigned (*idle_add)(int (*)(void *), void *))
{
  gIdleAdd = idle_add;
}

typedef struct
{
  void *(*fn)(void *);
  void (*destroy)(void *);
  void *result;
  int done;
  int abandoned;
  pthread_mutex_t lock;
  pthread_cond_t cond;
  /* The caller's argument, copied: the caller may be gone by the time the
     main loop runs fn. */
  unsigned char arg[];
} MainCall;

static void main_call_free(MainCall *c)
{
  pthread_mutex_destroy(&c->lock);
  pthread_cond_destroy(&c->cond);
  free(c);
}

static int main_call_idle(void *data)
{
  MainCall *c = data;
  /* A call the caller already gave up on is not run: nobody waits for its
     result, and its work (reading the toolkit's widgets) would be wasted. */
  pthread_mutex_lock(&c->lock);
  int abandoned = c->abandoned;
  pthread_mutex_unlock(&c->lock);
  if (abandoned)
    {
      main_call_free(c);
      return 0;
    }
  void *result = c->fn(c->arg);
  pthread_mutex_lock(&c->lock);
  if (c->abandoned)
    {
      pthread_mutex_unlock(&c->lock);
      if (c->destroy)
        c->destroy(result);
      main_call_free(c);
      return 0;
    }
  c->result = result;
  c->done = 1;
  pthread_cond_signal(&c->cond);
  pthread_mutex_unlock(&c->lock);
  return 0;
}

void *gad_main_call(void *(*fn)(void *), const void *arg, size_t arg_size,
                    void (*destroy)(void *), int timeout_ms)
{
  MainCall *c = calloc(1, sizeof *c + arg_size);
  if (c == NULL || gIdleAdd == NULL)
    {
      free(c);
      return NULL;
    }
  c->fn = fn;
  if (arg_size > 0)
    memcpy(c->arg, arg, arg_size);
  c->destroy = destroy;
  pthread_mutex_init(&c->lock, NULL);
  pthread_cond_init(&c->cond, NULL);

  struct timespec deadline;
  clock_gettime(CLOCK_REALTIME, &deadline);
  deadline.tv_nsec += timeout_ms * 1000000L;
  deadline.tv_sec += deadline.tv_nsec / 1000000000L;
  deadline.tv_nsec %= 1000000000L;

  gIdleAdd(main_call_idle, c);
  pthread_mutex_lock(&c->lock);
  while (!c->done && pthread_cond_timedwait(&c->cond, &c->lock, &deadline) == 0)
    ;
  void *result = NULL;
  if (c->done)
    {
      result = c->result;
      pthread_mutex_unlock(&c->lock);
      main_call_free(c);
    }
  else
    {
      /* The main loop is busy (modal dialog, long handler); main_call_idle frees. */
      c->abandoned = 1;
      pthread_mutex_unlock(&c->lock);
    }
  return result;
}
