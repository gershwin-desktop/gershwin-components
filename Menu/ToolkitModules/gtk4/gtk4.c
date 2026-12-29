/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Hands the menu bar of GTK 4 programs to Menu.app over Distributed Objects.
 *
 * GTK 4 has no modules, but every GLib program loads the GIO modules found in
 * $GIO_EXTRA_MODULES while it starts; gio-stub.c is such a module and loads this
 * library, only in a program that runs GTK 4.  Menu bars in GTK 4 are GtkPopoverMenuBar
 * widgets; programs without one often have menu buttons in a header bar.  Both
 * are read by gtk/popover.c; nothing is built against any header.
 *
 * Runs on the main thread, driven by the GLib main loop (see core/poller.c). */

#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "chooser.h"
#include "header.h"

#define TICK_MS 500
#define MAX_DEPTH 16
#define MAX_WIDGETS 4000

typedef unsigned long GType;

static int gDebug;
#define TRACE(...) do { if (gDebug) fprintf(stderr, "gtk4-appmenu-do: " __VA_ARGS__); } while (0)

static unsigned (*p_g_idle_add)(int (*)(void *), void *);
static unsigned (*p_g_timeout_add)(unsigned, int (*)(void *), void *);
static void (*p_g_object_unref)(void *);
static int (*p_g_type_check_instance_is_a)(void *, GType);
static unsigned (*p_g_list_model_get_n_items)(void *);
static void *(*p_g_list_model_get_item)(void *, unsigned);
static unsigned (*p_gtk_get_major_version)(void);
static void *(*p_gtk_window_get_toplevels)(void);
static int (*p_gtk_widget_get_mapped)(void *);
static int (*p_gtk_widget_get_visible)(void *);
static void (*p_gtk_widget_set_visible)(void *, int);
static void *(*p_gtk_widget_get_first_child)(void *);
static void *(*p_gtk_widget_get_next_sibling)(void *);
static void *(*p_gtk_popover_menu_bar_get_menu_model)(void *);
static GType (*p_gtk_popover_menu_bar_get_type)(void);
static void *(*p_gtk_native_get_surface)(void *);
static unsigned long (*p_gdk_x11_surface_get_xid)(void *);
static GType (*p_gdk_x11_surface_get_type)(void);

static GType t_menu_bar, t_x11_surface;

static int is_a(void *object, GType type)
{
  return type != 0 && object != NULL && p_g_type_check_instance_is_a(object, type);
}

/* ---- toolkit ---- */

static void *find_menu_bar(void *widget, int depth, int *budget)
{
  if (widget == NULL || depth > MAX_DEPTH || (*budget)-- <= 0)
    {
      return NULL;
    }
  if (is_a(widget, t_menu_bar))
    {
      return widget;
    }
  for (void *c = p_gtk_widget_get_first_child(widget); c; c = p_gtk_widget_get_next_sibling(c))
    {
      void *found = find_menu_bar(c, depth + 1, budget);
      if (found)
        {
          return found;
        }
    }
  return NULL;
}

static void *menu_bar_of(void *window)
{
  int budget = MAX_WIDGETS;
  return find_menu_bar(window, 0, &budget);
}

/* The poller tells windows apart by the first argument.  It is the window, not
   its menu bar, so that a window that gets a menu bar later keeps its entry. */
static GadNode *build_menus(void *key, void *window, int mode, int *dynamic)
{
  void *bar = menu_bar_of(window);
  (void)key;
  if (bar)
    {
      return gad_popover_bar_build(bar, p_gtk_popover_menu_bar_get_menu_model(bar), window,
                                   mode, dynamic);
    }
  return gad_header_build(window, mode, dynamic, NULL);
}

