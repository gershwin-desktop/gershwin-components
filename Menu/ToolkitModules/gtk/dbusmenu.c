/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Firefox draws its own menus, so there is no GtkMenuBar to walk.  It builds a
 * libdbusmenu tree for them before it looks for a session bus, and keeps it in
 * the process whether or not it can export it: that tree is read here and goes
 * to Menu.app over Distributed Objects like any other menu. */

#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "dbusmenu.h"

#define MAX_DEPTH 16
/* GConnectFlags: the data comes first, whatever the signal's arguments are */
#define SWAPPED 2
/* where the menu bars are; status icons use libdbusmenu too */
#define MENUBAR_PATH "/com/canonical/menu/"

typedef unsigned long GType;
typedef struct _GList { void *data; struct _GList *next, *prev; } GList;
typedef void (*SetProperty)(void *, unsigned, const void *, void *);

static GType (*p_dbusmenu_server_get_type)(void);
static GList *(*p_dbusmenu_menuitem_get_children)(void *);
static const char *(*p_dbusmenu_menuitem_property_get)(void *, const char *);
static int (*p_dbusmenu_menuitem_property_get_bool)(void *, const char *);
static int (*p_dbusmenu_menuitem_property_get_int)(void *, const char *);
static void *(*p_dbusmenu_menuitem_property_get_variant)(void *, const char *);
static int (*p_dbusmenu_menuitem_property_exist)(void *, const char *);
static void (*p_dbusmenu_menuitem_handle_event)(void *, const char *, void *, unsigned);
static size_t (*p_g_variant_n_children)(void *);
static void *(*p_g_variant_get_child_value)(void *, size_t);
static const char *(*p_g_variant_get_string)(void *, size_t *);
static void *(*p_g_variant_new_int32)(int);
static void *(*p_g_variant_ref_sink)(void *);
static void (*p_g_variant_unref)(void *);
static unsigned (*p_gdk_keyval_from_name)(const char *);
static void *(*p_g_type_class_ref)(GType);
static void (*p_g_object_get)(void *, const char *, ...);
static void (*p_g_free)(void *);
static void *(*p_g_object_ref)(void *);
static void (*p_g_object_unref)(void *);
static GList *(*p_g_list_copy)(GList *);
static void (*p_g_list_free)(GList *);
static GList *(*p_g_list_prepend)(GList *, void *);
static void *(*p_g_object_get_data)(void *, const char *);
static void (*p_g_object_set_data)(void *, const char *, void *);
static unsigned long (*p_g_signal_connect_data)(void *, const char *, void (*)(void), void *, void *, int);

static void (*gFound)(void *root);
static SetProperty gSetProperty;

