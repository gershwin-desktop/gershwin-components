/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The desktop's open and save panels in place of the file dialogs of GTK 2, 3
 * and 4.  Like the menu code it is built without GTK headers and calls the
 * loaded GTK by symbol name.
 *
 * The class handler of the "show" signal is replaced for GtkFileChooserDialog
 * (and GtkFileSelection of GTK 2).  Every way a program has to put such a
 * dialog on screen (gtk_widget_show, gtk_window_present, gtk_dialog_run, and
 * GtkFileChooserNative or GtkFileDialog, which fall back to the dialog when no
 * portal answers) goes through it.  When the panel server takes the request
 * the dialog is never shown; the panel's answer is set on the dialog and its
 * accept or cancel button is clicked, so the program's own code runs as if the
 * user had used the dialog.  When the server cannot be reached the dialog is
 * shown as always. */

#define _GNU_SOURCE
#include <dlfcn.h>
#include <libgen.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "chooser.h"
#include "gad.h"
#include "header.h"
#include "panelclient.h"

typedef unsigned long GType;
typedef int gboolean;
typedef struct _GSList
{
  void *data;
  struct _GSList *next;
} GSList;
typedef struct _GList
{
  void *data;
  struct _GList *next, *prev;
} GList;

enum
{
  RESPONSE_REJECT = -2,
  RESPONSE_ACCEPT = -3,
  RESPONSE_DELETE_EVENT = -4,
  RESPONSE_OK = -5,
  RESPONSE_CANCEL = -6,
  RESPONSE_CLOSE = -7,
  RESPONSE_YES = -8,
  RESPONSE_NO = -9,
  RESPONSE_APPLY = -10
};

/* GtkFileChooserAction; GTK 4 dropped the last one. */
enum
{
  ACTION_OPEN,
  ACTION_SAVE,
  ACTION_SELECT_FOLDER,
  ACTION_CREATE_FOLDER
};

/* How long the program may wait for the panel server before its own dialog
   comes up instead. */
#define SERVER_TIMEOUT_MS 200
/* GTK selects files of another folder only once it has read that folder. */
#define POLL_INTERVAL_MS 25
#define PREPARE_INTERVAL_MS 10
#define PREPARE_LIMIT 20
#define POLL_LIMIT 120
#define RESELECT_POLLS 8

static int gMajor;
static int gDebug;
#define TRACE(...)                                                                                 \
  do                                                                                               \
    {                                                                                              \
      if (gDebug)                                                                                  \
        {                                                                                          \
          fprintf(stderr, "gad-chooser: " __VA_ARGS__);                                            \
        }                                                                                          \
    }                                                                                              \
  while (0)

/* GLib, GObject, GIO */
static void *(*p_g_type_class_ref)(GType);
static GType (*p_g_type_from_name)(const char *);
static gboolean (*p_g_type_check_instance_is_a)(void *, GType);
static void (*p_g_signal_override_class_handler)(const char *, GType, void (*)(void));
static void (*p_g_signal_chain_from_overridden_handler)(void *, ...);
static unsigned long (*p_g_signal_connect_data)(void *, const char *, void (*)(void), void *,
                                                void *, int);
static void (*p_g_signal_handler_disconnect)(void *, unsigned long);
static int (*p_g_signal_handler_is_connected)(void *, unsigned long);
static unsigned (*p_g_quark_from_static_string)(const char *);
static void *(*p_g_type_get_qdata)(GType, unsigned);
static void (*p_g_type_set_qdata)(GType, unsigned, void *);
static void (*p_g_signal_emit_by_name)(void *, const char *, ...);
static void *(*p_g_object_get_data)(void *, const char *);
static void (*p_g_object_set_data)(void *, const char *, void *);
static void *(*p_g_object_ref)(void *);
static void (*p_g_object_unref)(void *);
static unsigned (*p_g_idle_add)(int (*)(void *), void *);
static unsigned (*p_g_timeout_add)(unsigned, int (*)(void *), void *);
static void (*p_g_free)(void *);
static void (*p_g_slist_free)(GSList *);
static void (*p_g_list_free)(GList *);
static void (*p_g_strfreev)(char **);
static unsigned long (*p_g_variant_n_children)(void *);
static void *(*p_g_variant_get_child_value)(void *, unsigned long);
static const char *(*p_g_variant_get_string)(void *, unsigned long *);
static unsigned (*p_g_variant_get_uint32)(void *);
static void *(*p_g_variant_ref_sink)(void *);
static void (*p_g_variant_unref)(void *);
static void *(*p_g_file_new_for_path)(const char *);
static char *(*p_g_file_get_path)(void *);
static unsigned (*p_g_list_model_get_n_items)(void *);
static void *(*p_g_list_model_get_item)(void *, unsigned);

/* GTK, all versions */
static GType (*p_gtk_file_chooser_dialog_get_type)(void);
static GType (*p_gtk_message_dialog_get_type)(void);
static GType (*p_gtk_button_get_type)(void);
static void *(*p_gtk_widget_get_toplevel)(void *); /* GTK 2 and 3 */
static void *(*p_gtk_widget_get_root)(void *);     /* GTK 4 */
static void *(*p_gtk_widget_get_first_child)(void *);
static void *(*p_gtk_widget_get_next_sibling)(void *);
static void (*p_gtk_window_set_focus)(void *, void *);

static const char *(*p_gtk_window_get_title)(void *);
static void *(*p_gtk_window_get_transient_for)(void *);
static gboolean (*p_gtk_window_is_active)(void *);
static void (*p_gtk_dialog_response)(void *, int);
static void (*p_gtk_widget_show)(void *);
static void (*p_gtk_widget_realize)(void *);
static gboolean (*p_gtk_widget_get_realized)(void *);
static void *(*p_gtk_dialog_get_widget_for_response)(void *, int);
static gboolean (*p_gtk_widget_get_sensitive)(void *);
static const char *(*p_gtk_button_get_label)(void *);
static int (*p_gtk_file_chooser_get_action)(void *);
static gboolean (*p_gtk_file_chooser_get_select_multiple)(void *);
static void *(*p_gtk_file_chooser_get_filter)(void *);
static void (*p_gtk_file_chooser_set_filter)(void *, void *);
static void (*p_gtk_file_chooser_set_current_name)(void *, const char *);
static char *(*p_gtk_file_chooser_get_current_name)(void *); /* GTK 3.10 */
static const char *(*p_gtk_file_filter_get_name)(void *);
static void *(*p_gtk_file_filter_to_gvariant)(void *); /* GTK 3.22 */

