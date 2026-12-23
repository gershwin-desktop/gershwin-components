/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include "preload.h"

void gad_preload_thread(void *(*fn)(void *))
{
  pthread_t thread;
  sigset_t all, before;
  /* The program's signal handlers must keep running on its own threads. */
  sigfillset(&all);
  pthread_sigmask(SIG_SETMASK, &all, &before);
  if (pthread_create(&thread, NULL, fn, NULL) == 0)
    {
      pthread_detach(thread);
    }
  pthread_sigmask(SIG_SETMASK, &before, NULL);
}

void *gad_preload_core(const char *core, const char *symbol)
{
  Dl_info where;
  char path[1024];
  const char *slash;
  void *library;
  void *function;

  if (!dladdr((void *)gad_preload_core, &where) || (slash = strrchr(where.dli_fname, '/')) == NULL
      || snprintf(path, sizeof path, "%.*s/%s", (int)(slash - where.dli_fname), where.dli_fname, core)
             >= (int)sizeof path)
    {
      fprintf(stderr, "appmenu-do: %s has no known directory\n", core);
      return NULL;
    }
  library = dlopen(path, RTLD_NOW | RTLD_LOCAL);
  function = library ? dlsym(library, symbol) : NULL;
  if (function == NULL)
    {
      fprintf(stderr, "appmenu-do: %s\n", dlerror());
    }
  return function;
}
