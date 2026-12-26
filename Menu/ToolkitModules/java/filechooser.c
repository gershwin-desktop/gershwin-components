/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The dialogs of JFileChooser (showOpenDialog, showSaveDialog, showDialog)
 * shown as the desktop's open and save panels.
 *
 * Swing tells every listener of the toolkit how windows are put together,
 * at once and in order.  When a JFileChooser is put into the dialog that
 * showDialog makes for it, all its settings are final and the dialog is not
 * on the screen yet: then the panel is asked for, and the dialog loses its
 * frame and all but one pixel of its shape.  Swing shows it as usual, so the
 * program waits in Swing's own loop for a modal dialog, its windows are
 * drawn and get no input.  The answer goes into the chooser with its own
 * methods (setSelectedFiles, setFileFilter, approveSelection or
 * cancelSelection), so the program's listeners and its return value are
 * those of a user who chose in the dialog.  A program that refuses the file
 * in approveSelection keeps the dialog open; the panel is shown again then. */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "chooser.h"
#include "gad.h"

/* The server has this long to say that it shows the panel. */
#define CONNECT_MS 200
#define MAX_FILTERS 64
/* HierarchyEvent */
#define PARENT_CHANGED 1
#define SHOWING_CHANGED 4
/* AWTEvent.HIERARCHY_EVENT_MASK */
#define HIERARCHY_EVENT_MASK 0x8000

static struct
{
  JavaRef Hierarchy, Chooser, Dialog, Swing, Extensions, File, Rectangle, Toolkit, XWindow;
} C;

static struct
{
  JavaMember component, flags, window_ancestor, displayable, showing, modal, title, undecorated, shape, owner,
      content_pane, count, ui, ui_title, type, selection_mode, multiple, chooser_title, approve_text, directory,
      selected, filters, filter, accept_all, set_files, set_file, set_filter, approve, cancel, description,
      extensions, path, parent, name, new_file, new_rectangle, toolkit, add_listener, equals, window, peer;
} M;

typedef struct Pending
{
  JavaRef chooser, dialog;
  JavaRef filters[MAX_FILTERS]; /* the FileFilter of each filter of the request */
  int nfilters;
  char call[32]; /* id of the panel request, "" when none is open */
  GadPanelReply *reply; /* came before the dialog was shown */
  int answered;
  int shown;
  int applying; /* the chooser hears the answer */
  int closed;   /* its dialog went away meanwhile */
  struct Pending *next;
} Pending;

static Pending *gPending;

#pragma mark Java