static int load_symbols(void *library)
{
  int missing = 0;
#define LOAD(from, name) do { *(void **)&p_##name = dlsym(from, #name); \
  if (p_##name == NULL) { fprintf(stderr, "gtk-appmenu-do: missing symbol %s\n", #name); missing = 1; } } while (0)
  LOAD(library, dbusmenu_server_get_type);
  LOAD(library, dbusmenu_menuitem_get_children);
  LOAD(library, dbusmenu_menuitem_property_get);
  LOAD(library, dbusmenu_menuitem_property_get_bool);
  LOAD(library, dbusmenu_menuitem_property_get_int);
  LOAD(library, dbusmenu_menuitem_property_get_variant);
  LOAD(library, dbusmenu_menuitem_property_exist);
  LOAD(library, dbusmenu_menuitem_handle_event);
  LOAD(RTLD_DEFAULT, g_variant_n_children);
  LOAD(RTLD_DEFAULT, g_variant_get_child_value);
  LOAD(RTLD_DEFAULT, g_variant_get_string);
  LOAD(RTLD_DEFAULT, g_variant_new_int32);
  LOAD(RTLD_DEFAULT, g_variant_ref_sink);
  LOAD(RTLD_DEFAULT, g_variant_unref);
  LOAD(RTLD_DEFAULT, gdk_keyval_from_name);
  LOAD(RTLD_DEFAULT, g_type_class_ref);
  LOAD(RTLD_DEFAULT, g_object_get);
  LOAD(RTLD_DEFAULT, g_free);
  LOAD(RTLD_DEFAULT, g_object_ref);
  LOAD(RTLD_DEFAULT, g_object_unref);
  LOAD(RTLD_DEFAULT, g_list_copy);
  LOAD(RTLD_DEFAULT, g_list_free);
  LOAD(RTLD_DEFAULT, g_list_prepend);
  LOAD(RTLD_DEFAULT, g_object_get_data);
  LOAD(RTLD_DEFAULT, g_object_set_data);
  LOAD(RTLD_DEFAULT, g_signal_connect_data);
#undef LOAD
  return !missing;
}

/* dbusmenu_server_set_root() sets the "root-node" property, which is the one
   moment the program says where its menus are without a bus. */
static void set_property(void *server, unsigned id, const void *value, void *spec)
{
  const char *name = *(const char **)((char *)spec + sizeof(void *));
  gSetProperty(server, id, value, spec);
  if (strcmp(name, "root-node") != 0)
    {
      return;
    }
  char *path = NULL;
  void *root = NULL;
  p_g_object_get(server, "dbus-object", &path, "root-node", &root, NULL);
  if (path != NULL && root != NULL && strncmp(path, MENUBAR_PATH, strlen(MENUBAR_PATH)) == 0)
    {
      gFound(root);
    }
  p_g_free(path);
}

void gad_dbusmenu_init(void (*found)(void *root))
{
  /* the soname the program itself asks for, so both get the same library */
  void *library = dlopen("libdbusmenu-glib.so.4", RTLD_NOW | RTLD_GLOBAL);
  if (library == NULL || !load_symbols(library))
    {
      return;
    }
  void **klass = p_g_type_class_ref(p_dbusmenu_server_get_type());
  gFound = found;
  /* GObjectClass: its type, construct_properties, constructor, set_property */
  gSetProperty = (SetProperty)klass[3];
  klass[3] = (void *)set_property;
}

/* "_Open" is Open with an access key, "__" a literal underscore. */
static char *plain_title(const char *label)
{
  char *title = strdup(label ? label : "");
  if (title == NULL)
    {
      return NULL;
    }
  char *to = title;
  for (const char *from = title; *from; from++)
    {
      if (*from == '_' && *++from == '\0')
        {
          break;
        }
      *to++ = *from;
    }
  *to = '\0';
  return title;
}

/* The shortcut is a list of key combinations, each a list of modifier names
   with the key's name last. */
static void fill_key(GadNode *node, void *item)
{
  void *shortcut = p_dbusmenu_menuitem_property_get_variant(item, "shortcut");
  if (shortcut == NULL || p_g_variant_n_children(shortcut) == 0)
    {
      return;
    }
  void *combination = p_g_variant_get_child_value(shortcut, 0);
  size_t count = p_g_variant_n_children(combination);
  unsigned mods = 0, key = 0;
  for (size_t i = 0; i < count; i++)
    {
      void *part = p_g_variant_get_child_value(combination, i);
      const char *name = p_g_variant_get_string(part, NULL);
      if (i + 1 == count)
        {
          key = p_gdk_keyval_from_name(name);
        }
      else if (strcmp(name, "Control") == 0)
        {
          mods |= GAD_GDK_CONTROL_MASK;
        }
      else if (strcmp(name, "Shift") == 0)
        {
          mods |= GAD_GDK_SHIFT_MASK;
        }
      else if (strcmp(name, "Alt") == 0)
        {
          mods |= GAD_GDK_MOD1_MASK;
        }
      else if (strcmp(name, "Super") == 0)
        {
          mods |= GAD_GDK_SUPER_MASK;
        }
      p_g_variant_unref(part);
    }
  p_g_variant_unref(combination);
  if (key != 0)
    {
      gad_node_set_accel(node, key, mods);
    }
}

static void send_event(void *item, const char *name)
{
  void *data = p_g_variant_ref_sink(p_g_variant_new_int32(0));
  p_dbusmenu_menuitem_handle_event(item, name, data, 0);
  p_g_variant_unref(data);
}

static void watch(void *item, void (*changed)(void *), void *data)
{
  static const char *const signals[] = { "property-changed", "child-added",
                                         "child-removed", "child-moved" };
  if (p_g_object_get_data(item, "gad-watched") != NULL)
    {
      return;
    }
  p_g_object_set_data(item, "gad-watched", (void *)1);
  for (size_t i = 0; i < sizeof signals / sizeof signals[0]; i++)
    {
      p_g_signal_connect_data(item, signals[i], (void (*)(void))changed, data, NULL, SWAPPED);
    }
}

static int has_submenu(void *item)
{
  const char *children = p_dbusmenu_menuitem_property_get(item, "children-display");
  return children != NULL && strcmp(children, "submenu") == 0;
}

static int is_shown(void *item)
{
  return !p_dbusmenu_menuitem_property_exist(item, "visible")
         || p_dbusmenu_menuitem_property_get_bool(item, "visible");
}

/* The program fills a menu such as History when it is told it opens, and
   rebuilds others then, also ones this walk is inside of: it goes over items it
   holds itself, and the tree is read only afterwards.  Returns opened with the
   menus that have to be told they closed again. */
static GList *open_menus(void *shell, int mode, int depth, GList *opened)
{
  GList *items = p_g_list_copy(p_dbusmenu_menuitem_get_children(shell));
  for (GList *k = items; k; k = k->next)
    {
      p_g_object_ref(k->data);
    }
  for (GList *k = items; k; k = k->next)
    {
      void *item = k->data;
      if (depth < MAX_DEPTH && has_submenu(item) && is_shown(item))
        {
          if (mode == GAD_BUILD_REFRESH
              || (p_dbusmenu_menuitem_get_children(item) == NULL
                  && p_g_object_get_data(item, "gad-probed") == NULL))
            {
              p_g_object_set_data(item, "gad-probed", (void *)1);
              opened = p_g_list_prepend(opened, p_g_object_ref(item));
              send_event(item, "opened");
            }
          opened = open_menus(item, mode, depth + 1, opened);
        }
      p_g_object_unref(item);
    }
  p_g_list_free(items);
  return opened;
}

typedef struct
{
  int dynamic;
  void (*changed)(void *);
  void *data;
} Walk;

static void fill_children(GadNode *parent, void *shell, Walk *walk, int depth)
{
  watch(shell, walk->changed, walk->data);
  for (GList *k = p_dbusmenu_menuitem_get_children(shell); k; k = k->next)
    {
      void *item = k->data;
      if (!is_shown(item))
        {
          watch(item, walk->changed, walk->data);
          continue;
        }
      GadNode *node = gad_node_new();
      if (node == NULL)
        {
          return;
        }
      node->widget = item;
      gad_node_add_child(parent, node);
      const char *type = p_dbusmenu_menuitem_property_get(item, "type");
      if (type != NULL && strcmp(type, "separator") == 0)
        {
          node->separator = 1;
          continue;
        }
      node->title = plain_title(p_dbusmenu_menuitem_property_get(item, "label"));
      node->enabled = !p_dbusmenu_menuitem_property_exist(item, "enabled")
                      || p_dbusmenu_menuitem_property_get_bool(item, "enabled");
      if (p_dbusmenu_menuitem_property_exist(item, "toggle-state"))
        {
          node->state = p_dbusmenu_menuitem_property_get_int(item, "toggle-state") == 1;
        }
      fill_key(node, item);
      if (has_submenu(item) && depth < MAX_DEPTH)
        {
          node->has_submenu = 1;
          walk->dynamic++;
          fill_children(node, item, walk, depth + 1);
        }
      else
        {
          watch(item, walk->changed, walk->data);
        }
    }
}

void gad_dbusmenu_fill(GadNode *parent, void *root, int mode, int *dynamic,
                       void (*changed)(void *data), void *data)
{
  GList *opened = mode == GAD_BUILD_PLAIN ? NULL : open_menus(root, mode, 0, NULL);
  Walk walk = { 0, changed, data };
  fill_children(parent, root, &walk, 0);
  *dynamic = walk.dynamic;
  for (GList *k = opened; k; k = k->next)
    {
      send_event(k->data, "closed");
      p_g_object_unref(k->data);
    }
  p_g_list_free(opened);
}

void gad_dbusmenu_activate(void *item)
{
  send_event(item, "clicked");
}