/* GTK 2 and 3 */
static gboolean (*p_gtk_button_get_use_stock)(void *);
static gboolean (*p_gtk_stock_lookup)(const char *, void *);
static void *(*p_gtk_widget_get_window)(void *);
static GList *(*p_gtk_window_list_toplevels)(void);
static GSList *(*p_gtk_file_chooser_list_filters)(void *);
static char *(*p_gtk_file_chooser_get_current_folder)(void *);
static gboolean (*p_gtk_file_chooser_set_current_folder)(void *, const char *);
static char *(*p_gtk_file_chooser_get_filename)(void *);
static GSList *(*p_gtk_file_chooser_get_filenames)(void *);
static gboolean (*p_gtk_file_chooser_select_filename)(void *, const char *);
static void (*p_gtk_file_chooser_unselect_all)(void *);
static gboolean (*p_gtk_file_chooser_get_do_overwrite_confirmation)(void *);
static void (*p_gtk_file_chooser_set_do_overwrite_confirmation)(void *, gboolean);
static void (*p_gtk_container_forall)(void *, void (*)(void *, void *), void *);
static GType (*p_gtk_container_get_type)(void);
static const char *(*p_gtk_entry_get_text)(void *);
static GType (*p_gtk_tree_view_get_type)(void);
static void *(*p_gtk_tree_view_get_model)(void *);
static void *(*p_gtk_tree_view_get_selection)(void *);
static int (*p_gtk_tree_selection_get_mode)(void *);
static void (*p_gtk_tree_selection_select_iter)(void *, void *);
static int (*p_gtk_tree_model_get_n_columns)(void *);
static GType (*p_gtk_tree_model_get_column_type)(void *, int);
static gboolean (*p_gtk_tree_model_get_iter_first)(void *, void *);
static gboolean (*p_gtk_tree_model_iter_next)(void *, void *);
static void (*p_gtk_tree_model_get_value)(void *, void *, int, void *);
static const char *(*p_g_value_get_string)(const void *);
static void (*p_g_value_unset)(void *);
static unsigned long (*p_gdk_x11_window_get_xid)(void *);   /* GTK 3 */
static unsigned long (*p_gdk_x11_drawable_get_xid)(void *); /* GTK 2 */

/* GTK 2 */
static GType (*p_gtk_file_selection_get_type)(void);
static const char *(*p_gtk_file_selection_get_filename)(void *);
static void (*p_gtk_file_selection_set_filename)(void *, const char *);
static gboolean (*p_gtk_file_selection_get_select_multiple)(void *);
static char **(*p_gdk_pixbuf_format_get_mime_types)(void *);

/* GTK 4 */
static void *(*p_gtk_window_get_toplevels)(void);
static void *(*p_gtk_native_get_surface)(void *);
static unsigned long (*p_gdk_x11_surface_get_xid)(void *);
static GType (*p_gdk_x11_surface_get_type)(void);
static void *(*p_gtk_file_chooser_get_filters)(void *);
static void *(*p_gtk_file_chooser_get_current_folder_file)(void *);
static gboolean (*p_gtk_file_chooser_set_current_folder_file)(void *, void *, void **);
static void *(*p_gtk_file_chooser_get_file)(void *);
static void *(*p_gtk_file_chooser_get_files)(void *);
static gboolean (*p_gtk_file_chooser_set_file)(void *, void *, void **);

static GType t_chooser_dialog, t_message_dialog, t_selection, t_button;

static int is_a(void *obj, GType type)
{
  return obj != NULL && type != 0 && p_g_type_check_instance_is_a(obj, type);
}

/* Where GTK's functions are found. Most programs link GTK, but some open it
   with RTLD_LOCAL, such as the JVM for the GTK 3 dialog of AWT's FileDialog;
   GTK's own libraries, GLib's included, are found through its handle then. */
static void *gGtk = RTLD_DEFAULT;

static void find_gtk(void)
{
  static const char *const names[] = { "libgtk-3.so.0", "libgtk-x11-2.0.so.0", "libgtk-4.so.1" };
  if (dlsym(RTLD_DEFAULT, "gtk_widget_show"))
    {
      return;
    }
  for (size_t i = 0; i < sizeof names / sizeof names[0]; i++)
    {
      void *handle = dlopen(names[i], RTLD_LAZY | RTLD_NOLOAD);
      if (handle)
        {
          TRACE("GTK is in %s, opened apart from the program\n", names[i]);
          gGtk = handle;
          return;
        }
    }
}