static int look_up(JavaEnv env)
{
  const struct { JavaRef *cls; const char *name; } classes[] = {
    { &C.Hierarchy, "java/awt/event/HierarchyEvent" }, { &C.Chooser, "javax/swing/JFileChooser" },
    { &C.Dialog, "javax/swing/JDialog" }, { &C.Swing, "javax/swing/SwingUtilities" },
    { &C.Extensions, "javax/swing/filechooser/FileNameExtensionFilter" }, { &C.File, "java/io/File" },
    { &C.Rectangle, "java/awt/Rectangle" }, { &C.Toolkit, "java/awt/Toolkit" },
    { &C.XWindow, "sun/awt/X11/XBaseWindow" }
  };
  const struct { JavaMember *member; const char *cls, *name, *signature; int is_static; } methods[] = {
    { &M.component, "java/awt/event/HierarchyEvent", "getComponent", "()Ljava/awt/Component;", 0 },
    { &M.flags, "java/awt/event/HierarchyEvent", "getChangeFlags", "()J", 0 },
    { &M.window_ancestor, "javax/swing/SwingUtilities", "getWindowAncestor",
      "(Ljava/awt/Component;)Ljava/awt/Window;", 1 },
    { &M.displayable, "java/awt/Component", "isDisplayable", "()Z", 0 },
    { &M.showing, "java/awt/Component", "isShowing", "()Z", 0 },
    { &M.modal, "java/awt/Dialog", "isModal", "()Z", 0 },
    { &M.title, "java/awt/Dialog", "getTitle", "()Ljava/lang/String;", 0 },
    { &M.undecorated, "java/awt/Dialog", "setUndecorated", "(Z)V", 0 },
    { &M.shape, "java/awt/Window", "setShape", "(Ljava/awt/Shape;)V", 0 },
    { &M.owner, "java/awt/Window", "getOwner", "()Ljava/awt/Window;", 0 },
    { &M.content_pane, "javax/swing/JDialog", "getContentPane", "()Ljava/awt/Container;", 0 },
    { &M.count, "java/awt/Container", "getComponentCount", "()I", 0 },
    { &M.ui, "javax/swing/JFileChooser", "getUI", "()Ljavax/swing/plaf/FileChooserUI;", 0 },
    { &M.ui_title, "javax/swing/plaf/FileChooserUI", "getDialogTitle",
      "(Ljavax/swing/JFileChooser;)Ljava/lang/String;", 0 },
    { &M.type, "javax/swing/JFileChooser", "getDialogType", "()I", 0 },
    { &M.selection_mode, "javax/swing/JFileChooser", "getFileSelectionMode", "()I", 0 },
    { &M.multiple, "javax/swing/JFileChooser", "isMultiSelectionEnabled", "()Z", 0 },
    { &M.chooser_title, "javax/swing/JFileChooser", "getDialogTitle", "()Ljava/lang/String;", 0 },
    { &M.approve_text, "javax/swing/JFileChooser", "getApproveButtonText", "()Ljava/lang/String;", 0 },
    { &M.directory, "javax/swing/JFileChooser", "getCurrentDirectory", "()Ljava/io/File;", 0 },
    { &M.selected, "javax/swing/JFileChooser", "getSelectedFile", "()Ljava/io/File;", 0 },
    { &M.filters, "javax/swing/JFileChooser", "getChoosableFileFilters",
      "()[Ljavax/swing/filechooser/FileFilter;", 0 },
    { &M.filter, "javax/swing/JFileChooser", "getFileFilter", "()Ljavax/swing/filechooser/FileFilter;", 0 },
    { &M.accept_all, "javax/swing/JFileChooser", "getAcceptAllFileFilter",
      "()Ljavax/swing/filechooser/FileFilter;", 0 },
    { &M.set_files, "javax/swing/JFileChooser", "setSelectedFiles", "([Ljava/io/File;)V", 0 },
    { &M.set_file, "javax/swing/JFileChooser", "setSelectedFile", "(Ljava/io/File;)V", 0 },
    { &M.set_filter, "javax/swing/JFileChooser", "setFileFilter", "(Ljavax/swing/filechooser/FileFilter;)V", 0 },
    { &M.approve, "javax/swing/JFileChooser", "approveSelection", "()V", 0 },
    { &M.cancel, "javax/swing/JFileChooser", "cancelSelection", "()V", 0 },
    { &M.description, "javax/swing/filechooser/FileFilter", "getDescription", "()Ljava/lang/String;", 0 },
    { &M.extensions, "javax/swing/filechooser/FileNameExtensionFilter", "getExtensions", "()[Ljava/lang/String;", 0 },
    { &M.path, "java/io/File", "getAbsolutePath", "()Ljava/lang/String;", 0 },
    { &M.parent, "java/io/File", "getParent", "()Ljava/lang/String;", 0 },
    { &M.name, "java/io/File", "getName", "()Ljava/lang/String;", 0 },
    { &M.new_file, "java/io/File", "<init>", "(Ljava/lang/String;)V", 0 },
    { &M.new_rectangle, "java/awt/Rectangle", "<init>", "(IIII)V", 0 },
    { &M.toolkit, "java/awt/Toolkit", "getDefaultToolkit", "()Ljava/awt/Toolkit;", 1 },
    { &M.add_listener, "java/awt/Toolkit", "addAWTEventListener", "(Ljava/awt/event/AWTEventListener;J)V", 0 },
    { &M.equals, "java/lang/Object", "equals", "(Ljava/lang/Object;)Z", 0 },
    { &M.window, "sun/awt/X11/XBaseWindow", "getWindow", "()J", 0 },
  };

  for (size_t i = 0; i < sizeof classes / sizeof classes[0]; i++)
    {
      *classes[i].cls = vm_class(env, classes[i].name);
      if (*classes[i].cls == NULL)
        {
          return 0;
        }
    }
  for (size_t i = 0; i < sizeof methods / sizeof methods[0]; i++)
    {
      JavaRef cls = vm_class(env, methods[i].cls);
      *methods[i].member = cls == NULL           ? NULL
                           : methods[i].is_static ? vm_static_method(env, cls, methods[i].name, methods[i].signature)
                                                  : vm_method(env, cls, methods[i].name, methods[i].signature);
      vm_release(env, cls);
      if (*methods[i].member == NULL)
        {
          return 0;
        }
    }
  /* Every way to a peer but this field is new in some version of Java. */
  M.peer = vm_field(env, C.Dialog, "peer", "Ljava/awt/peer/ComponentPeer;");
  return M.peer != NULL;
}