static void enumerate_windows(void (*found)(void *, void *, unsigned long, void *), void *ctx)
{
  void *list = p_gtk_window_get_toplevels();
  unsigned n = p_g_list_model_get_n_items(list);
  for (unsigned i = 0; i < n; i++)
    {
      void *window = p_g_list_model_get_item(list, i);
      void *surface;
      if (window == NULL)
        {
          continue;
        }
      surface = p_gtk_widget_get_mapped(window) ? p_gtk_native_get_surface(window) : NULL;
      if (is_a(surface, t_x11_surface) && (menu_bar_of(window) || gad_header_has_menus(window)))
        {
          TRACE("menus of window 0x%lx\n", p_gdk_x11_surface_get_xid(surface));
          found(window, window, p_gdk_x11_surface_get_xid(surface), ctx);
        }
      p_g_object_unref(window);
    }
}

/* Menu buttons stay where they are: they belong to the header bar. */
static int bar_is_shown(void *key, void *window)
{
  void *bar = menu_bar_of(window);
  (void)key;
  return bar && p_gtk_widget_get_visible(bar);
}

static void set_bar_shown(void *key, void *window, int shown)
{
  void *bar = menu_bar_of(window);
  (void)key;
  if (bar)
    {
      p_gtk_widget_set_visible(bar, shown);
    }
}

static const GadToolkit gGtk4Toolkit = {
  enumerate_windows, build_menus, bar_is_shown, set_bar_shown, gad_popover_activate
};

/* ---- start ---- */

#define SYM(var, name) do { *(void **)&(var) = dlsym(RTLD_DEFAULT, name); \
  if ((var) == NULL) missing = name; } while (0)

/* Called by the GIO module stub (gio-stub.c) once it knows the program runs GTK 4. */
void gad_gtk4_start(void)
{
  static int started;
  const char *missing = NULL;
  if (started)
    return;
  started = 1;
  gDebug = getenv("GAD_DEBUG") != NULL;

  /* The module is loaded by every program that uses GIO; it is for GTK 4 only. */
  *(void **)&p_gtk_get_major_version = dlsym(RTLD_DEFAULT, "gtk_get_major_version");
  if (p_gtk_get_major_version == NULL || p_gtk_get_major_version() != 4)
    return;
  TRACE("started\n");
  /* The file dialogs go to the desktop's panels even where the menu cannot. */
  gad_chooser_init();

  SYM(p_g_idle_add, "g_idle_add");
  SYM(p_g_timeout_add, "g_timeout_add");
  SYM(p_g_object_unref, "g_object_unref");
  SYM(p_g_type_check_instance_is_a, "g_type_check_instance_is_a");
  SYM(p_g_list_model_get_n_items, "g_list_model_get_n_items");
  SYM(p_g_list_model_get_item, "g_list_model_get_item");
  SYM(p_gtk_window_get_toplevels, "gtk_window_get_toplevels");
  SYM(p_gtk_widget_get_mapped, "gtk_widget_get_mapped");
  SYM(p_gtk_widget_get_visible, "gtk_widget_get_visible");
  SYM(p_gtk_widget_set_visible, "gtk_widget_set_visible");
  SYM(p_gtk_widget_get_first_child, "gtk_widget_get_first_child");
  SYM(p_gtk_widget_get_next_sibling, "gtk_widget_get_next_sibling");
  SYM(p_gtk_popover_menu_bar_get_menu_model, "gtk_popover_menu_bar_get_menu_model");
  SYM(p_gtk_popover_menu_bar_get_type, "gtk_popover_menu_bar_get_type");
  SYM(p_gtk_native_get_surface, "gtk_native_get_surface");
  SYM(p_gdk_x11_surface_get_xid, "gdk_x11_surface_get_xid");
  SYM(p_gdk_x11_surface_get_type, "gdk_x11_surface_get_type");
  if (missing)
    {
      fprintf(stderr, "gtk4-appmenu-do: GTK 4 lacks %s\n", missing);
      return;
    }
  if (!gad_popover_init())
    {
      return;
    }
  t_menu_bar = p_gtk_popover_menu_bar_get_type();
  t_x11_surface = p_gdk_x11_surface_get_type();

  gad_poller_start(&gGtk4Toolkit, p_g_idle_add, p_g_timeout_add, TICK_MS);
  TRACE("running\n");
}
