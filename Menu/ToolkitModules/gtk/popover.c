/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Reads the menus GTK 3 and GTK 4 draw in popovers.
 *
 * Both make a GtkModelButton for every item as soon as a popover gets its menu
 * model, long before it is opened, and keep its text, sensitivity and check
 * mark right from then on, whatever widget the action belongs to.  GTK 4 has no
 * other way to learn the state of an action in the scope of a window or a
 * widget.  So the buttons are what is read here, and a click is how an item is
 * chosen.  The model adds what the buttons do not tell: the names of the
 * actions, and in GTK 3 the shortcuts. */

#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "header.h"

typedef unsigned long GType;
typedef struct ListNode { void *data; struct ListNode *next, *prev; } ListNode;

#define MAX_DEPTH 16
#define MAX_WIDGET_DEPTH 64
#define MAX_WIDGETS 20000

static GType (*p_g_type_from_name)(const char *);
static int (*p_g_type_check_instance_is_a)(void *, GType);
static void *(*p_g_object_class_find_property)(void *, const char *);
static void (*p_g_object_get)(void *, const char *, ...);
static void (*p_g_object_set)(void *, const char *, ...);
static void *(*p_g_object_get_data)(void *, const char *);
static void (*p_g_object_set_data)(void *, const char *, void *);
static void *(*p_g_object_ref)(void *);
static void (*p_g_object_unref)(void *);
static void (*p_g_signal_emit_by_name)(void *, const char *, ...);
static unsigned (*p_g_signal_lookup)(const char *, GType);
static unsigned long (*p_g_signal_handler_find)(void *, int, unsigned, unsigned, void *, void *, void *);
static unsigned (*p_g_quark_from_string)(const char *);
static void (*p_g_free)(void *);
static void (*p_g_strfreev)(char **);
static const char *(*p_g_dgettext)(const char *, const char *);
static int (*p_g_menu_model_get_n_items)(void *);
static void *(*p_g_menu_model_get_item_attribute_value)(void *, int, const char *, const void *);
static void *(*p_g_menu_model_get_item_link)(void *, int, const char *);
static const char *(*p_g_variant_get_string)(void *, unsigned long *);
static void *(*p_g_variant_new_boolean)(int);
static void (*p_g_variant_unref)(void *);
static char *(*p_g_action_print_detailed_name)(const char *, void *);
static void (*p_g_action_group_change_action_state)(void *, const char *, void *);
static void *(*p_g_application_get_default)(void);

static void *(*p_gtk_menu_button_get_menu_model)(void *);
static void *(*p_gtk_menu_button_get_popover)(void *);
static void *(*p_gtk_stack_get_child_by_name)(void *, const char *);
static void *(*p_gtk_stack_get_visible_child)(void *);
static int (*p_gtk_widget_get_mapped)(void *);
static int (*p_gtk_widget_get_visible)(void *);
static int (*p_gtk_widget_get_sensitive)(void *);
static void *(*p_gtk_widget_get_parent)(void *);
static const char *(*p_gtk_label_get_text)(void *);
static void *(*p_gtk_window_get_focus)(void *);
static void (*p_gtk_window_set_focus)(void *, void *);
static const char *(*p_gtk_actionable_get_action_name)(void *);
static void *(*p_gtk_actionable_get_action_target_value)(void *);
static char **(*p_gtk_application_get_accels_for_action)(void *, const char *);

/* GTK 3 only */
static void (*p_gtk_container_forall)(void *, void (*)(void *, void *), void *);
static ListNode *(*p_g_list_append)(ListNode *, void *);
static void (*p_g_list_free)(ListNode *);
static void *(*p_gtk_menu_button_get_popup)(void *);
static void (*p_gtk_accelerator_parse_3)(const char *, unsigned *, unsigned *);
static void (*p_gtk_button_clicked)(void *);
static void (*p_gtk_widget_hide)(void *);

/* GTK 4 only */
static void *(*p_gtk_widget_get_first_child)(void *);
static void *(*p_gtk_widget_get_next_sibling)(void *);
static int (*p_gtk_accelerator_parse_4)(const char *, unsigned *, unsigned *);
static void (*p_gtk_menu_button_popup)(void *);
static void (*p_gtk_widget_set_visible)(void *, int);

static int gGtk4;

/* ---- small things ---- */