static JavaRef get(JavaEnv env, JavaRef object, JavaMember method)
{
  JavaRef result = object ? vm_object(env, object, method, NULL) : NULL;
  return vm_failed(env) ? NULL : result;
}

static int get_bool(JavaEnv env, JavaRef object, JavaMember method)
{
  int result = object ? vm_bool(env, object, method, NULL) : 0;
  return !vm_failed(env) && result;
}

static int get_int(JavaEnv env, JavaRef object, JavaMember method)
{
  int result = object ? vm_int(env, object, method, NULL) : -1;
  return vm_failed(env) ? -1 : result;
}

static void call(JavaEnv env, JavaRef object, JavaMember method, JavaRef argument)
{
  JavaValue value;
  value.l = argument;
  vm_void(env, object, method, &value);
  /* What the program throws there it would throw for a click in the dialog. */
  vm_failed(env);
}

static char *text_of(JavaEnv env, JavaRef string)
{
  size_t length = 0;
  uint16_t *characters = vm_characters(env, string, &length);
  char *text = characters ? gad_java_utf8(characters, length) : NULL;
  free(characters);
  return text;
}

static char *file_text(JavaEnv env, JavaRef file, JavaMember method)
{
  return file ? text_of(env, get(env, file, method)) : NULL;
}

static JavaRef new_file(JavaEnv env, const char *path)
{
  size_t length = 0;
  uint16_t *characters = gad_java_utf16(path, &length);
  JavaValue argument;
  JavaRef file;
  if (characters == NULL)
    {
      return NULL;
    }
  argument.l = vm_string(env, characters, length);
  free(characters);
  file = argument.l ? vm_new(env, C.File, M.new_file, &argument) : NULL;
  return vm_failed(env) ? NULL : file;
}

/* The X window of the window the dialog belongs to, 0 when it shows none. */
static unsigned long owner_window(JavaEnv env, JavaRef dialog)
{
  JavaRef owner = get(env, dialog, M.owner);
  JavaRef peer = get_bool(env, owner, M.showing) ? vm_get_object(env, owner, M.peer) : NULL;
  unsigned long xid = 0;
  if (vm_is_a(env, peer, C.XWindow))
    {
      xid = (unsigned long)vm_long(env, peer, M.window, NULL);
      if (vm_failed(env))
        {
          xid = 0;
        }
    }
  return xid;
}

#pragma mark Requests

static void forget_filters(JavaEnv env, Pending *pending)
{
  for (int i = 0; i < pending->nfilters; i++)
    {
      vm_release(env, pending->filters[i]);
    }
  pending->nfilters = 0;
}

static void forget(JavaEnv env, Pending *pending)
{
  for (Pending **p = &gPending; *p != NULL; p = &(*p)->next)
    {
      if (*p == pending)
        {
          *p = pending->next;
          break;
        }
    }
  forget_filters(env, pending);
  vm_release(env, pending->chooser);
  vm_release(env, pending->dialog);
  gad_panel_reply_free(pending->reply);
  free(pending);
}

static Pending *pending_for(JavaEnv env, JavaRef chooser)
{
  Pending *pending = gPending;
  while (pending != NULL && !vm_same(env, pending->chooser, chooser))
    {
      pending = pending->next;
    }
  return pending;
}

/* A panel request and the texts it points to. */
typedef struct Request
{
  GadPanelRequest panel;
  char *title, *prompt, *folder, *name, *file;
  GadPanelFilter filters[MAX_FILTERS];
} Request;

