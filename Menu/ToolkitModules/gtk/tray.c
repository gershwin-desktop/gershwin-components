/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Reads the tray icons a program makes with appindicator and hands them to
 * tray.m.  Without a session bus appindicator would dock an X system tray icon
 * that draws its own menu; that fallback is left out, as Menu.app shows the
 * icon itself. */

#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "tray.h"

#define TICK_MS 500
#define ICON_PIXELS 18
#define MAX_ITEMS 16
/* G_TYPE_OBJECT */
#define TYPE_OBJECT (20UL << 2)
/* AppIndicatorClass: signal slots and padding, then fallback and unfallback */
#define CLASS_SLOTS 16
#define FALLBACK_SLOT 8

typedef unsigned long GType;
typedef struct { GType type; const char *name; unsigned class_size, instance_size; } GTypeQuery;
typedef void (*SetProperty)(void *, unsigned, const void *, void *);

static GType (*p_app_indicator_get_type)(void);
static void *(*p_app_indicator_get_menu)(void *);
static void *(*p_g_type_class_ref)(GType);
static void (*p_g_type_query)(GType, GTypeQuery *);
static void (*p_g_object_get)(void *, const char *, ...);
static void (*p_g_object_weak_ref)(void *, void (*)(void *, void *), void *);
static void (*p_g_object_unref)(void *);
static void (*p_g_free)(void *);
static unsigned (*p_g_timeout_add)(unsigned, int (*)(void *), void *);
static unsigned (*p_g_idle_add)(int (*)(void *), void *);
static unsigned (*p_g_idle_add_full)(int, int (*)(void *), void *, void (*)(void *));
static const char *(*p_g_get_prgname)(void);
static void *(*p_gtk_icon_theme_get_default)(void);
static void (*p_gtk_icon_theme_append_search_path)(void *, const char *);
static void *(*p_gtk_icon_theme_load_icon)(void *, const char *, int, int, void **);
static void *(*p_gdk_pixbuf_new_from_file_at_size)(const char *, int, int, void **);
static int (*p_gdk_pixbuf_save_to_buffer)(void *, char **, size_t *, const char *, void **, ...);
static void (*p_gtk_menu_item_activate)(void *);

static void (*gFill)(GadNode *, void *);
static SetProperty gSetProperty;
static void *gLibrary;
static void *gItems[MAX_ITEMS];
static int gCount;
static unsigned long long gSent;