int gad_is_a_name(void *object, const char *type_name)
{
  /* A type nothing has used yet has no name, and so no object either. */
  GType type = object ? p_g_type_from_name(type_name) : 0;
  return type != 0 && p_g_type_check_instance_is_a(object, type);
}

static int has_property(void *object, const char *name)
{
  /* An instance starts with its class. */
  return p_g_object_class_find_property(*(void **)object, name) != NULL;
}

/* The caller frees the copy with free(). */
static char *string_property(void *object, const char *name)
{
  char *value = NULL, *copy;
  if (has_property(object, name))
    {
      p_g_object_get(object, name, &value, NULL);
    }
  copy = value ? strdup(value) : NULL;
  p_g_free(value);
  return copy;
}

static int int_property(void *object, const char *name)
{
  int value = 0;
  if (has_property(object, name))
    {
      p_g_object_get(object, name, &value, NULL);
    }
  return value;
}

/* A borrowed object: whoever has the property keeps it. */
static void *object_property(void *object, const char *name)
{
  void *value = NULL;
  if (has_property(object, name))
    {
      p_g_object_get(object, name, &value, NULL);
    }
  if (value)
    {
      p_g_object_unref(value);
    }
  return value;
}

static void append_cb(void *widget, void *list)
{
  *(ListNode **)list = p_g_list_append(*(ListNode **)list, widget);
}

/* Calls each(child, ctx) in the order of the screen until it returns 1. */
static int each_child(void *widget, int (*each)(void *child, void *ctx), void *ctx)
{
  int stopped = 0;
  if (gGtk4)
    {
      void *next;
      for (void *c = p_gtk_widget_get_first_child(widget); c && !stopped; c = next)
        {
          next = p_gtk_widget_get_next_sibling(c);
          stopped = each(c, ctx);
        }
    }
  else if (gad_is_a_name(widget, "GtkContainer"))
    {
      ListNode *children = NULL;
      p_gtk_container_forall(widget, append_cb, &children);
      for (ListNode *c = children; c && !stopped; c = c->next)
        {
          /* GtkPopoverMenu lists the pages of its stack as children too. */
          if (p_gtk_widget_get_parent(c->data) == widget)
            {
              stopped = each(c->data, ctx);
            }
        }
      p_g_list_free(children);
    }
  return stopped;
}

typedef struct
{
  const char *type;
  int depth;
  void *found;
} Search;

static int find_type_cb(void *widget, void *ctx)
{
  Search *s = ctx;
  if (gad_is_a_name(widget, s->type))
    {
      s->found = widget;
      return 1;
    }
  if (s->depth > 0)
    {
      s->depth--;
      each_child(widget, find_type_cb, s);
      s->depth++;
    }
  return s->found != NULL;
}

static void *find_type(void *widget, const char *type, int depth)
{
  Search s = { type, depth, NULL };
  each_child(widget, find_type_cb, &s);
  return s.found;
}

static void *ancestor(void *widget, const char *type)
{
  void *w = p_gtk_widget_get_parent(widget);
  while (w && !gad_is_a_name(w, type))
    {
      w = p_gtk_widget_get_parent(w);
    }
  return w;
}

static int has_handler(void *object, const char *signal, const char *detail)
{
  enum { MATCH_ID = 1, MATCH_DETAIL = 2 };
  unsigned id = p_g_signal_lookup(signal, **(GType **)object);
  return id && p_g_signal_handler_find(object, MATCH_ID | (detail ? MATCH_DETAIL : 0), id,
                                       detail ? p_g_quark_from_string(detail) : 0,
                                       NULL, NULL, NULL) != 0;
}

/* ---- the model ---- */

static char *string_attribute(void *model, int i, const char *name)
{
  void *v = p_g_menu_model_get_item_attribute_value(model, i, name, "s");
  char *copy = NULL;
  if (v)
    {
      copy = strdup(p_g_variant_get_string(v, NULL));
      p_g_variant_unref(v);
    }
  return copy;
}

static char *detailed_name(const char *action, void *target)
{
  char *name = p_g_action_print_detailed_name(action, target);
  char *copy = name ? strdup(name) : NULL;
  p_g_free(name);
  return copy;
}

/* Tells the program that a submenu is open or closed. */
static void set_submenu_open(void *window, const char *action, int open)
{
  void *group = NULL;
  if (strncmp(action, "app.", 4) == 0)
    {
      group = p_g_application_get_default();
    }
  else if (strncmp(action, "win.", 4) == 0 && gad_is_a_name(window, "GActionGroup"))
    {
      group = window;
    }
  if (group)
    {
      p_g_action_group_change_action_state(group, action + 4, p_g_variant_new_boolean(open));
    }
}

