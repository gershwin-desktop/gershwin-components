/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Loaded with LD_PRELOAD into every program the desktop starts, so it exports
 * nothing, needs only the C library and returns at once unless the program is
 * going to run a Java virtual machine.  There it waits until Java has opened
 * its connection to the display and only then loads the code that reads the
 * menus: a server or a compiler never gets that far. */

#define _GNU_SOURCE
#include <link.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include "preload.h"

#define POLL_MS 100
/* A program that shows no window by then is asked less often. */
#define STARTUP_MS 20000
#define IDLE_POLL_MS 2000

typedef struct
{
  const char *name;
  char path[1024];
} Library;

static int library_matches(struct dl_phdr_info *info, size_t size, void *data)
{
  Library *library = data;
  const char *slash = info->dlpi_name ? strrchr(info->dlpi_name, '/') : NULL;
  (void)size;
  return slash != NULL && strcmp(slash + 1, library->name) == 0
         && snprintf(library->path, sizeof library->path, "%s", info->dlpi_name) < (int)sizeof library->path;
}

/* Looks only at what is loaded, unlike dlopen(), which would search the disk. */
static int is_loaded(Library *library)
{
  return dl_iterate_phdr(library_matches, library);
}

/* A program that brings its own Java starts it without the java command.
   These are the places where jpackage and others put that Java. */
static int has_bundled_java(void)
{
#if defined(__linux__)
  static const char *const homes[] = { "/../lib/runtime", "/../jbr", "/../jre", "/jre", "/jbr" };
  char program[1024], path[1100];
  char *slash;
  ssize_t length = readlink("/proc/self/exe", program, sizeof program - 1);
  if (length <= 0)
    {
      return 0;
    }
  program[length] = '\0';
  slash = strrchr(program, '/');
  if (slash == NULL)
    {
      return 0;
    }
  *slash = '\0';
  for (size_t i = 0; i < sizeof homes / sizeof homes[0]; i++)
    {
      snprintf(path, sizeof path, "%s%s/lib/server/libjvm.so", program, homes[i]);
      if (access(path, R_OK) == 0)
        {
          return 1;
        }
    }
#endif
  return 0;
}

static void *wait_for_display(void *unused)
{
  static const struct timespec startup = { 0, POLL_MS * 1000000L }, idle = { IDLE_POLL_MS / 1000, 0 };
  Library vm = { "libjvm.so", "" }, display = { "libawt_xawt.so", "" }, headless = { "libawt_headless.so", "" };
  void (*start)(const char *);
  int waited = 0;
  (void)unused;

  while (!is_loaded(&vm) || !is_loaded(&display))
    {
      if (is_loaded(&headless))
        {
          return NULL;
        }
      nanosleep(waited < STARTUP_MS ? &startup : &idle, NULL);
      waited += waited < STARTUP_MS ? POLL_MS : 0;
    }
  *(void **)&start = gad_preload_core("libgad-java-core.so", "gad_java_start");
  if (start != NULL)
    {
      start(vm.path);
    }
  return NULL;
}

__attribute__((constructor)) static void preload(void)
{
  /* The java command and the tools of the JDK are linked to this library. */
  Library launcher = { "libjli.so", "" };
  if (getenv("DISPLAY") != NULL && (is_loaded(&launcher) || has_bundled_java()))
    {
      gad_preload_thread(wait_for_display);
    }
}