static int load_symbols(void)
{
  const char *missing = NULL;
#define SYM(name)                                                                                  \
  do                                                                                               \
    {                                                                                              \
      *(void **)&p_##name = dlsym(gGtk, #name);                                            \
      if (p_##name == NULL && missing == NULL)                                                     \
        {                                                                                          \
          missing = #name;                                                                         \
        }                                                                                          \
    }                                                                                              \
  while (0)
#define OPT(name) (*(void **)&p_##name = dlsym(gGtk, #name))
#define SYM_AS(var, name)                                                                          \
  do                                                                                               \
    {                                                                                              \
      *(void **)&p_##var = dlsym(gGtk, name);                                              \
      if (p_##var == NULL && missing == NULL)                                                      \
        {                                                                                          \
          missing = name;                                                                          \
        }                                                                                          \
    }                                                                                              \
  while (0)
  SYM(g_type_class_ref);
  SYM(g_type_from_name);
  SYM(g_type_check_instance_is_a);
  SYM(g_signal_override_class_handler);
  SYM(g_signal_chain_from_overridden_handler);
  SYM(g_signal_connect_data);
  SYM(g_signal_handler_disconnect);
  SYM(g_signal_handler_is_connected);
  SYM(g_quark_from_static_string);
  SYM(g_type_get_qdata);
  SYM(g_type_set_qdata);
  SYM(g_signal_emit_by_name);
  SYM(g_object_get_data);
  SYM(g_object_set_data);
  SYM(g_object_ref);
  SYM(g_object_unref);
  SYM(g_idle_add);
  SYM(g_timeout_add);
  SYM(g_free);
  SYM(g_slist_free);
  SYM(g_list_free);
  SYM(g_strfreev);
  SYM(g_variant_n_children);
  SYM(g_variant_get_child_value);
  SYM(g_variant_get_string);
  SYM(g_variant_get_uint32);
  SYM(g_variant_ref_sink);
  SYM(g_variant_unref);
  SYM(g_file_new_for_path);
  SYM(g_file_get_path);
  SYM(gtk_file_chooser_dialog_get_type);
  SYM(gtk_message_dialog_get_type);
  SYM(gtk_button_get_type);
  SYM(gtk_window_get_title);
  SYM(gtk_window_get_transient_for);
  SYM(gtk_window_is_active);
  SYM(gtk_dialog_response);
  SYM(gtk_widget_show);
  SYM(gtk_widget_realize);
  SYM(gtk_widget_get_realized);
  SYM(gtk_dialog_get_widget_for_response);
  SYM(gtk_widget_get_sensitive);
  SYM(gtk_button_get_label);
  SYM(gtk_file_chooser_get_action);
  SYM(gtk_file_chooser_get_select_multiple);
  SYM(gtk_file_chooser_get_filter);
  SYM(gtk_file_chooser_set_filter);
  SYM(gtk_file_chooser_set_current_name);
  SYM(gtk_file_filter_get_name);
  OPT(gtk_file_chooser_get_current_name);
  OPT(gtk_file_filter_to_gvariant);
  if (gMajor == 4)
    {
      SYM(g_list_model_get_n_items);
      SYM(g_list_model_get_item);
      SYM(gtk_window_get_toplevels);
      SYM(gtk_native_get_surface);
      SYM(gdk_x11_surface_get_xid);
      SYM(gdk_x11_surface_get_type);
      SYM(gtk_file_chooser_get_filters);
      SYM_AS(gtk_file_chooser_get_current_folder_file, "gtk_file_chooser_get_current_folder");
      SYM_AS(gtk_file_chooser_set_current_folder_file, "gtk_file_chooser_set_current_folder");
      SYM(gtk_file_chooser_get_file);
      SYM(gtk_file_chooser_get_files);
      SYM(gtk_file_chooser_set_file);
      SYM(gtk_widget_get_root);
      SYM(gtk_widget_get_first_child);
      SYM(gtk_widget_get_next_sibling);
      SYM(gtk_window_set_focus);
    }
  else
    {
      SYM(gtk_button_get_use_stock);
      SYM(gtk_widget_get_toplevel);
      SYM(gtk_stock_lookup);
      SYM(gtk_widget_get_window);
      SYM(gtk_window_list_toplevels);
      SYM(gtk_file_chooser_list_filters);
      SYM(gtk_file_chooser_get_current_folder);
      SYM(gtk_file_chooser_set_current_folder);
      SYM(gtk_file_chooser_get_filename);
      SYM(gtk_file_chooser_get_filenames);
      SYM(gtk_file_chooser_select_filename);
      SYM(gtk_file_chooser_unselect_all);
      SYM(gtk_file_chooser_get_do_overwrite_confirmation);
      SYM(gtk_file_chooser_set_do_overwrite_confirmation);
      SYM(gtk_container_forall);
      SYM(gtk_container_get_type);
      SYM(gtk_entry_get_text);
      SYM(gtk_tree_view_get_type);
      SYM(gtk_tree_view_get_model);
      SYM(gtk_tree_view_get_selection);
      SYM(gtk_tree_selection_get_mode);
      SYM(gtk_tree_selection_select_iter);
      SYM(gtk_tree_model_get_n_columns);
      SYM(gtk_tree_model_get_column_type);
      SYM(gtk_tree_model_get_iter_first);
      SYM(gtk_tree_model_iter_next);
      SYM(gtk_tree_model_get_value);
      SYM(g_value_get_string);
      SYM(g_value_unset);
      OPT(gdk_x11_window_get_xid);
      OPT(gdk_x11_drawable_get_xid);
    }
  if (gMajor == 2)
    {
      SYM(gtk_file_selection_get_type);
      SYM(gtk_file_selection_get_filename);
      SYM(gtk_file_selection_set_filename);
      SYM(gtk_file_selection_get_select_multiple);
      OPT(gdk_pixbuf_format_get_mime_types);
    }
#undef SYM
#undef OPT
#undef SYM_AS
  if (missing)
    {
      fprintf(stderr, "gad-chooser: GTK %d lacks %s, its file dialogs stay\n", gMajor, missing);
      return 0;
    }
  return 1;
}

/* ---- reading the dialog ---- */

/* A request with the strings and filters it owns; panelclient copies what it
   needs before gad_panel_run returns. */
typedef struct
{
  GadPanelRequest r;
  char *title;
  char *prompt;
  char *folder;
  char *name;
  char *file;
  GadPanelFilter *filters;
} Req;

static Req *req_new(int mode)
{
  Req *q = calloc(1, sizeof *q);
  if (q)
    {
      q->r.mode = mode;
      q->r.current_filter = -1;
    }
  return q;
}

static void strings_free(char **v, int n)
{
  for (int i = 0; i < n; i++)
    {
      free(v[i]);
    }
  free(v);
}

static void req_free(Req *q)
{
  if (q == NULL)
    {
      return;
    }
  for (int i = 0; i < q->r.nfilters; i++)
    {
      free(q->filters[i].name);
      strings_free(q->filters[i].patterns, q->filters[i].npatterns);
      strings_free(q->filters[i].mime_types, q->filters[i].nmime_types);
    }
  free(q->filters);
  free(q->title);
  free(q->prompt);
  free(q->folder);
  free(q->name);
  free(q->file);
  free(q);
}

static GadPanelFilter *req_add_filter(Req *q, const char *name)
{
  GadPanelFilter *more = realloc(q->filters, (size_t)(q->r.nfilters + 1) * sizeof *more);
  if (more == NULL)
    {
      return NULL;
    }
  q->filters = more;
  memset(&more[q->r.nfilters], 0, sizeof *more);
  more[q->r.nfilters].name = strdup(name ? name : "");
  return &more[q->r.nfilters++];
}

static void add_string(char ***v, int *n, const char *text)
{
  char **more = text ? realloc(*v, (size_t)(*n + 1) * sizeof *more) : NULL;
  if (more)
    {
      *v = more;
      more[(*n)++] = strdup(text);
    }
}

/* The owned strings become the request's. */
static const GadPanelRequest *req_seal(Req *q)
{
  q->r.title = q->title;
  q->r.prompt = q->prompt;
  q->r.folder = q->folder;
  q->r.name = q->name;
  q->r.file = q->file;
  q->r.filters = q->filters;
  return &q->r;
}

static char *take_g_string(char *s)
{
  char *copy = s ? strdup(s) : NULL;
  if (s)
    {
      p_g_free(s);
    }
  return copy;
}

static char *path_of_gfile(void *file, int unref)
{
  char *path = file ? take_g_string(p_g_file_get_path(file)) : NULL;
  if (file && unref)
    {
      p_g_object_unref(file);
    }
  return path;
}

static unsigned long xid_of_window(void *window)
{
  if (window == NULL)
    {
      return 0;
    }
  if (gMajor == 4)
    {
      void *surface = p_gtk_native_get_surface(window);
      return is_a(surface, p_gdk_x11_surface_get_type()) ? p_gdk_x11_surface_get_xid(surface) : 0;
    }
  void *gdk = p_gtk_widget_get_window(window);
  if (gdk == NULL)
    {
      return 0;
    }
  if (p_gdk_x11_window_get_xid)
    {
      return p_gdk_x11_window_get_xid(gdk);
    }
  return p_gdk_x11_drawable_get_xid ? p_gdk_x11_drawable_get_xid(gdk) : 0;
}

/* The window the panel belongs to: the one the program made the dialog
   transient for, else its active window. */
static unsigned long parent_xid(void *dialog)
{
  void *parent = p_gtk_window_get_transient_for(dialog);
  if (parent)
    {
      return xid_of_window(parent);
    }
  unsigned long xid = 0;
  if (gMajor == 4)
    {
      void *all = p_gtk_window_get_toplevels();
      unsigned n = p_g_list_model_get_n_items(all);
      for (unsigned i = 0; i < n && xid == 0; i++)
        {
          void *w = p_g_list_model_get_item(all, i);
          if (w != dialog && p_gtk_window_is_active(w))
            {
              xid = xid_of_window(w);
            }
          p_g_object_unref(w);
        }
      return xid;
    }
  GList *all = p_gtk_window_list_toplevels();
  for (GList *w = all; w && xid == 0; w = w->next)
    {
      if (w->data != dialog && p_gtk_window_is_active(w->data))
        {
          xid = xid_of_window(w->data);
        }
    }
  p_g_list_free(all);
  return xid;
}

/* The response of the button the user would press to accept, 0 for none. */
static void *button_for(void *dialog, const int *responses, int *response)
{
  for (int i = 0; responses[i] != 0; i++)
    {
      void *w = p_gtk_dialog_get_widget_for_response(dialog, responses[i]);
      if (w)
        {
          *response = responses[i];
          return w;
        }
    }
  return NULL;
}

static const int kAcceptResponses[] = { RESPONSE_ACCEPT, RESPONSE_OK, RESPONSE_YES, RESPONSE_APPLY,
                                        0 };
static const int kCancelResponses[] = { RESPONSE_CANCEL, RESPONSE_CLOSE, RESPONSE_REJECT,
                                        RESPONSE_NO, 0 };

/* Programs number their own buttons too; the first positive one accepts. */
static void *accept_button(void *dialog, int *response)
{
  void *w = button_for(dialog, kAcceptResponses, response);
  for (int r = 1; w == NULL && r <= 32; r++)
    {
      w = p_gtk_dialog_get_widget_for_response(dialog, r);
      *response = r;
    }
  return w;
}

static char *prompt_of(void *dialog)
{
  int response;
  void *button = accept_button(dialog, &response);
  const char *label;
  if (!is_a(button, t_button))
    {
      return NULL;
    }
  label = p_gtk_button_get_label(button);
  /* A stock button's label is an id ("gtk-open"); the panel's own label says
     the same.  GTK 2 makes every dialog button a stock button, also those
     with a label of the program's own. */
  if (label && gMajor < 4 && p_gtk_button_get_use_stock(button))
    {
      void *item[8]; /* GtkStockItem */
      if (p_gtk_stock_lookup(label, item))
        {
          return NULL;
        }
    }
  return label ? gad_strip_mnemonic(label) : NULL;
}

static void add_filter_from_variant(Req *r, void *filter)
{
  void *v = p_g_variant_ref_sink(p_gtk_file_filter_to_gvariant(filter));
  void *name = p_g_variant_get_child_value(v, 0);
  void *rules = p_g_variant_get_child_value(v, 1);
  GadPanelFilter *f = req_add_filter(r, p_g_variant_get_string(name, NULL));
  unsigned long n = p_g_variant_n_children(rules);
  for (unsigned long i = 0; f && i < n; i++)
    {
      void *rule = p_g_variant_get_child_value(rules, i);
      void *kind = p_g_variant_get_child_value(rule, 0);
      void *text = p_g_variant_get_child_value(rule, 1);
      /* 0 is a glob pattern, 1 a MIME type */
      if (p_g_variant_get_uint32(kind) == 0)
        {
          add_string(&f->patterns, &f->npatterns, p_g_variant_get_string(text, NULL));
        }
      else
        {
          add_string(&f->mime_types, &f->nmime_types, p_g_variant_get_string(text, NULL));
        }
      p_g_variant_unref(text);
      p_g_variant_unref(kind);
      p_g_variant_unref(rule);
    }
  p_g_variant_unref(rules);
  p_g_variant_unref(name);
  p_g_variant_unref(v);
}

/* GTK 2 has no way to ask a filter for its rules, and it will never change
   again, so they are read from its memory: the instance is a GtkObject
   followed by the name and the list of rules; a rule is its kind, the
   attributes it needs and the pattern, MIME type or list of pixbuf formats.
   The name is checked against what the filter itself says first. */
typedef struct
{
  void *g_class;
  unsigned ref_count;
  void *qdata;
  unsigned flags;
} Gtk2Object;

typedef struct
{
  Gtk2Object parent;
  char *name;
  GSList *rules;
} Gtk2Filter;

typedef struct
{
  int kind;
  int needed;
  union
  {
    char *text;
    GSList *formats;
  } u;
} Gtk2FilterRule;

enum
{
  GTK2_RULE_PATTERN,
  GTK2_RULE_MIME_TYPE,
  GTK2_RULE_PIXBUF_FORMATS,
  GTK2_RULE_CUSTOM
};

static void add_gtk2_filter(Req *r, void *filter)
{
  const Gtk2Filter *mirror = filter;
  const char *name = p_gtk_file_filter_get_name(filter);
  if (mirror->name != name)
    {
      TRACE("GTK 2 filter layout differs, filter left out\n");
      return;
    }
  GadPanelFilter *f = req_add_filter(r, name ? name : "");
  for (GSList *l = mirror->rules; f && l; l = l->next)
    {
      const Gtk2FilterRule *rule = l->data;
      switch (rule->kind)
        {
        case GTK2_RULE_PATTERN:
          add_string(&f->patterns, &f->npatterns, rule->u.text);
          break;
        case GTK2_RULE_MIME_TYPE:
          add_string(&f->mime_types, &f->nmime_types, rule->u.text);
          break;
        case GTK2_RULE_PIXBUF_FORMATS:
          for (GSList *fmt = rule->u.formats; fmt && p_gdk_pixbuf_format_get_mime_types;
               fmt = fmt->next)
            {
              char **types = p_gdk_pixbuf_format_get_mime_types(fmt->data);
              for (int i = 0; types && types[i]; i++)
                {
                  add_string(&f->mime_types, &f->nmime_types, types[i]);
                }
              p_g_strfreev(types);
            }
          break;
        default:
          /* A function of the program decides; the panel cannot ask it. */
          break;
        }
    }
}

static void add_filter(Req *r, void *filter)
{
  if (p_gtk_file_filter_to_gvariant)
    {
      add_filter_from_variant(r, filter);
    }
  else if (gMajor == 2)
    {
      add_gtk2_filter(r, filter);
    }
}

static void read_filters(Req *r, void *chooser)
{
  void *current = p_gtk_file_chooser_get_filter(chooser);
  if (gMajor == 4)
    {
      void *list = p_gtk_file_chooser_get_filters(chooser);
      unsigned n = list ? p_g_list_model_get_n_items(list) : 0;
      for (unsigned i = 0; i < n; i++)
        {
          void *filter = p_g_list_model_get_item(list, i);
          if (filter == current)
            {
              r->r.current_filter = r->r.nfilters;
            }
          add_filter(r, filter);
          p_g_object_unref(filter);
        }
      if (list)
        {
          p_g_object_unref(list);
        }
      return;
    }
  GSList *list = p_gtk_file_chooser_list_filters(chooser);
  for (GSList *l = list; l; l = l->next)
    {
      if (l->data == current)
        {
          r->r.current_filter = r->r.nfilters;
        }
      add_filter(r, l->data);
    }
  p_g_slist_free(list);
}

typedef struct
{
  GType type;
  void *found;
  int (*accept)(void *widget); /* NULL: any widget of the type */
} WidgetSearch;

static void find_widget(void *widget, void *data)
{
  WidgetSearch *s = data;
  if (s->found)
    {
      return;
    }
  if (is_a(widget, s->type) && (s->accept == NULL || s->accept(widget)))
    {
      s->found = widget;
    }
  else if (gMajor == 4)
    {
      for (void *c = p_gtk_widget_get_first_child(widget); c && !s->found;
           c = p_gtk_widget_get_next_sibling(c))
        {
          find_widget(c, s);
        }
    }
  else if (is_a(widget, p_gtk_container_get_type()))
    {
      p_gtk_container_forall(widget, find_widget, s);
    }
}

/* The name a GTK 2 program proposed: GTK 2 can set it but not tell it. */
static char *gtk2_proposed_name(void *dialog)
{
  WidgetSearch s = { p_g_type_from_name("GtkFileChooserEntry"), NULL, NULL };
  const char *text;
  if (s.type == 0)
    {
      return NULL;
    }
  find_widget(dialog, &s);
  text = s.found ? p_gtk_entry_get_text(s.found) : NULL;
  return (text && text[0]) ? strdup(text) : NULL;
}

static Req *describe_selection(void *dialog)
{
  const char *title = p_gtk_window_get_title(dialog);
  const char *filename = p_gtk_file_selection_get_filename(dialog);
  int multiple = p_gtk_file_selection_get_select_multiple(dialog);
  char *copy = strdup(filename ? filename : "");
  const char *slash = strrchr(copy, '/');
  const char *name = slash ? slash + 1 : copy;
  Req *r;
  if (copy == NULL)
    {
      return NULL;
    }
  r = req_new((!multiple && gad_selection_is_save(title, name)) ? GAD_PANEL_SAVE
                                                                               : GAD_PANEL_OPEN);
  if (r)
    {
      r->r.allows_multiple = multiple;
      r->name = name[0] ? strdup(name) : NULL;
      if (slash)
        {
          copy[slash - copy] = '\0';
          r->folder = strdup(copy[0] ? copy : "/");
        }
    }
  free(copy);
  return r;
}

static Req *describe_chooser(void *dialog)
{
  int action = p_gtk_file_chooser_get_action(dialog);
  Req *r = req_new(
    action == ACTION_SAVE ? GAD_PANEL_SAVE
                          : (action == ACTION_OPEN ? GAD_PANEL_OPEN : GAD_PANEL_FOLDER));
  if (r == NULL)
    {
      return NULL;
    }
  r->r.allows_multiple = p_gtk_file_chooser_get_select_multiple(dialog);
  /* GTK 4 always asks before it replaces a file. */
  r->r.confirm_overwrite =
    gMajor == 4 || p_gtk_file_chooser_get_do_overwrite_confirmation(dialog);
  r->prompt = prompt_of(dialog);
  read_filters(r, dialog);
  if (gMajor == 4)
    {
      r->folder = path_of_gfile(p_gtk_file_chooser_get_current_folder_file(dialog), 1);
      r->file = action == ACTION_SAVE ? NULL : path_of_gfile(p_gtk_file_chooser_get_file(dialog), 1);
    }
  else
    {
      r->folder = take_g_string(p_gtk_file_chooser_get_current_folder(dialog));
      r->file = action == ACTION_SAVE ? NULL : take_g_string(p_gtk_file_chooser_get_filename(dialog));
    }
  if (action == ACTION_SAVE)
    {
      r->name = p_gtk_file_chooser_get_current_name
                  ? take_g_string(p_gtk_file_chooser_get_current_name(dialog))
                  : gtk2_proposed_name(dialog);
    }
  return r;
}

static Req *describe(void *dialog)
{
  Req *r =
    is_a(dialog, t_selection) ? describe_selection(dialog) : describe_chooser(dialog);
  const char *title = p_gtk_window_get_title(dialog);
  if (r == NULL)
    {
      return NULL;
    }
  r->title = title ? strdup(title) : NULL;
  r->r.parent_window = parent_xid(dialog);
  return r;
}

/* ---- answering the dialog ---- */

typedef struct
{
  void *dialog;
  char id[32]; /* of the panel */
  int open;    /* the panel is open, done_cb is still to come */
  int orphan;  /* the dialog is gone, done_cb frees the Pending */
  GadPanelReply *reply;
  unsigned long destroy_handler;
  unsigned long response_handler;
  int dead;       /* destroyed by the program */
  int responding; /* the response is ours */
  int waits;
  int polls;
  int selecting; /* the answer is a selection of files */
} Pending;

static void finish(Pending *p)
{
  /* A program that destroys its dialog in its response handler, as the JVM
     does, has taken the handlers with it. */
  if (p_g_signal_handler_is_connected(p->dialog, p->destroy_handler))
    {
      p_g_signal_handler_disconnect(p->dialog, p->destroy_handler);
    }
  if (p_g_signal_handler_is_connected(p->dialog, p->response_handler))
    {
      p_g_signal_handler_disconnect(p->dialog, p->response_handler);
    }
  p_g_object_set_data(p->dialog, "gad-panel", NULL);
  p_g_object_unref(p->dialog);
  p->dialog = NULL;
  if (p->open)
    {
      /* The panel closes, and its answer still comes to done_cb. */
      gad_panel_cancel(p->id);
      p->orphan = 1;
      return;
    }
  gad_panel_reply_free(p->reply);
  free(p);
}

static void click(void *dialog, void *button, int response)
{
  if (button && p_gtk_widget_get_sensitive(button))
    {
      /* Programs listen to the button as well as to the dialog. */
      p_g_signal_emit_by_name(button, "clicked");
    }
  else
    {
      p_gtk_dialog_response(dialog, response);
    }
}

static void respond(Pending *p, int accept)
{
  int response = accept ? RESPONSE_ACCEPT : RESPONSE_DELETE_EVENT;
  void *button =
    accept ? accept_button(p->dialog, &response) : button_for(p->dialog, kCancelResponses, &response);
  if (accept && !is_a(p->dialog, t_selection))
    {
      /* The panel asked about replacing a file already.  GTK asks only after
         it looked at the file, so the setting comes back in activate_handler. */
      if (gMajor < 4 && p_gtk_file_chooser_get_do_overwrite_confirmation(p->dialog))
        {
          p_gtk_file_chooser_set_do_overwrite_confirmation(p->dialog, 0);
          p_g_object_set_data(p->dialog, "gad-panel-confirm", (void *)1);
        }
    }
  TRACE("%s with response %d\n", accept ? "accept" : "cancel", response);
  p->responding = 1;
  click(p->dialog, button, response);
  p->responding = 0;
}

static int click_later(void *button)
{
  p_g_signal_emit_by_name(button, "clicked");
  p_g_object_unref(button);
  return 0;
}

/* GTK holds back the response to an accept until it has looked at the files
   (does the name exist, is it a folder), then activates the accept button of
   the dialog.  A button that was never mapped ignores activation, so here it
   is clicked as a mapped one would be: after GTK's code returned, which a
   program that destroys the dialog in its response handler relies on. */
static void activate_handler(void *button)
{
  void *top = gMajor == 4 ? p_gtk_widget_get_root(button) : p_gtk_widget_get_toplevel(button);
  if (top == NULL || !p_g_object_get_data(top, "gad-panel-shown")
      || p_gtk_widget_get_realized(button))
    {
      p_g_signal_chain_from_overridden_handler(button);
      return;
    }
  /* GTK asked about replacing the file before it got here. */
  if (p_g_object_get_data(top, "gad-panel-confirm"))
    {
      p_g_object_set_data(top, "gad-panel-confirm", NULL);
      p_gtk_file_chooser_set_do_overwrite_confirmation(top, 1);
    }
  TRACE("GTK looked at the files and accepts\n");
  p_g_idle_add(click_later, p_g_object_ref(button));
}

/* The paths the dialog would hand to the program now. */
static char **chosen_paths(void *dialog, int *count)
{
  char **paths = NULL;
  int n = 0;
  *count = 0;
  if (gMajor == 4)
    {
      void *files = p_gtk_file_chooser_get_files(dialog);
      unsigned items = files ? p_g_list_model_get_n_items(files) : 0;
      paths = calloc(items + 1, sizeof *paths);
      for (unsigned i = 0; paths && i < items; i++)
        {
          char *path = path_of_gfile(p_g_list_model_get_item(files, i), 1);
          if (path)
            {
              paths[n++] = path;
            }
        }
      if (files)
        {
          p_g_object_unref(files);
        }
    }
  else
    {
      GSList *names = p_gtk_file_chooser_get_filenames(dialog);
      int items = 0;
      for (GSList *l = names; l; l = l->next)
        {
          items++;
        }
      paths = calloc((size_t)items + 1, sizeof *paths);
      for (GSList *l = names; l; l = l->next)
        {
          if (paths)
            {
              paths[n++] = strdup(l->data);
            }
          p_g_free(l->data);
        }
      p_g_slist_free(names);
    }
  *count = n;
  return paths;
}

static void free_paths(char **paths, int n)
{
  for (int i = 0; i < n; i++)
    {
      free(paths[i]);
    }
  free(paths);
}

static void select_paths(void *dialog, const GadPanelReply *reply);

static int poll_cb(void *data)
{
  Pending *p = data;
  int n;
  char **paths;
  if (p->dead)
    {
      finish(p);
      return 0;
    }
  paths = chosen_paths(p->dialog, &n);
  int same = gad_same_paths(paths, n, p->reply->paths, p->reply->npaths);
  free_paths(paths, n);
  if (!same && ++p->polls < POLL_LIMIT)
    {
      /* GTK 3 drops a selection made while it reads the folder. */
      if (p->selecting && p->polls % RESELECT_POLLS == 0)
        {
          select_paths(p->dialog, p->reply);
        }
      return 1;
    }
  if (!same)
    {
      fprintf(stderr, "gad-chooser: GTK did not take the chosen files, answering anyway\n");
    }
  respond(p, 1);
  finish(p);
  return 0;
}

static char *dir_of(const char *path)
{
  char *copy = strdup(path);
  char *dir = copy ? strdup(dirname(copy)) : NULL;
  free(copy);
  return dir;
}

static char *base_of(const char *path)
{
  char *copy = strdup(path);
  char *base = copy ? strdup(basename(copy)) : NULL;
  free(copy);
  return base;
}

static void set_folder(void *dialog, const char *path)
{
  if (gMajor == 4)
    {
      void *file = p_g_file_new_for_path(path);
      p_gtk_file_chooser_set_current_folder_file(dialog, file, NULL);
      p_g_object_unref(file);
    }
  else
    {
      p_gtk_file_chooser_set_current_folder(dialog, path);
    }
}

static void select_path(void *dialog, const char *path)
{
  if (gMajor == 4)
    {
      /* GTK 4 selects one file only; set_file replaces the selection. */
      void *file = p_g_file_new_for_path(path);
      p_gtk_file_chooser_set_file(dialog, file, NULL);
      p_g_object_unref(file);
    }
  else
    {
      p_gtk_file_chooser_select_filename(dialog, path);
    }
}

#define SELECTION_MULTIPLE 3

static int is_multiple_list(void *view)
{
  return p_gtk_tree_selection_get_mode(p_gtk_tree_view_get_selection(view)) == SELECTION_MULTIPLE;
}

/* GtkTreeIter and GValue, as GTK 2 and 3 declare them. */
typedef struct
{
  int stamp;
  void *user_data[3];
} TreeIter;

typedef struct
{
  GType type;
  unsigned long long data[2];
} Value;

#define TYPE_STRING ((GType)(16 << 2))

/* GTK 2 and 3 select one file from outside: selecting a file unselects the
   others.  The rest are selected in the dialog's list of files, the list
   whose rows can be selected together, by the name a row shows. */
static void select_more_rows(void *dialog, const GadPanelReply *reply)
{
  WidgetSearch s = { p_gtk_tree_view_get_type(), NULL, is_multiple_list };
  void *view;
  find_widget(dialog, &s);
  view = s.found;
  if (view == NULL)
    {
      TRACE("no list of files to select more than one in\n");
      return;
    }
  void *model = p_gtk_tree_view_get_model(view);
  void *selection = p_gtk_tree_view_get_selection(view);
  int columns = model ? p_gtk_tree_model_get_n_columns(model) : 0;
  TreeIter iter;
  for (int ok = model && p_gtk_tree_model_get_iter_first(model, &iter); ok;
       ok = p_gtk_tree_model_iter_next(model, &iter))
    {
      int wanted = 0;
      for (int c = 0; c < columns && !wanted; c++)
        {
          Value v;
          const char *text;
          if (p_gtk_tree_model_get_column_type(model, c) != TYPE_STRING)
            {
              continue;
            }
          memset(&v, 0, sizeof v);
          p_gtk_tree_model_get_value(model, &iter, c, &v);
          text = p_g_value_get_string(&v);
          for (int i = 1; text && i < reply->npaths && !wanted; i++)
            {
              const char *slash = strrchr(reply->paths[i], '/');
              wanted = slash && strcmp(slash + 1, text) == 0;
            }
          p_g_value_unset(&v);
        }
      if (wanted)
        {
          p_gtk_tree_selection_select_iter(selection, &iter);
        }
    }
}

static void select_paths(void *dialog, const GadPanelReply *reply)
{
  select_path(dialog, reply->paths[0]);
  if (reply->npaths > 1 && gMajor < 4)
    {
      select_more_rows(dialog, reply);
    }
}

/* Changing to the folder it shows would make GTK read it again. */
static void show_folder(void *dialog, const char *path)
{
  char *current;
  if (gMajor == 4)
    {
      current = path_of_gfile(p_gtk_file_chooser_get_current_folder_file(dialog), 1);
    }
  else
    {
      current = take_g_string(p_gtk_file_chooser_get_current_folder(dialog));
    }
  if (current == NULL || strcmp(current, path) != 0)
    {
      set_folder(dialog, path);
    }
  free(current);
}

/* GTK 4 takes the name to save under from where the focus is, and a window
   never shown has none. */
static void focus_name(void *dialog)
{
  WidgetSearch s = { p_g_type_from_name("GtkFileChooserEntry"), NULL, NULL };
  if (gMajor != 4 || s.type == 0)
    {
      return;
    }
  find_widget(dialog, &s);
  if (s.found)
    {
      p_gtk_window_set_focus(dialog, s.found);
    }
}

static void apply_filter(void *dialog, int index)
{
  void *filter = NULL;
  if (index < 0)
    {
      return;
    }
  if (gMajor == 4)
    {
      void *list = p_gtk_file_chooser_get_filters(dialog);
      if (list && (unsigned)index < p_g_list_model_get_n_items(list))
        {
          filter = p_g_list_model_get_item(list, (unsigned)index);
        }
      if (filter)
        {
          p_gtk_file_chooser_set_filter(dialog, filter);
          p_g_object_unref(filter);
        }
      if (list)
        {
          p_g_object_unref(list);
        }
      return;
    }
  GSList *list = p_gtk_file_chooser_list_filters(dialog);
  for (GSList *l = list; l; l = l->next, index--)
    {
      if (index == 0)
        {
          p_gtk_file_chooser_set_filter(dialog, l->data);
        }
    }
  p_g_slist_free(list);
}

/* Puts the panel's answer into the dialog the way a user of it would have. */
static void apply_reply(Pending *p)
{
  void *dialog = p->dialog;
  GadPanelReply *reply = p->reply;
  if (is_a(dialog, t_selection))
    {
      p_gtk_file_selection_set_filename(dialog, reply->paths[0]);
      respond(p, 1);
      finish(p);
      return;
    }
  int action = p_gtk_file_chooser_get_action(dialog);
  /* Only one file can be saved, and GTK 4 offers no way to select more than
     one from outside. */
  if (reply->npaths > 1 && (action == ACTION_SAVE || gMajor == 4))
    {
      fprintf(stderr, "gad-chooser: GTK takes only the first of %d files\n", reply->npaths);
      for (int i = 1; i < reply->npaths; i++)
        {
          free(reply->paths[i]);
        }
      reply->npaths = 1;
    }
  apply_filter(dialog, reply->current_filter);
  if (action == ACTION_SAVE)
    {
      char *dir = dir_of(reply->paths[0]);
      char *base = base_of(reply->paths[0]);
      if (dir && base)
        {
          show_folder(dialog, dir);
          p_gtk_file_chooser_set_current_name(dialog, base);
          focus_name(dialog);
        }
      free(dir);
      free(base);
    }
  else if (action != ACTION_OPEN && reply->npaths == 1)
    {
      /* A folder chooser with nothing selected answers its current folder. */
      if (gMajor < 4)
        {
          p_gtk_file_chooser_unselect_all(dialog);
        }
      set_folder(dialog, reply->paths[0]);
    }
  else
    {
      char *dir = dir_of(reply->paths[0]);
      if (dir)
        {
          show_folder(dialog, dir);
        }
      free(dir);
      select_paths(dialog, reply);
      p->selecting = 1;
    }
  if (poll_cb(p))
    {
      p_g_timeout_add(POLL_INTERVAL_MS, poll_cb, p);
    }
}

static void done_cb(GadPanelReply *reply, void *ctx)
{
  Pending *p = ctx;
  p->open = 0;
  if (p->orphan)
    {
      gad_panel_reply_free(reply);
      free(p);
      return;
    }
  p->reply = reply;
  TRACE("panel answered %s with %d paths\n", reply->ok ? "OK" : "Cancel", reply->npaths);
  if (p->dead)
    {
      finish(p);
      return;
    }
  if (!reply->ok)
    {
      if (gMajor == 4 || !is_a(p->dialog, t_selection))
        {
          apply_filter(p->dialog, reply->current_filter);
        }
      respond(p, 0);
      finish(p);
      return;
    }
  apply_reply(p);
}

/* The timers of a Pending see dead and finish it; only a panel that is open
   has to be closed from here. */
static void destroy_cb(void *dialog, Pending *p)
{
  (void)dialog;
  p->dead = 1;
  if (p->open)
    {
      finish(p);
    }
}

static void response_cb(void *dialog, int response, Pending *p)
{
  (void)dialog;
  if (p->responding || p->reply)
    {
      return;
    }
  /* The program answered its dialog itself, e.g. on a timer. */
  TRACE("the program closed its dialog with %d\n", response);
  p->dead = 1;
  if (p->open)
    {
      finish(p);
    }
}

static void show_anyway(void *dialog)
{
  p_g_object_set_data(dialog, "gad-panel-bypass", (void *)1);
  p_gtk_widget_show(dialog);
  p_g_object_set_data(dialog, "gad-panel-bypass", NULL);
}

/* GTK 2 and 3 learn the folder a program sets only after they read it, and
   the panel should open there. */
static int folder_known(void *dialog)
{
  if (is_a(dialog, t_selection))
    {
      return 1;
    }
  if (gMajor == 4)
    {
      void *folder = p_gtk_file_chooser_get_current_folder_file(dialog);
      if (folder)
        {
          p_g_object_unref(folder);
        }
      return folder != NULL;
    }
  char *folder = p_gtk_file_chooser_get_current_folder(dialog);
  int known = folder != NULL;
  p_g_free(folder);
  return known;
}

static int prepare_cb(void *data)
{
  Pending *p = data;
  Req *r;
  if (p->dead)
    {
      finish(p);
      return 0;
    }
  if (!folder_known(p->dialog) && ++p->waits < PREPARE_LIMIT)
    {
      return 1;
    }
  r = describe(p->dialog);
  p->open = r && gad_panel_run(req_seal(r), SERVER_TIMEOUT_MS, p->id, done_cb, p);
  req_free(r);
  if (!p->open)
    {
      /* The server went away since the dialog was asked for. */
      void *dialog = p_g_object_ref(p->dialog);
      TRACE("the panel server is gone, GTK shows its dialog\n");
      finish(p);
      show_anyway(dialog);
      p_g_object_unref(dialog);
    }
  return 0;
}

/* A question GTK asks about a dialog the user never saw, such as whether to
   replace a file: the panel already asked it. */
static int answer_question(void *data)
{
  void *question = data;
  int response = RESPONSE_ACCEPT;
  /* GtkAlertDialog numbers its buttons, with Replace after Cancel. */
  void *button = accept_button(question, &response);
  TRACE("answering a question about a hidden dialog with %d\n", response);
  click(question, button, response);
  p_g_object_unref(question);
  return 0;
}

static void show_handler(void *widget)
{
  if (p_g_object_get_data(widget, "gad-panel-bypass"))
    {
      p_g_signal_chain_from_overridden_handler(widget);
      return;
    }
  if (is_a(widget, t_message_dialog))
    {
      void *about = p_gtk_window_get_transient_for(widget);
      if (about && p_g_object_get_data(about, "gad-panel-shown"))
        {
          /* gtk_window_present goes on to use its window, see below */
          p_gtk_widget_realize(widget);
          p_g_idle_add(answer_question, p_g_object_ref(widget));
          return;
        }
      p_g_signal_chain_from_overridden_handler(widget);
      return;
    }
  if (p_g_object_get_data(widget, "gad-panel"))
    {
      /* The panel for it is open already. */
      return;
    }
  Pending *p = gad_panel_reachable(SERVER_TIMEOUT_MS) ? calloc(1, sizeof *p) : NULL;
  if (p == NULL)
    {
      TRACE("no panel server, GTK shows its dialog\n");
      p_g_signal_chain_from_overridden_handler(widget);
      return;
    }
  TRACE("the panel answers the dialog\n");
  p->dialog = p_g_object_ref(widget);
  p_g_object_set_data(widget, "gad-panel", p);
  p_g_object_set_data(widget, "gad-panel-shown", (void *)1);
  p->destroy_handler =
    p_g_signal_connect_data(widget, "destroy", (void (*)(void))destroy_cb, p, NULL, 0);
  p->response_handler =
    p_g_signal_connect_data(widget, "response", (void (*)(void))response_cb, p, NULL, 0);
  /* gtk_window_present goes on to use the window of the dialog it showed,
     and the buttons of a dialog without a window ignore GTK's own presses.
     A window that is never mapped stays off screen. */
  p_gtk_widget_realize(widget);
  /* The request is made on the main loop, once GTK knows the dialog's folder
     and the program connected to its signals. */
  p_g_timeout_add(PREPARE_INTERVAL_MS, prepare_cb, p);
}

static void override(GType type, const char *signal, void (*handler)(void *))
{
  /* The signal is known only once the class exists. */
  p_g_type_class_ref(type);
  p_g_signal_override_class_handler(signal, type, (void (*)(void))handler);
}

int gad_chooser_init(void)
{
  static int started;
  unsigned (*majorVersion)(void);
  if (started)
    {
      return 1;
    }
  started = 1;
  gDebug = getenv("GAD_DEBUG") != NULL;
  /* The same switch as for Qt: the toolkit's own dialogs. */
  if (getenv("GAD_NO_FILE_PANELS"))
    {
      return 0;
    }
  find_gtk();
  *(void **)&majorVersion = dlsym(gGtk, "gtk_get_major_version");
  gMajor = majorVersion ? (int)majorVersion() : 2;
  if (!load_symbols())
    {
      return 0;
    }
  t_chooser_dialog = p_gtk_file_chooser_dialog_get_type();
  /* Once per process: a second copy of this code, such as the GTK module of
     another path, must not answer the dialogs as well. */
  if (p_g_type_get_qdata(t_chooser_dialog, p_g_quark_from_static_string("gad-chooser")))
    {
      TRACE("file dialogs handled already\n");
      return 1;
    }
  p_g_type_set_qdata(t_chooser_dialog, p_g_quark_from_static_string("gad-chooser"), (void *)1);
  gad_foundation_init();
  gad_panel_init(p_g_idle_add);
  t_message_dialog = p_gtk_message_dialog_get_type();
  t_button = p_gtk_button_get_type();
  override(t_chooser_dialog, "show", show_handler);
  override(t_message_dialog, "show", show_handler);
  override(t_button, "activate", activate_handler);
  if (gMajor == 2)
    {
      t_selection = p_gtk_file_selection_get_type();
      override(t_selection, "show", show_handler);
    }
  TRACE("GTK %d file dialogs go to the panel server\n", gMajor);
  return 1;
}