/* A submenu with a "submenu-action" has its items only while it is open.  It is
   opened once and stays open for the program, so that the items are kept
   right; every use of the menu bar closes and opens it, so that a list made for
   each use is made again. */
static void ask_for_items(void *submenu, const char *action, void *window, int mode)
{
  int asked = p_g_object_get_data(submenu, "gad-asked") != NULL;
  if (mode == GAD_BUILD_PLAIN || (asked && mode != GAD_BUILD_REFRESH))
    {
      return;
    }
  if (asked)
    {
      set_submenu_open(window, action, 0);
    }
  p_g_object_set_data(submenu, "gad-asked", (void *)1);
  set_submenu_open(window, action, 1);
}

static void read_model(GadModelList *list, void *model, void *window, int mode, int *dynamic,
                       int depth)
{
  int n = model && depth <= MAX_DEPTH ? p_g_menu_model_get_n_items(model) : 0;
  for (int i = 0; i < n; i++)
    {
      static const char *const links[] = { "section", "submenu" };
      char *label = string_attribute(model, i, "label");
      GadModelItem *item = label ? gad_model_list_add(list) : NULL;
      if (item)
        {
          void *target = p_g_menu_model_get_item_attribute_value(model, i, "target", NULL);
          item->label = gad_strip_mnemonic(label);
          item->action = string_attribute(model, i, "action");
          item->accel = string_attribute(model, i, "accel");
          item->detailed = item->action ? detailed_name(item->action, target) : NULL;
          if (target)
            {
              p_g_variant_unref(target);
            }
        }
      free(label);
      for (int l = 0; l < 2; l++)
        {
          void *link = p_g_menu_model_get_item_link(model, i, links[l]);
          if (link)
            {
              char *action = string_attribute(model, i, "submenu-action");
              if (action)
                {
                  ask_for_items(link, action, window, mode);
                  ++*dynamic;
                }
              free(action);
              read_model(list, link, window, mode, dynamic, depth + 1);
              p_g_object_unref(link);
            }
        }
    }
}

/* ---- items ---- */

/* The stack pages a submenu was reached through, for the button that goes back. */
typedef struct Page
{
  void *widget;
  const struct Page *from;
} Page;

typedef struct
{
  GadNode *parent;
  GadModelList *model;
  int depth;
  const Page *page;
  char **is_help;   /* filled for the items at the top of a menu, or NULL */
  int wants_separator;
  char *heading;    /* waits for an item below it, which may be a custom widget */
} Walk;

static void set_accel(GadNode *node, const char *accel)
{
  unsigned key = 0, mods = 0;
  if (gGtk4)
    {
      p_gtk_accelerator_parse_4(accel, &key, &mods);
    }
  else
    {
      p_gtk_accelerator_parse_3(accel, &key, &mods);
    }
  if (key != 0)
    {
      gad_node_set_accel(node, key, mods);
    }
}

static void fill_shortcut(GadNode *node, void *button, const GadModelItem *known,
                          const char *detailed)
{
  char *accel = string_property(button, "accel");
  void *application = p_g_application_get_default();
  if (accel && accel[0])
    {
      set_accel(node, accel);
    }
  else if (known && known->accel)
    {
      set_accel(node, known->accel);
    }
  else if (detailed && p_gtk_application_get_accels_for_action
           && gad_is_a_name(application, "GtkApplication"))
    {
      char **accels = p_gtk_application_get_accels_for_action(application, detailed);
      if (accels && accels[0])
        {
          set_accel(node, accels[0]);
        }
      p_g_strfreev(accels);
    }
  free(accel);
}

static int walk_widget(void *widget, void *ctx);

static void append_node(Walk *w, GadNode *node, int is_help)
{
  if (node == NULL)
    {
      return;
    }
  if (w->is_help)
    {
      char *grown = realloc(*w->is_help, (size_t)w->parent->nchildren + 1);
      if (grown == NULL)
        {
          gad_node_free(node);
          return;
        }
      *w->is_help = grown;
      grown[w->parent->nchildren] = (char)is_help;
    }
  gad_node_add_child(w->parent, node);
}

