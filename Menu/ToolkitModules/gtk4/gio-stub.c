/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The GIO module GLib loads from $GIO_EXTRA_MODULES.  Every GLib program loads
 * it, GTK 4 or not, so it is kept tiny and depends on nothing: only a program
 * that runs GTK 4 gets the real code (libgad-gtk4-core.so), which brings the
 * Objective-C runtime and Foundation with it.  A GTK 2 or 3 program that did
 * not load the GTK module gets its file dialogs from there: Chromium and
 * Electron take GTK_MODULES out of their environment before GTK starts. */

#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

/* .../gio/modules/libgad-gio.so -> .../modules/libgtk-appmenu-do.so, for its
   file dialogs only; it knows when it runs already. */
static void start_chooser(const char *self)
{
  char path[1024];
  char *slash;
  void *module;
  int (*start)(void);
  strcpy(path, self);
  for (int up = 0; up < 3; up++)
    {
      slash = strrchr(path, '/');
      if (slash == NULL)
        return;
      *slash = '\0';
    }
  strcat(path, "/modules/libgtk-appmenu-do.so");
  module = dlopen(path, RTLD_NOW | RTLD_LOCAL);
  if (module == NULL)
    {
      fprintf(stderr, "gtk-appmenu-do: %s\n", dlerror());
      return;
    }
  *(void **)&start = dlsym(module, "gad_chooser_init");
  if (start)
    start();
}

void g_io_module_load(void *module)
{
  unsigned (*gtkMajorVersion)(void);
  Dl_info where;
  char path[1024];
  char *slash;
  void *core;
  void (*start)(void);
  (void)module;

  *(void **)&gtkMajorVersion = dlsym(RTLD_DEFAULT, "gtk_get_major_version");
  if (!dladdr((void *)g_io_module_load, &where) || strlen(where.dli_fname) >= sizeof path - 40)
    return;
  if (gtkMajorVersion == NULL || gtkMajorVersion() != 4)
    {
      if (dlsym(RTLD_DEFAULT, "gtk_widget_show"))
        start_chooser(where.dli_fname);
      return;
    }
  strcpy(path, where.dli_fname);
  /* .../gio/modules/libgad-gio.so -> .../lib/libgad-gtk4-core.so */
  for (int up = 0; up < 3; up++)
    {
      slash = strrchr(path, '/');
      if (slash == NULL)
        return;
      *slash = '\0';
    }
  strcat(path, "/lib/libgad-gtk4-core.so");
  /* The handle is never closed: GIO unloads this module as soon as it returns,
     the core and its threads have to stay. */
  core = dlopen(path, RTLD_NOW | RTLD_LOCAL);
  if (core == NULL)
    {
      fprintf(stderr, "gtk4-appmenu-do: %s\n", dlerror());
      return;
    }
  *(void **)&start = dlsym(core, "gad_gtk4_start");
  if (start)
    start();
}

void g_io_module_unload(void *module)
{
  (void)module;
}

char **g_io_module_query(void)
{
  return NULL;
}
