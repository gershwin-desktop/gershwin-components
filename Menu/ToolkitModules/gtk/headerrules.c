/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Which menus the bar of a window with a header bar has, and what they are
 * called.  No GTK here. */

#include <stdlib.h>
#include <string.h>
#include "header.h"

/* A tooltip longer than this explains the button instead of naming it. */
#define MAX_TITLE_CHARACTERS 24

GadModelItem *gad_model_list_add(GadModelList *list)
{
  GadModelItem *grown = realloc(list->items, sizeof *grown * (size_t)(list->count + 1));
  if (grown == NULL)
    {
      return NULL;
    }
  list->items = grown;
  memset(&grown[list->count], 0, sizeof *grown);
  return &grown[list->count++];
}

void gad_model_list_clear(GadModelList *list)
{
  for (int i = 0; i < list->count; i++)
    {
      free(list->items[i].label);
      free(list->items[i].action);
      free(list->items[i].detailed);
      free(list->items[i].accel);
    }
  free(list->items);
  memset(list, 0, sizeof *list);
}

const GadModelItem *gad_model_list_find(GadModelList *list, const char *label)
{
  for (int i = list->next; i < list->count; i++)
    {
      if (list->items[i].label && strcmp(list->items[i].label, label) == 0)
        {
          list->next = i + 1;
          return &list->items[i];
        }
    }
  return NULL;
}

char *gad_strip_mnemonic(const char *label)
{
  char *out = malloc(strlen(label) + 1);
  size_t o = 0;
  if (out == NULL)
    {
      return NULL;
    }
  for (const char *c = label; *c; c++)
    {
      if (*c == '_')
        {
          if (c[1] != '_')
            {
              continue;
            }
          c++;
        }
      out[o++] = *c;
    }
  out[o] = '\0';
  return out;
}

static const char *action_name(const char *action)
{
  const char *dot = action ? strrchr(action, '.') : NULL;
  return dot ? dot + 1 : action;
}

int gad_action_is_about(const char *action)
{
  const char *name = action_name(action);
  return name && strstr(name, "about") != NULL;
}

int gad_action_is_help(const char *action)
{
  const char *name = action_name(action);
  return name && (strstr(name, "about") || strstr(name, "help") || strstr(name, "shortcuts"));
}

static size_t characters(const char *text)
{
  size_t n = 0;
  for (const char *c = text; *c; c++)
    {
      n += ((unsigned char)*c & 0xc0) != 0x80;
    }
  return n;
}

char *gad_header_title(const char *tooltip, const char *label)
{
  int has_tooltip = tooltip && tooltip[0];
  int has_label = label && label[0];
  if (has_tooltip && (!has_label || characters(tooltip) <= MAX_TITLE_CHARACTERS))
    {
      return strdup(tooltip);
    }
  return has_label ? gad_strip_mnemonic(label) : NULL;
}

/* Sorting items away must leave no separator at an edge or next to another. */
static void add_separator(GadNode *menu)
{
  GadNode *separator;
  if (menu->nchildren == 0 || menu->children[menu->nchildren - 1]->separator)
    {
      return;
    }
  separator = gad_node_new();
  if (separator)
    {
      separator->separator = 1;
      gad_node_add_child(menu, separator);
    }
}

static GadNode *new_menu(const char *title)
{
  GadNode *menu = gad_node_new();
  if (menu)
    {
      menu->title = strdup(title);
      menu->enabled = 1;
      menu->has_submenu = 1;
    }
  return menu;
}

static void add_menu(GadNode *bar, GadNode *menu)
{
  if (menu->nchildren && menu->children[menu->nchildren - 1]->separator)
    {
      gad_node_free(menu->children[--menu->nchildren]);
    }
  if (menu->nchildren)
    {
      gad_node_add_child(bar, menu);
    }
  else
    {
      gad_node_free(menu);
    }
}

/* Moves the items of from into menu, and those about help into help. */
static void sort_items(GadHeaderMenu *from, GadNode *menu, GadNode *help)
{
  GadNode *source = from->menu;
  add_separator(menu);
  add_separator(help);
  for (int i = 0; i < source->nchildren; i++)
    {
      GadNode *item = source->children[i];
      if (item->separator)
        {
          add_separator(menu);
          add_separator(help);
          gad_node_free(item);
        }
      else
        {
          gad_node_add_child(from->is_help && from->is_help[i] ? help : menu, item);
        }
    }
  source->nchildren = 0;
}

GadNode *gad_header_bar(GadHeaderMenu *menus, int count,
                        const char *file_title, const char *help_title)
{
  GadNode *file = new_menu(file_title);
  GadNode *help = new_menu(help_title);
  GadNode *others = gad_node_new();
  GadNode *bar = gad_node_new();
  int complete = file && help && others && bar;

  for (int m = 0; m < count; m++)
    {
      if (complete)
        {
          if (menus[m].primary || menus[m].title == NULL)
            {
              sort_items(&menus[m], file, help);
            }
          else
            {
              GadNode *own = new_menu(menus[m].title);
              if (own)
                {
                  free(menus[m].is_help);
                  menus[m].is_help = NULL;
                  sort_items(&menus[m], own, help);
                  add_menu(others, own);
                }
            }
        }
      free(menus[m].title);
      free(menus[m].is_help);
      gad_node_free(menus[m].menu);
    }
  if (!complete)
    {
      gad_node_free(file);
      gad_node_free(help);
      gad_node_free(others);
      gad_node_free(bar);
      return NULL;
    }
  add_menu(bar, file);
  for (int i = 0; i < others->nchildren; i++)
    {
      gad_node_add_child(bar, others->children[i]);
    }
  others->nchildren = 0;
  gad_node_free(others);
  add_menu(bar, help);
  if (bar->nchildren == 0)
    {
      gad_node_free(bar);
      return NULL;
    }
  return bar;
}