static void append_item(Walk *w, GadNode *node, int is_help)
{
  if (w->wants_separator && w->parent->nchildren)
    {
      GadNode *separator = gad_node_new();
      if (separator)
        {
          separator->separator = 1;
        }
      append_node(w, separator, 0);
    }
  if (w->heading)
    {
      GadNode *heading = gad_node_new();
      if (heading)
        {
          heading->title = w->heading;
          w->heading = NULL;
        }
      append_node(w, heading, 0);
    }
  w->wants_separator = 0;
  append_node(w, node, is_help);
}

static void fill_submenu(Walk *w, GadNode *node, void *content, const Page *page)
{
  Walk below = *w;
  below.parent = node;
  below.depth = w->depth + 1;
  below.page = page;
  below.is_help = NULL;
  below.wants_separator = 0;
  below.heading = NULL;
  node->has_submenu = 1;
  if (content && below.depth <= MAX_DEPTH)
    {
      each_child(content, walk_widget, &below);
    }
  free(below.heading);
}

static void walk_button(void *button, Walk *w)
{
  char *text = string_property(button, "text");
  char *page_name = string_property(button, "menu-name");
  void *popover = object_property(button, "popover");
  void *stack = page_name ? ancestor(button, "GtkStack") : NULL;
  Page page = { stack ? p_gtk_stack_get_child_by_name(stack, page_name) : NULL, w->page };
  int goes_back = 0;

  for (const Page *p = w->page; p; p = p->from)
    {
      goes_back = goes_back || (page.widget && p->widget == page.widget);
    }
  if (text && text[0] && !goes_back)
    {
      GadNode *node = gad_node_new();
      const GadModelItem *known = gad_model_list_find(w->model, text);
      const char *own_action = p_gtk_actionable_get_action_name(button);
      const char *action = known ? known->action : own_action;
      if (node == NULL)
        {
          goto done;
        }
      node->title = strdup(text);
      node->enabled = p_gtk_widget_get_sensitive(button);
      if (popover || page.widget)
        {
          fill_submenu(w, node, popover ? popover : page.widget, &page);
        }
      else
        {
          char *own_detailed = !known && own_action
            ? detailed_name(own_action, p_gtk_actionable_get_action_target_value(button)) : NULL;
          node->state = int_property(button, "active") ? 1 : 0;
          node->widget = button;
          fill_shortcut(node, button, known, known ? known->detailed : own_detailed);
          free(own_detailed);
        }
      append_item(w, node, gad_action_is_help(action));
    }
done:
  free(text);
  free(page_name);
}

/* A label right in a section names it: "Result Format" above its choices. */
static int is_heading(void *label)
{
  void *box = p_gtk_widget_get_parent(label);
  void *section = box ? p_gtk_widget_get_parent(box) : NULL;
  return section && gad_is_a_name(section, "GtkMenuSectionBox");
}

static int walk_widget(void *widget, void *ctx)
{
  Walk *w = ctx;
  if (!p_gtk_widget_get_visible(widget))
    {
      return 0;
    }
  if (gad_is_a_name(widget, "GtkModelButton"))
    {
      walk_button(widget, w);
    }
  else if (gad_is_a_name(widget, "GtkSeparator"))
    {
      w->wants_separator = 1;
      free(w->heading);
      w->heading = NULL;
    }
  else if (gad_is_a_name(widget, "GtkLabel"))
    {
      const char *text = is_heading(widget) ? p_gtk_label_get_text(widget) : NULL;
      if (text && text[0])
        {
          free(w->heading);
          w->heading = strdup(text);
        }
    }
  else if (gad_is_a_name(widget, "GtkStack"))
    {
      /* The other pages are the submenus. */
      void *first = p_gtk_stack_get_child_by_name(widget, "main");
      Page page = { first ? first : p_gtk_stack_get_visible_child(widget), w->page };
      if (page.widget)
        {
          const Page *before = w->page;
          w->page = &page;
          each_child(page.widget, walk_widget, w);
          w->page = before;
        }
    }
  else
    {
      each_child(widget, walk_widget, w);
    }
  return 0;
}

/* The items of a popover become the children of parent. */
static void fill_from_popover(GadNode *parent, void *popover, GadModelList *model, char **is_help)
{
  Walk w = { parent, model, 0, NULL, is_help, 0, NULL };
  each_child(popover, walk_widget, &w);
  free(w.heading);
}

void gad_popover_activate(void *button)
{
  p_g_signal_emit_by_name(button, "clicked");
}

