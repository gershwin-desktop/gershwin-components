/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The menus behind the menu buttons of a header bar, and the popovers GTK 3
 * and GTK 4 draw menus with.  Shared by the GTK 3 module and the GTK 4 one. */

#ifndef GAD_HEADER_H
#define GAD_HEADER_H

#include "gad.h"

/* ---- headerrules.c: pure, unit tested without GTK ---- */

/* What a menu model says of one item.  The model is read in the order the menu
   is drawn, a submenu before its items. */
typedef struct
{
  char *label;          /* as drawn, without mnemonic */
  char *action;         /* "win.save" or NULL */
  char *detailed;       /* with the target, "win.sort::name", or NULL */
  char *accel;          /* "<Control>s" or NULL */
} GadModelItem;

typedef struct
{
  GadModelItem *items;
  int count;
  int next;             /* where gad_model_list_find looks first */
} GadModelList;

GadModelItem *gad_model_list_add(GadModelList *list);
void gad_model_list_clear(GadModelList *list);
/* The next item drawn as label, or NULL.  Items are asked for in the order they
   are drawn, so two of the same name are told apart. */
const GadModelItem *gad_model_list_find(GadModelList *list, const char *label);

/* "_File" is File; "__" is a literal underscore. */
char *gad_strip_mnemonic(const char *label);

/* One menu button of a header bar. */
typedef struct
{
  char *title;          /* NULL when the program gives it no name */
  int primary;          /* the main menu of the window */
  GadNode *menu;        /* its items are the children */
  char *is_help;        /* for each child whether it goes to Help, or NULL */
} GadHeaderMenu;

int gad_action_is_help(const char *action);
int gad_action_is_about(const char *action);
/* The name of a menu button: its tooltip, or its label when the tooltip is
   missing or a sentence.  The caller frees it. */
char *gad_header_title(const char *tooltip, const char *label);
/* Makes the menu bar out of the menus and frees them; the rule is in the
   README.  NULL when there are no items. */
GadNode *gad_header_bar(GadHeaderMenu *menus, int count,
                        const char *file_title, const char *help_title);

/* ---- popover.c ---- */

/* Finds the functions of the GTK that is loaded.  Returns 0 when it is too old
   to have menu buttons. */
int gad_popover_init(void);
/* The widget that is a menu button's menu when it is no popover (GTK 3). */
typedef void (*GadFillGtkMenu)(GadNode *parent, void *gtk_menu);

int gad_is_a_name(void *object, const char *type_name);
/* Whether a mapped menu button with a menu stands in a header bar of window. */
int gad_header_has_menus(void *window);
GadNode *gad_header_build(void *window, int mode, int *dynamic, GadFillGtkMenu fill_gtk_menu);
/* The menus of a GtkPopoverMenuBar (GTK 4). */
GadNode *gad_popover_bar_build(void *bar, void *model, void *window, int mode, int *dynamic);
/* Does what a click on the item of a popover does. */
void gad_popover_activate(void *button);

#endif