static void request_free(Request *request)
{
  if (request == NULL)
    {
      return;
    }
  for (int i = 0; i < request->panel.nfilters; i++)
    {
      for (int k = 0; k < request->filters[i].npatterns; k++)
        {
          free(request->filters[i].patterns[k]);
        }
      free(request->filters[i].patterns);
      free(request->filters[i].name);
    }
  free(request->title);
  free(request->prompt);
  free(request->folder);
  free(request->name);
  free(request->file);
  free(request);
}

static GadPanelFilter *add_filter(Request *request, const char *name, int npatterns)
{
  GadPanelFilter *filter = &request->filters[request->panel.nfilters];
  filter->name = strdup(name ? name : "");
  filter->patterns = calloc((size_t)npatterns, sizeof(char *));
  if (filter->name == NULL || filter->patterns == NULL)
    {
      free(filter->name);
      free(filter->patterns);
      memset(filter, 0, sizeof *filter);
      return NULL;
    }
  request->panel.nfilters++;
  return filter;
}

static void add_filters(JavaEnv env, Pending *pending, Request *request)
{
  JavaRef chooser = pending->chooser;
  JavaRef filters = get(env, chooser, M.filters);
  JavaRef current = get(env, chooser, M.filter);
  JavaRef accept_all = get(env, chooser, M.accept_all);
  int count = vm_count(env, filters);

  for (int i = 0; i < count && pending->nfilters < MAX_FILTERS; i++)
    {
      JavaRef filter = vm_element(env, filters, i);
      char *description = text_of(env, get(env, filter, M.description));
      GadPanelFilter *added = NULL;
      if (vm_same(env, filter, accept_all))
        {
          added = add_filter(request, description, 1);
          if (added != NULL && (added->patterns[0] = strdup("*")) != NULL)
            {
              added->npatterns = 1;
            }
        }
      else if (vm_is_a(env, filter, C.Extensions))
        {
          JavaRef extensions = get(env, filter, M.extensions);
          int n = vm_count(env, extensions);
          added = n > 0 ? add_filter(request, description, n) : NULL;
          for (int k = 0; added != NULL && k < n; k++)
            {
              char *extension = text_of(env, vm_element(env, extensions, k));
              char *pattern = extension ? gad_java_extension_pattern(extension) : NULL;
              if (pattern != NULL)
                {
                  added->patterns[added->npatterns++] = pattern;
                }
              free(extension);
            }
        }
      /* Any other filter is code of the program, which the panel cannot run. */
      if (added != NULL)
        {
          if (vm_same(env, filter, current))
            {
              request->panel.current_filter = pending->nfilters;
            }
          pending->filters[pending->nfilters++] = vm_retain(env, filter);
        }
      free(description);
    }
}

/* The request for the chooser as it is set up now. */
static Request *request_for(JavaEnv env, Pending *pending)
{
  JavaRef chooser = pending->chooser;
  int selection_mode = get_int(env, chooser, M.selection_mode);
  Request *request = calloc(1, sizeof *request);
  JavaValue argument;
  JavaRef selected;

  if (request == NULL)
    {
      return NULL;
    }
  request->panel.mode = gad_java_panel_mode(get_int(env, chooser, M.type), selection_mode);
  request->panel.current_filter = -1;
  request->title = text_of(env, get(env, chooser, M.chooser_title));
  if (request->title == NULL)
    {
      /* What Swing puts into the title bar of the dialog. */
      argument.l = chooser;
      request->title = text_of(env, vm_object(env, get(env, chooser, M.ui), M.ui_title, &argument));
      vm_failed(env);
    }
  request->prompt = text_of(env, get(env, chooser, M.approve_text));
  request->panel.allows_multiple = get_bool(env, chooser, M.multiple);
  request->panel.can_choose_folders = selection_mode == GAD_JAVA_FILES_AND_DIRECTORIES;
  /* JFileChooser asks nothing before it replaces a file; the panel does, as
     the desktop's panels always do. */
  request->panel.confirm_overwrite = 1;
  request->panel.parent_window = owner_window(env, pending->dialog);
  request->folder = file_text(env, get(env, chooser, M.directory), M.path);
  selected = get(env, chooser, M.selected);
  if (selected != NULL && request->panel.mode == GAD_PANEL_SAVE)
    {
      char *parent = file_text(env, selected, M.parent);
      request->name = file_text(env, selected, M.name);
      if (parent != NULL)
        {
          free(request->folder);
          request->folder = parent;
        }
    }
  else if (selected != NULL)
    {
      request->file = file_text(env, selected, M.path);
    }
  forget_filters(env, pending);
  if (request->panel.mode != GAD_PANEL_FOLDER)
    {
      add_filters(env, pending, request);
    }
  request->panel.title = request->title;
  request->panel.prompt = request->prompt;
  request->panel.folder = request->folder;
  request->panel.name = request->name;
  request->panel.file = request->file;
  request->panel.filters = request->filters;
  return request;
}