/* ---- menu buttons ---- */

typedef struct
{
  int in_header;
  int depth;
  int budget;
  int (*found)(void *button, void *ctx);
  void *ctx;
} ButtonSearch;

static int search_buttons(void *widget, void *ctx)
{
  ButtonSearch *s = ctx;
  int stop = 0, before = s->in_header;
  if (s->budget-- <= 0 || s->depth > MAX_WIDGET_DEPTH || !p_gtk_widget_get_mapped(widget))
    {
      return 0;
    }
  if (gad_is_a_name(widget, "GtkMenuButton"))
    {
      return s->in_header ? s->found(widget, s->ctx) : 0;
    }
  s->in_header = before || gad_is_a_name(widget, "GtkHeaderBar")
                 || gad_is_a_name(widget, "AdwHeaderBar") || gad_is_a_name(widget, "HdyHeaderBar");
  s->depth++;
  stop = each_child(widget, search_buttons, s);
  s->depth--;
  s->in_header = before;
  return stop;
}

static void each_header_button(void *window, int (*found)(void *, void *), void *ctx)
{
  ButtonSearch s = { 0, 0, MAX_WIDGETS, found, ctx };
  each_child(window, search_buttons, &s);
}

static void *button_popover(void *button)
{
  return p_gtk_menu_button_get_popover(button);
}

static void *button_gtk_menu(void *button)
{
  return p_gtk_menu_button_get_popup ? p_gtk_menu_button_get_popup(button) : NULL;
}

/* Whether the button may get its menu only when it is pressed (GTK 4 has
   gtk_menu_button_set_create_popup_func). */
static int may_make_menu(void *button)
{
  return button_popover(button) == NULL && button_gtk_menu(button) == NULL
         && p_gtk_menu_button_get_menu_model(button) == NULL;
}

/* Whether the program looks when the menu is opened, to fill it then. */
static int is_watched(void *button)
{
  void *popover = button_popover(button);
  if (p_g_object_get_data(button, "gad-made"))
    {
      return 1;
    }
  if (popover == NULL
      || (p_gtk_menu_button_get_menu_model(button) == NULL
          && !gad_is_a_name(popover, "GtkPopoverMenu")))
    {
      return 0;
    }
  return has_handler(button, "notify", "active") || has_handler(popover, "show", NULL)
         || has_handler(popover, "notify", "visible")
         || (gGtk4 ? has_handler(popover, "map", NULL)
                   : (has_handler(button, "toggled", NULL) || has_handler(button, "clicked", NULL)));
}

/* Opens the menu and closes it at once.  The program does what it does for a
   click, and nothing is drawn: GTK draws from its main loop only.  Opening
   moves the keyboard focus, which has to be back where it was. */
static void open_and_close(void *button, void *window)
{
  void *focus = p_gtk_window_get_focus(window);
  void *popover;
  if (focus)
    {
      p_g_object_ref(focus);
    }
  if (gGtk4)
    {
      p_gtk_menu_button_popup(button);
    }
  else
    {
      p_gtk_button_clicked(button);
    }
  popover = button_popover(button);
  if (popover && gGtk4)
    {
      p_gtk_widget_set_visible(popover, 0);
    }
  else if (popover)
    {
      /* gtk_popover_popdown would fade it out before everyone's eyes. */
      p_gtk_widget_hide(popover);
    }
  if (int_property(button, "active"))
    {
      p_g_object_set(button, "active", 0, NULL);
    }
  p_gtk_window_set_focus(window, focus);
  if (focus)
    {
      p_g_object_unref(focus);
    }
}

static int is_open(void *button)
{
  void *popover = button_popover(button);
  return int_property(button, "active") || (popover && p_gtk_widget_get_visible(popover));
}

typedef struct
{
  void *window;
  int mode;
  int *dynamic;
  GadFillGtkMenu fill_gtk_menu;
  GadHeaderMenu *menus;
  int count;
  char *help_title;   /* what the program calls its help */
} HeaderBuild;

static int is_main_menu(void *button, const GadModelList *model)
{
  static const char *const names[] = { "open-menu-symbolic", "open-menu" };
  void *image = gGtk4 ? NULL : find_type(button, "GtkImage", 4);
  char *icon = string_property(image ? image : button, "icon-name");
  int is_main = int_property(button, "primary");
  for (int i = 0; i < 2; i++)
    {
      is_main = is_main || (icon && strcmp(icon, names[i]) == 0);
    }
  for (int i = 0; i < model->count; i++)
    {
      is_main = is_main || gad_action_is_about(model->items[i].action);
    }
  free(icon);
  return is_main;
}