static int load_symbols(void)
{
  int missing = 0;
#define LOAD(name) do { *(void **)&p_##name = dlsym(RTLD_DEFAULT, #name); \
  if (p_##name == NULL) { missing = 1; } } while (0)
  LOAD(g_type_class_ref);
  LOAD(g_type_query);
  LOAD(g_object_get);
  LOAD(g_object_weak_ref);
  LOAD(g_object_unref);
  LOAD(g_free);
  LOAD(g_timeout_add);
  LOAD(g_idle_add);
  LOAD(g_idle_add_full);
  LOAD(g_get_prgname);
  LOAD(gtk_icon_theme_get_default);
  LOAD(gtk_icon_theme_append_search_path);
  LOAD(gtk_icon_theme_load_icon);
  LOAD(gdk_pixbuf_new_from_file_at_size);
  LOAD(gdk_pixbuf_save_to_buffer);
  LOAD(gtk_menu_item_activate);
#undef LOAD
  return !missing;
}

static void forget(void *data, void *item)
{
  (void)data;
  for (int i = 0; i < gCount; i++)
    {
      if (gItems[i] == item)
        {
          gItems[i] = gItems[--gCount];
          return;
        }
    }
}

static void keep(void *item)
{
  for (int i = 0; i < gCount; i++)
    {
      if (gItems[i] == item)
        {
          return;
        }
    }
  if (gCount < MAX_ITEMS)
    {
      gItems[gCount++] = item;
      p_g_object_weak_ref(item, forget, NULL);
    }
}

/* Every indicator sets its id when it is made. */
static void set_property(void *item, unsigned id, const void *value, void *spec)
{
  gSetProperty(item, id, value, spec);
  keep(item);
}

/* The X system tray of a session is Menu.app too, so an icon docked there
   would be the same one twice.  Menu.app may start later: tray.m reconnects.
   An icon made before the class was taken over shows up here first. */
static void *fallback(void *item)
{
  keep(item);
  return NULL;
}

static char *string_property(void *item, const char *name)
{
  char *value = NULL;
  p_g_object_get(item, name, &value, NULL);
  return value;
}

static char *icon_png(void *item, const char *status, size_t *length)
{
  char *name = string_property(item, strcmp(status, "Attention") == 0 ? "attention-icon-name"
                                                                      : "icon-name");
  char *path = string_property(item, "icon-theme-path");
  void *pixbuf = NULL;
  char *png = NULL;
  if (name != NULL && name[0] == '/')
    {
      pixbuf = p_gdk_pixbuf_new_from_file_at_size(name, ICON_PIXELS, ICON_PIXELS, NULL);
    }
  else if (name != NULL && name[0] != '\0')
    {
      static char *added;
      void *theme = p_gtk_icon_theme_get_default();
      if (path != NULL && path[0] != '\0' && (added == NULL || strcmp(added, path) != 0))
        {
          free(added);
          added = strdup(path);
          p_gtk_icon_theme_append_search_path(theme, path);
        }
      /* GTK_ICON_LOOKUP_FORCE_SIZE */
      pixbuf = p_gtk_icon_theme_load_icon(theme, name, ICON_PIXELS, 1 << 4, NULL);
    }
  if (pixbuf != NULL)
    {
      p_gdk_pixbuf_save_to_buffer(pixbuf, &png, length, "png", NULL, NULL);
      p_g_object_unref(pixbuf);
    }
  p_g_free(name);
  p_g_free(path);
  return png;
}

static unsigned long long hash_bytes(const void *bytes, size_t length, unsigned long long hash)
{
  const unsigned char *b = bytes;
  for (size_t i = 0; i < length; i++)
    {
      hash = (hash ^ b[i]) * 1099511628211ULL;
    }
  return hash;
}

/* Menus and pictures change without a signal that covers all of it, so the
   icons are looked at on a timer; only a change is sent. */
static int look_for_library(void);

static int tick(void *data)
{
  GadTrayItem items[MAX_ITEMS];
  char ids[MAX_ITEMS][24];
  unsigned long long hash = GAD_SIGNATURE_SEED;
  int connected = gad_tray_connected();
  (void)data;
  if (!look_for_library())
    {
      return 1;
    }
  memset(items, 0, sizeof items);
  for (int i = 0; i < gCount; i++)
    {
      char *status = string_property(gItems[i], "status");
      char *title = string_property(gItems[i], "title");
      char *id = string_property(gItems[i], "id");
      void *menu = p_app_indicator_get_menu(gItems[i]);
      size_t length = 0;
      snprintf(ids[i], sizeof ids[i], "%p", gItems[i]);
      items[i].id = id ? strdup(id) : strdup(ids[i]);
      items[i].title = strdup(title && title[0] ? title : (id ? id : ""));
      items[i].visible = status != NULL && strcmp(status, "Passive") != 0;
      items[i].png = icon_png(gItems[i], status ? status : "", &length);
      items[i].png_length = length;
      if (menu != NULL)
        {
          items[i].menu = gad_node_new();
          gFill(items[i].menu, menu);
          hash = gad_node_signature(items[i].menu, 1, hash);
        }
      hash = hash_bytes(items[i].id, strlen(items[i].id) + 1, hash);
      hash = hash_bytes(items[i].title, strlen(items[i].title) + 1, hash);
      hash = hash_bytes(&items[i].visible, sizeof items[i].visible, hash);
      hash = hash_bytes(items[i].png, items[i].png ? length : 0, hash);
      p_g_free(status);
      p_g_free(title);
      p_g_free(id);
    }
  /* A new connection has heard nothing yet. */
  hash = hash_bytes(&connected, sizeof connected, hash);
  if (hash != gSent && (gCount > 0 || gSent != 0))
    {
      gSent = hash;
      const char *program = p_g_get_prgname();
      gad_tray_send(items, gCount, program ? program : "");
    }
  for (int i = 0; i < MAX_ITEMS; i++)
    {
      free((char *)items[i].id);
      free((char *)items[i].title);
      p_g_free((void *)items[i].png);
      gad_node_free(items[i].menu);
    }
  return 1;
}

typedef struct
{
  char *id;
  int len;
  int path[];
} Choice;

static int choose_idle(void *data)
{
  Choice *choice = data;
  for (int i = 0; i < gCount; i++)
    {
      char *id = string_property(gItems[i], "id");
      void *menu = p_app_indicator_get_menu(gItems[i]);
      if (id != NULL && strcmp(id, choice->id) == 0 && menu != NULL)
        {
          GadNode *root = gad_node_new();
          gFill(root, menu);
          GadNode *node = gad_node_at_path(root, choice->path, choice->len);
          if (node != NULL && node != root && !node->has_submenu && node->enabled && node->widget)
            {
              p_gtk_menu_item_activate(node->widget);
            }
          gad_node_free(root);
        }
      p_g_free(id);
    }
  free(choice->id);
  free(choice);
  return 0;
}

void gad_module_tray_choose(const char *id, const int *path, int len)
{
  Choice *choice = malloc(sizeof *choice + sizeof(int) * (size_t)len);
  if (choice == NULL)
    {
      return;
    }
  choice->id = strdup(id);
  choice->len = len;
  memcpy(choice->path, path, sizeof(int) * (size_t)len);
  p_g_idle_add(choose_idle, choice);
}

/* The class is the program's appindicator library's; its layout is checked
   before the fallback is taken over. */
static void take_over(void)
{
  GTypeQuery object, indicator;
  void **klass = p_g_type_class_ref(p_app_indicator_get_type());
  p_g_type_class_ref(TYPE_OBJECT);
  p_g_type_query(TYPE_OBJECT, &object);
  p_g_type_query(p_app_indicator_get_type(), &indicator);
  /* GObjectClass: its type, construct_properties, constructor, set_property */
  gSetProperty = (SetProperty)klass[3];
  klass[3] = (void *)set_property;

  void **slots = (void **)((char *)klass + object.class_size);
  Dl_info library, slot;
  if (indicator.class_size - object.class_size == CLASS_SLOTS * sizeof(void *)
      && dladdr((void *)p_app_indicator_get_type, &library)
      && slots[FALLBACK_SLOT] != NULL && dladdr(slots[FALLBACK_SLOT], &slot)
      && slot.dli_fbase == library.dli_fbase)
    {
      slots[FALLBACK_SLOT] = (void *)fallback;
    }
  else
    {
      fprintf(stderr, "gtk-appmenu-do: unknown appindicator class layout\n");
    }
}

/* A program loads appindicator whenever it likes, usually after GTK has loaded
   this module; only a library already there is looked at. */
static int look_for_library(void)
{
  static const char *const names[] = { "libayatana-appindicator3.so.1", "libappindicator3.so.1",
                                       "libayatana-appindicator.so.1", "libappindicator.so.1" };
  for (size_t i = 0; gLibrary == NULL && i < sizeof names / sizeof *names; i++)
    {
      gLibrary = dlopen(names[i], RTLD_LAZY | RTLD_NOLOAD);
    }
  if (gLibrary == NULL)
    {
      return 0;
    }
  if (p_app_indicator_get_type == NULL)
    {
      *(void **)&p_app_indicator_get_type = dlsym(gLibrary, "app_indicator_get_type");
      *(void **)&p_app_indicator_get_menu = dlsym(gLibrary, "app_indicator_get_menu");
      if (p_app_indicator_get_type == NULL || p_app_indicator_get_menu == NULL)
        {
          p_app_indicator_get_type = NULL;
          return 0;
        }
      take_over();
    }
  return 1;
}

static int look_once(void *data)
{
  (void)data;
  look_for_library();
  return 0;
}

void gad_tray_init(void (*fill)(GadNode *parent, void *menu))
{
  if (!load_symbols())
    {
      return;
    }
  gFill = fill;
  /* G_PRIORITY_HIGH: the first turn of the main loop, before an indicator made
     by then has given up on the session bus. */
  p_g_idle_add_full(-100, look_once, NULL, NULL);
  p_g_timeout_add(TICK_MS, tick, NULL);
}