static void apply(JavaEnv env, Pending *pending);

/* On the event dispatch thread. */
static void panel_closed(GadPanelReply *reply, void *ctx)
{
  Pending *pending = ctx;
  JavaEnv env = vm_env();
  pending->call[0] = '\0';
  pending->reply = reply;
  pending->answered = 1;
  if (env != NULL && pending->shown && vm_push(env, 32))
    {
      apply(env, pending);
      vm_pop(env, NULL);
    }
}

/* 0 when the desktop shows no panel: the program shows its dialog. */
static int ask(JavaEnv env, Pending *pending)
{
  Request *request = request_for(env, pending);
  int asked = request != NULL && gad_panel_run(&request->panel, CONNECT_MS, pending->call, panel_closed, pending);
  pending->answered = 0;
  request_free(request);
  return asked;
}

static void apply(JavaEnv env, Pending *pending)
{
  GadPanelReply *reply = pending->reply;
  JavaRef chooser = pending->chooser;
  int ok = reply != NULL && reply->ok;

  pending->reply = NULL;
  pending->answered = 0;
  pending->applying = 1;
  if (ok)
    {
      JavaRef files = vm_new_array(env, C.File, reply->npaths);
      for (int i = 0; files != NULL && i < reply->npaths; i++)
        {
          vm_set_element(env, files, i, new_file(env, reply->paths[i]));
        }
      if (reply->current_filter >= 0 && reply->current_filter < pending->nfilters)
        {
          call(env, chooser, M.set_filter, pending->filters[reply->current_filter]);
        }
      call(env, chooser, M.set_file, files ? vm_element(env, files, 0) : NULL);
      if (get_bool(env, chooser, M.multiple))
        {
          call(env, chooser, M.set_files, files);
        }
    }
  gad_panel_reply_free(reply);
  vm_void(env, chooser, ok ? M.approve : M.cancel, NULL);
  vm_failed(env);
  pending->applying = 0;
  if (pending->closed)
    {
      forget(env, pending);
    }
  else if (get_bool(env, pending->dialog, M.showing) && !ask(env, pending))
    {
      /* The program refused the file and keeps the dialog open, and the
         desktop is gone. */
      vm_void(env, chooser, M.cancel, NULL);
      vm_failed(env);
    }
}

#pragma mark Events

static int strings_equal(JavaEnv env, JavaRef a, JavaRef b)
{
  JavaValue argument;
  int equal;
  argument.l = b;
  if (a == NULL || b == NULL)
    {
      return 0;
    }
  equal = vm_bool(env, a, M.equals, &argument);
  return !vm_failed(env) && equal;
}

/* Takes away the frame and all but one pixel of the dialog; it is not on the
   screen yet.  The pixel left is under the panel, which is centered on the
   same window. */
static int hide(JavaEnv env, JavaRef dialog)
{
  JavaValue argument, box[4] = { { .i = 0 }, { .i = 0 }, { .i = 1 }, { .i = 1 } };
  argument.z = 1;
  vm_void(env, dialog, M.undecorated, &argument);
  if (vm_failed(env))
    {
      return 0;
    }
  argument.l = vm_new(env, C.Rectangle, M.new_rectangle, box);
  if (!vm_failed(env))
    {
      vm_void(env, dialog, M.shape, &argument);
      if (!vm_failed(env))
        {
          return 1;
        }
    }
  argument.z = 0;
  vm_void(env, dialog, M.undecorated, &argument);
  vm_failed(env);
  return 0;
}