static char *button_title(void *button)
{
  char *tooltip = string_property(button, "tooltip-text");
  char *label = string_property(button, "label");
  char *title;
  if (label == NULL)
    {
      void *widget = find_type(button, "GtkLabel", 4);
      const char *text = widget ? p_gtk_label_get_text(widget) : NULL;
      label = text ? strdup(text) : NULL;
    }
  title = gad_header_title(tooltip, label);
  free(tooltip);
  free(label);
  return title;
}

static int add_button(void *button, void *ctx)
{
  HeaderBuild *b = ctx;
  int makes = may_make_menu(button);
  int asked = p_g_object_get_data(button, "gad-asked") != NULL;
  int watched = is_watched(button);
  GadHeaderMenu entry = { NULL, 0, NULL, NULL }, *grown;
  GadModelList model = { NULL, 0, 0 };
  void *popover, *gtk_menu;

  if ((makes || watched) && p_gtk_widget_get_sensitive(button) && !is_open(button)
      && ((b->mode == GAD_BUILD_PROBE && !asked) || (b->mode == GAD_BUILD_REFRESH && watched)))
    {
      p_g_object_set_data(button, "gad-asked", (void *)1);
      open_and_close(button, b->window);
      if (makes && !may_make_menu(button))
        {
          p_g_object_set_data(button, "gad-made", (void *)1);
        }
    }
  popover = button_popover(button);
  gtk_menu = button_gtk_menu(button);
  entry.menu = popover || gtk_menu ? gad_node_new() : NULL;
  if (entry.menu == NULL)
    {
      return 0;
    }
  read_model(&model, p_gtk_menu_button_get_menu_model(button), b->window, b->mode, b->dynamic, 0);
  if (popover)
    {
      fill_from_popover(entry.menu, popover, &model, &entry.is_help);
    }
  else
    {
      b->fill_gtk_menu(entry.menu, gtk_menu);
    }
  if (entry.menu->nchildren && is_watched(button))
    {
      ++*b->dynamic;
    }
  grown = entry.menu->nchildren
    ? realloc(b->menus, sizeof *grown * (size_t)(b->count + 1)) : NULL;
  if (grown)
    {
      entry.primary = is_main_menu(button, &model);
      entry.title = button_title(button);
      b->menus = grown;
      b->menus[b->count++] = entry;
      for (int i = 0; entry.primary && b->help_title == NULL && i < model.count; i++)
        {
          const char *dot = model.items[i].action ? strrchr(model.items[i].action, '.') : NULL;
          if (dot && strcmp(dot, ".help") == 0)
            {
              b->help_title = strdup(model.items[i].label);
            }
        }
    }
  else
    {
      gad_node_free(entry.menu);
      free(entry.is_help);
    }
  gad_model_list_clear(&model);
  return 0;
}

static int has_menu(void *button, void *found)
{
  void *popover = button_popover(button);
  if (may_make_menu(button) ? p_g_object_get_data(button, "gad-asked") == NULL
      : (button_gtk_menu(button) || (popover && find_type(popover, "GtkModelButton", MAX_WIDGET_DEPTH))))
    {
      *(int *)found = 1;
    }
  return *(int *)found;
}

int gad_header_has_menus(void *window)
{
  int found = 0;
  each_header_button(window, has_menu, &found);
  return found;
}

GadNode *gad_header_build(void *window, int mode, int *dynamic, GadFillGtkMenu fill_gtk_menu)
{
  HeaderBuild b = { window, mode, dynamic, fill_gtk_menu, NULL, 0, NULL };
  const char *domain = gGtk4 ? "gtk40" : "gtk30";
  char *own_help = NULL;
  GadNode *bar;
  *dynamic = 0;
  each_header_button(window, add_button, &b);
  if (b.help_title == NULL)
    {
      own_help = gad_strip_mnemonic(p_g_dgettext(domain, "_Help"));
    }
  bar = gad_header_bar(b.menus, b.count, p_g_dgettext(domain, "File"),
                       b.help_title ? b.help_title : own_help);
  free(b.menus);
  free(b.help_title);
  free(own_help);
  return bar;
}

/* ---- the menu bar of GTK 4 ---- */