/* The chooser went into the dialog that showDialog made for it: a modal
   dialog with the title the chooser gives, with nothing else in it. */
static void chooser_placed(JavaEnv env, JavaRef chooser)
{
  JavaValue argument;
  JavaRef dialog;
  Pending *pending;

  argument.l = chooser;
  dialog = vm_static_object(env, C.Swing, M.window_ancestor, &argument);
  if (vm_failed(env) || !vm_is_a(env, dialog, C.Dialog) || get_bool(env, dialog, M.displayable)
      || !get_bool(env, dialog, M.modal) || get_int(env, get(env, dialog, M.content_pane), M.count) != 1
      || pending_for(env, chooser) != NULL)
    {
      return;
    }
  if (!strings_equal(env, get(env, dialog, M.title),
                     vm_object(env, get(env, chooser, M.ui), M.ui_title, &argument)))
    {
      vm_failed(env);
      return;
    }
  pending = calloc(1, sizeof *pending);
  if (pending == NULL)
    {
      return;
    }
  pending->chooser = vm_retain(env, chooser);
  pending->dialog = vm_retain(env, dialog);
  pending->next = gPending;
  gPending = pending;
  if (!ask(env, pending))
    {
      forget(env, pending);
      return;
    }
  if (!hide(env, dialog))
    {
      gad_panel_cancel(pending->call);
      forget(env, pending);
    }
}

static void chooser_shown(JavaEnv env, JavaRef chooser, int shown)
{
  Pending *pending = pending_for(env, chooser);
  if (pending == NULL)
    {
      return;
    }
  if (shown)
    {
      pending->shown = 1;
      if (pending->answered)
        {
          apply(env, pending);
        }
      return;
    }
  /* Closed, by the answer or by the program itself. */
  if (pending->call[0] != '\0')
    {
      gad_panel_cancel(pending->call);
      pending->call[0] = '\0';
    }
  if (pending->applying)
    {
      pending->closed = 1;
      return;
    }
  forget(env, pending);
}

static void event_dispatched(JavaEnv env, JavaRef self, JavaRef event)
{
  JavaRef component;
  int64_t flags;
  (void)self;
  if (!vm_push(env, 64))
    {
      return;
    }
  component = vm_is_a(env, event, C.Hierarchy) ? get(env, event, M.component) : NULL;
  if (vm_is_a(env, component, C.Chooser))
    {
      flags = vm_long(env, event, M.flags, NULL);
      if (vm_failed(env))
        {
          flags = 0;
        }
      if (flags & PARENT_CHANGED)
        {
          chooser_placed(env, component);
        }
      if (flags & SHOWING_CHANGED)
        {
          chooser_shown(env, component, get_bool(env, component, M.showing));
        }
    }
  vm_failed(env);
  vm_pop(env, NULL);
}

void gad_java_choosers_start(JavaEnv env, unsigned (*idle_add)(int (*)(void *), void *))
{
  JavaRef listener, toolkit;
  JavaValue arguments[2];

  if (!look_up(env))
    {
      vm_failed(env);
      fprintf(stderr, "java-appmenu-do: this Java is not known, its file dialogs stay as they are\n");
      return;
    }
  listener = vm_listener_class(env, "io/github/gershwin_desktop/FilePanelListener",
                               "java/awt/event/AWTEventListener", "eventDispatched", "(Ljava/awt/AWTEvent;)V",
                               event_dispatched);
  if (listener == NULL || !vm_push(env, 8))
    {
      vm_failed(env);
      return;
    }
  gad_foundation_init();
  gad_panel_init(idle_add);
  toolkit = vm_static_object(env, C.Toolkit, M.toolkit, NULL);
  arguments[0].l = vm_failed(env) ? NULL : vm_alloc(env, listener);
  arguments[1].j = HIERARCHY_EVENT_MASK;
  if (!vm_failed(env) && toolkit != NULL && arguments[0].l != NULL)
    {
      vm_void(env, toolkit, M.add_listener, arguments);
      vm_failed(env);
    }
  vm_pop(env, NULL);
}