static int add_bar_item(void *item, void *ctx)
{
  Walk *w = ctx;
  void *label = find_type(item, "GtkLabel", 1);
  void *popover = find_type(item, "GtkPopoverMenu", 1);
  const char *text = label ? p_gtk_label_get_text(label) : NULL;
  GadNode *node = text && popover ? gad_node_new() : NULL;
  if (node)
    {
      node->title = strdup(text);
      node->enabled = p_gtk_widget_get_sensitive(item);
      gad_model_list_find(w->model, text);
      fill_submenu(w, node, popover, NULL);
      gad_node_add_child(w->parent, node);
    }
  return 0;
}

GadNode *gad_popover_bar_build(void *bar, void *model, void *window, int mode, int *dynamic)
{
  GadNode *root = gad_node_new();
  GadModelList list = { NULL, 0, 0 };
  Walk w = { root, &list, 0, NULL, NULL, 0, NULL };
  *dynamic = 0;
  if (root)
    {
      read_model(&list, model, window, mode, dynamic, 0);
      each_child(bar, add_bar_item, &w);
      gad_model_list_clear(&list);
    }
  return root;
}

/* ---- start ---- */

int gad_popover_init(void)
{
  unsigned (*majorVersion)(void);
  const char *missing = NULL;
#define NEED(var, name) do { *(void **)&(var) = dlsym(RTLD_DEFAULT, name); \
  if ((var) == NULL) { missing = name; } } while (0)
#define LOAD(name) NEED(p_##name, #name)
  /* GTK 2 lacks it, and so the menu buttons too. */
  *(void **)&majorVersion = dlsym(RTLD_DEFAULT, "gtk_get_major_version");
  if (majorVersion == NULL)
    {
      return 0;
    }
  gGtk4 = majorVersion() == 4;
  LOAD(g_type_from_name);
  LOAD(g_type_check_instance_is_a);
  LOAD(g_object_class_find_property);
  LOAD(g_object_get);
  LOAD(g_object_set);
  LOAD(g_object_get_data);
  LOAD(g_object_set_data);
  LOAD(g_object_ref);
  LOAD(g_object_unref);
  LOAD(g_signal_emit_by_name);
  LOAD(g_signal_lookup);
  LOAD(g_signal_handler_find);
  LOAD(g_quark_from_string);
  LOAD(g_free);
  LOAD(g_strfreev);
  LOAD(g_dgettext);
  LOAD(g_menu_model_get_n_items);
  LOAD(g_menu_model_get_item_attribute_value);
  LOAD(g_menu_model_get_item_link);
  LOAD(g_variant_get_string);
  LOAD(g_variant_new_boolean);
  LOAD(g_variant_unref);
  LOAD(g_action_print_detailed_name);
  LOAD(g_action_group_change_action_state);
  LOAD(g_application_get_default);
  LOAD(gtk_menu_button_get_menu_model);
  LOAD(gtk_menu_button_get_popover);
  LOAD(gtk_stack_get_child_by_name);
  LOAD(gtk_stack_get_visible_child);
  LOAD(gtk_widget_get_mapped);
  LOAD(gtk_widget_get_visible);
  LOAD(gtk_widget_get_sensitive);
  LOAD(gtk_widget_get_parent);
  LOAD(gtk_label_get_text);
  LOAD(gtk_window_get_focus);
  LOAD(gtk_window_set_focus);
  LOAD(gtk_actionable_get_action_name);
  LOAD(gtk_actionable_get_action_target_value);
  LOAD(gtk_application_get_accels_for_action);
  if (gGtk4)
    {
      LOAD(gtk_widget_get_first_child);
      LOAD(gtk_widget_get_next_sibling);
      LOAD(gtk_widget_set_visible);
      LOAD(gtk_menu_button_popup);
      NEED(p_gtk_accelerator_parse_4, "gtk_accelerator_parse");
    }
  else
    {
      LOAD(gtk_container_forall);
      LOAD(g_list_append);
      LOAD(g_list_free);
      LOAD(gtk_menu_button_get_popup);
      LOAD(gtk_button_clicked);
      LOAD(gtk_widget_hide);
      NEED(p_gtk_accelerator_parse_3, "gtk_accelerator_parse");
    }
  if (missing)
    {
      fprintf(stderr, "appmenu-do: no header bar menus, GTK lacks %s\n", missing);
      return 0;
    }
  return 1;
}
