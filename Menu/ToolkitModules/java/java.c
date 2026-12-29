/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The menu bars (JMenuBar) of a Java program that uses Swing.  Everything that
 * touches Swing runs in its event queue, which is the main loop the poller
 * asks for; a thread of our own only says when it is time to look. */

#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "chooser.h"
#include "menu.h"
#include "vm.h"
#include "xwindows.h"

#define TICK_MS 500
#define MAX_WINDOWS 256
/* A menu bar outside its usual place is a few panels below the window. */
#define BAR_DEPTH 3
#define MAX_CLASSES 64

#pragma mark Java

static struct
{
  JavaRef Queue, Window, RootPaneContainer, Container, Bar, Menu, Item, Check, Radio, Separator, Filler, Dimension,
      String;
} C;

static struct
{
  JavaMember invoke_later, windows, showing, visible, enabled, modal_blocked, get_window, root_pane, content_pane,
      menu_bar, components, text, accelerator, key_code, key_char, modifiers, selected, popup, menu_listeners,
      popup_listeners, menu_selected, menu_deselected, popup_visible, popup_invisible, click, class_loader, height,
      preferred_set, preferred, set_preferred, revalidate, new_dimension;
} M;

static JavaMember gPeer, gTaskFn, gTaskData;
static JavaRef gTaskClass;

static int look_up(JavaEnv env)
{
  const struct { JavaRef *cls; const char *name; } classes[] = {
    { &C.Queue, "java/awt/EventQueue" }, { &C.Window, "java/awt/Window" },
    { &C.RootPaneContainer, "javax/swing/RootPaneContainer" }, { &C.Container, "java/awt/Container" },
    { &C.Bar, "javax/swing/JMenuBar" }, { &C.Menu, "javax/swing/JMenu" }, { &C.Item, "javax/swing/JMenuItem" },
    { &C.Check, "javax/swing/JCheckBoxMenuItem" }, { &C.Radio, "javax/swing/JRadioButtonMenuItem" },
    { &C.Separator, "javax/swing/JSeparator" }, { &C.Filler, "javax/swing/Box$Filler" },
    { &C.Dimension, "java/awt/Dimension" }, { &C.String, "java/lang/String" }
  };
  const struct { JavaMember *member; const char *cls, *name, *signature; } methods[] = {
    { &M.showing, "java/awt/Component", "isShowing", "()Z" },
    { &M.visible, "java/awt/Component", "isVisible", "()Z" },
    { &M.enabled, "java/awt/Component", "isEnabled", "()Z" },
    { &M.height, "java/awt/Component", "getHeight", "()I" },
    { &M.preferred_set, "java/awt/Component", "isPreferredSizeSet", "()Z" },
    { &M.preferred, "java/awt/Component", "getPreferredSize", "()Ljava/awt/Dimension;" },
    { &M.set_preferred, "javax/swing/JComponent", "setPreferredSize", "(Ljava/awt/Dimension;)V" },
    { &M.revalidate, "javax/swing/JComponent", "revalidate", "()V" },
    { &M.new_dimension, "java/awt/Dimension", "<init>", "(II)V" },
    { &M.modal_blocked, "java/awt/Window", "isModalBlocked", "()Z" },
    { &M.get_window, "sun/awt/X11/XBaseWindow", "getWindow", "()J" },
    { &M.root_pane, "javax/swing/RootPaneContainer", "getRootPane", "()Ljavax/swing/JRootPane;" },
    { &M.content_pane, "javax/swing/RootPaneContainer", "getContentPane", "()Ljava/awt/Container;" },
    { &M.menu_bar, "javax/swing/JRootPane", "getJMenuBar", "()Ljavax/swing/JMenuBar;" },
    { &M.components, "java/awt/Container", "getComponents", "()[Ljava/awt/Component;" },
    { &M.text, "javax/swing/AbstractButton", "getText", "()Ljava/lang/String;" },
    { &M.selected, "javax/swing/AbstractButton", "isSelected", "()Z" },
    { &M.click, "javax/swing/AbstractButton", "doClick", "(I)V" },
    { &M.accelerator, "javax/swing/JMenuItem", "getAccelerator", "()Ljavax/swing/KeyStroke;" },
    { &M.key_code, "java/awt/AWTKeyStroke", "getKeyCode", "()I" },
    { &M.key_char, "java/awt/AWTKeyStroke", "getKeyChar", "()C" },
    { &M.modifiers, "java/awt/AWTKeyStroke", "getModifiers", "()I" },
    { &M.popup, "javax/swing/JMenu", "getPopupMenu", "()Ljavax/swing/JPopupMenu;" },
    { &M.menu_listeners, "javax/swing/JMenu", "getMenuListeners", "()[Ljavax/swing/event/MenuListener;" },
    { &M.popup_listeners, "javax/swing/JPopupMenu", "getPopupMenuListeners",
      "()[Ljavax/swing/event/PopupMenuListener;" },
    { &M.menu_selected, "javax/swing/JMenu", "fireMenuSelected", "()V" },
    { &M.menu_deselected, "javax/swing/JMenu", "fireMenuDeselected", "()V" },
    { &M.popup_visible, "javax/swing/JPopupMenu", "firePopupMenuWillBecomeVisible", "()V" },
    { &M.popup_invisible, "javax/swing/JPopupMenu", "firePopupMenuWillBecomeInvisible", "()V" },
    { &M.class_loader, "java/lang/Class", "getClassLoader", "()Ljava/lang/ClassLoader;" }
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
      *methods[i].member = cls ? vm_method(env, cls, methods[i].name, methods[i].signature) : NULL;
      if (*methods[i].member == NULL)
        {
          return 0;
        }
      vm_release(env, cls);
    }
  M.invoke_later = vm_static_method(env, C.Queue, "invokeLater", "(Ljava/lang/Runnable;)V");
  M.windows = M.invoke_later ? vm_static_method(env, C.Window, "getWindows", "()[Ljava/awt/Window;") : NULL;
  /* Every way to a peer but this field is new in some version of Java. */
  gPeer = M.windows ? vm_field(env, C.Window, "peer", "Ljava/awt/peer/ComponentPeer;") : NULL;
  return gPeer != NULL;
}

static JavaRef call_object(JavaEnv env, JavaRef object, JavaMember method)
{
  JavaRef result = vm_object(env, object, method, NULL);
  return vm_failed(env) ? NULL : result;
}

static int call_bool(JavaEnv env, JavaRef object, JavaMember method)
{
  int result = vm_bool(env, object, method, NULL);
  return !vm_failed(env) && result;
}

static void call_void(JavaEnv env, JavaRef object, JavaMember method)
{
  vm_void(env, object, method, NULL);
  vm_failed(env);
}

static char *string_text(JavaEnv env, JavaRef string)
{
  size_t length = 0;
  uint16_t *characters = vm_characters(env, string, &length);
  char *text = characters ? gad_java_title(characters, length) : NULL;
  free(characters);
  return text;
}

#pragma mark Event queue

/* What an item that was chosen threw.  It goes on to the event queue, where
   the program's own handler gets it as if the menu had been in the window. */
static JavaRef gThrown;

static void run_task(JavaEnv env, JavaRef self)
{
  int (*fn)(void *) = (int (*)(void *))(intptr_t)vm_get_long(env, self, gTaskFn);
  JavaRef thrown;
  fn((void *)(intptr_t)vm_get_long(env, self, gTaskData));
  thrown = gThrown;
  gThrown = NULL;
  if (thrown != NULL)
    {
      vm_throw(env, thrown);
    }
}

static unsigned idle_add(int (*fn)(void *), void *data)
{
  JavaEnv env = vm_env();
  JavaValue task;
  int failed;
  if (env == NULL)
    {
      return 0;
    }
  task.l = vm_alloc(env, gTaskClass);
  if (vm_failed(env) || task.l == NULL)
    {
      return 0;
    }
  vm_set_long(env, task.l, gTaskFn, (int64_t)(intptr_t)fn);
  vm_set_long(env, task.l, gTaskData, (int64_t)(intptr_t)data);
  vm_static_void(env, C.Queue, M.invoke_later, &task);
  failed = vm_failed(env);
  vm_forget(env, task.l);
  return !failed;
}

static int (*gTick)(void *);

static unsigned timeout_add(unsigned ms, int (*fn)(void *), void *data)
{
  (void)ms;
  (void)data;
  gTick = fn;
  return 1;
}

#pragma mark Items

/* What a node of the tree stands for.  Menu.app's thread frees trees as well,
   hence the count. */
typedef struct
{
  atomic_int references;
  JavaRef object;
  /* The program takes the items out of the menu again when it closes, so the
     node's children are all there is to know of them until the next use. */
  int emptied;
} Widget;

static void release_widget(void *data)
{
  Widget *widget = data;
  if (atomic_fetch_sub(&widget->references, 1) == 1)
    {
      JavaEnv env = vm_env();
      if (env != NULL)
        {
          vm_release(env, widget->object);
        }
      free(widget);
    }
}

static GadNode *new_node(JavaEnv env, JavaRef object)
{
  GadNode *node = gad_node_new();
  Widget *widget = calloc(1, sizeof *widget);
  if (node == NULL || widget == NULL)
    {
      free(node);
      free(widget);
      return NULL;
    }
  atomic_init(&widget->references, 1);
  widget->object = vm_retain(env, object);
  node->widget = widget;
  node->widget_free = release_widget;
  return node;
}

static GadNode *copy_tree(const GadNode *node)
{
  GadNode *copy = gad_node_new();
  if (copy == NULL)
    {
      return NULL;
    }
  *copy = *node;
  copy->children = NULL;
  copy->nchildren = 0;
  copy->title = node->title ? strdup(node->title) : NULL;
  if (node->widget != NULL)
    {
      atomic_fetch_add(&((Widget *)node->widget)->references, 1);
    }
  for (int i = 0; i < node->nchildren; i++)
    {
      GadNode *child = copy_tree(node->children[i]);
      if (child != NULL)
        {
          gad_node_add_child(copy, child);
        }
    }
  return copy;
}

/* An item that draws its shortcut itself (jEdit) has no accelerator.  It keeps
   the text in a field that is called what it is. */
static JavaMember shortcut_field(JavaEnv env, JavaRef item)
{
  static struct { JavaRef cls; JavaMember field; } known[MAX_CLASSES];
  static int count;
  JavaRef cls = vm_class_of(env, item);
  JavaMember field;
  for (int i = 0; i < count; i++)
    {
      if (vm_same(env, known[i].cls, cls))
        {
          return known[i].field;
        }
    }
  if (count == MAX_CLASSES)
    {
      return NULL;
    }
  field = vm_field(env, cls, "shortcut", "Ljava/lang/String;");
  /* That there is no such field is not worth a message. */
  vm_forget(env, vm_thrown(env));
  known[count].cls = vm_retain(env, cls);
  known[count++].field = field;
  return field;
}

static void fill_key(JavaEnv env, GadNode *node, JavaRef item)
{
  unsigned keyval, mods;
  JavaRef stroke = call_object(env, item, M.accelerator);
  JavaMember field;
  char *text;
  if (stroke != NULL)
    {
      if (gad_java_accel(vm_int(env, stroke, M.key_code, NULL), vm_char(env, stroke, M.key_char, NULL),
                         vm_int(env, stroke, M.modifiers, NULL), &keyval, &mods))
        {
          gad_java_set_accel(node, keyval, mods);
        }
      return;
    }
  field = shortcut_field(env, item);
  text = field ? string_text(env, vm_get_object(env, item, field)) : NULL;
  if (text != NULL && gad_java_accel_text(text, &keyval, &mods))
    {
      gad_java_set_accel(node, keyval, mods);
    }
  free(text);
}

#pragma mark Menus

typedef struct
{
  JavaEnv env;
  int mode;
  int blocked;  /* a modal dialog keeps the user out of the window */
  int dynamic;  /* menus that the program fills when they are used */
} Walk;

static void add_items(Walk *walk, GadNode *node, JavaRef menu, const GadNode *old);

/* The program's own listeners; those of Java itself have no class loader. */
static int has_listeners(JavaEnv env, JavaRef listeners)
{
  int count = vm_count(env, listeners);
  for (int i = 0; i < count; i++)
    {
      JavaRef listener = vm_element(env, listeners, i);
      JavaRef cls = vm_class_of(env, listener);
      JavaRef loader = call_object(env, cls, M.class_loader);
      vm_forget(env, listener);
      vm_forget(env, cls);
      if (loader != NULL)
        {
          vm_forget(env, loader);
          return 1;
        }
    }
  return 0;
}

static void add_component(Walk *walk, GadNode *parent, JavaRef component, const GadNode *old)
{
  JavaEnv env = walk->env;
  GadNode *node;
  int is_item = vm_is_a(env, component, C.Item);

  if ((!is_item && !vm_is_a(env, component, C.Separator)) || !call_bool(env, component, M.visible)
      || !vm_push(env, 32))
    {
      return;
    }
  node = new_node(env, component);
  if (node != NULL && !is_item)
    {
      node->separator = 1;
    }
  else if (node != NULL)
    {
      node->title = string_text(env, call_object(env, component, M.text));
      node->enabled = !walk->blocked && call_bool(env, component, M.enabled);
      if (vm_is_a(env, component, C.Menu))
        {
          node->has_submenu = 1;
          add_items(walk, node, component, old);
        }
      else
        {
          node->state = (vm_is_a(env, component, C.Check) || vm_is_a(env, component, C.Radio))
                        && call_bool(env, component, M.selected);
          fill_key(env, node, component);
        }
    }
  if (node != NULL)
    {
      gad_node_add_child(parent, node);
    }
  vm_pop(env, NULL);
}

/* The node a menu had in the tree before; menus are few, so looking through
   the siblings is cheap. */
static const GadNode *old_node(JavaEnv env, const GadNode *old_parent, JavaRef component)
{
  for (int i = 0; old_parent != NULL && i < old_parent->nchildren; i++)
    {
      const GadNode *node = old_parent->children[i];
      if (node->has_submenu && vm_same(env, ((Widget *)node->widget)->object, component))
        {
          return node;
        }
    }
  return NULL;
}

static int add_components(Walk *walk, GadNode *node, JavaRef container, const GadNode *old)
{
  JavaEnv env = walk->env;
  JavaRef components = call_object(env, container, M.components);
  int count = vm_count(env, components);
  for (int i = 0; i < count; i++)
    {
      JavaRef component = vm_element(env, components, i);
      add_component(walk, node, component,
                    vm_is_a(env, component, C.Menu) ? old_node(env, old, component) : NULL);
      vm_forget(env, component);
    }
  vm_forget(env, components);
  return count;
}

static int component_count(JavaEnv env, JavaRef container)
{
  JavaRef components = call_object(env, container, M.components);
  int count = vm_count(env, components);
  vm_forget(env, components);
  return count;
}

/* A program that fills a menu when it opens listens to the menu or to its
   popup.  Both hear here what they hear when the user opens and closes the
   menu, in the same order, and submenus open while their menu is open. */
static void add_items(Walk *walk, GadNode *node, JavaRef menu, const GadNode *old)
{
  JavaEnv env = walk->env;
  Widget *widget = node->widget;
  JavaRef popup = call_object(env, menu, M.popup);
  int count;

  if (popup == NULL)
    {
      return;
    }
  if (!has_listeners(env, call_object(env, menu, M.menu_listeners))
      && !has_listeners(env, call_object(env, popup, M.popup_listeners)))
    {
      add_components(walk, node, popup, old);
      return;
    }
  walk->dynamic++;
  if (!walk->blocked && node->enabled
      && (walk->mode == GAD_BUILD_REFRESH
          || (walk->mode == GAD_BUILD_PROBE && old == NULL && component_count(env, popup) == 0)))
    {
      call_void(env, menu, M.menu_selected);
      call_void(env, popup, M.popup_visible);
      count = add_components(walk, node, popup, old);
      call_void(env, popup, M.popup_invisible);
      call_void(env, menu, M.menu_deselected);
      widget->emptied = component_count(env, popup) < count;
    }
  else if (old != NULL && ((Widget *)old->widget)->emptied)
    {
      widget->emptied = 1;
      for (int i = 0; i < old->nchildren; i++)
        {
          const GadNode *child = old->children[i];
          add_component(walk, node, ((Widget *)child->widget)->object, child);
        }
    }
  else
    {
      add_components(walk, node, popup, old);
    }
}

#pragma mark Windows

typedef struct
{
  unsigned long xid;
  JavaRef window;
  JavaRef bar;
  JavaRef size;   /* the size the program gave the bar, while hidden */
  int hidden;
  int seen;
  GadNode *tree;  /* as last sent */
} Window;

static Window gWindows[MAX_WINDOWS];
static int gWindowCount;

static Window *window_for(void *bar)
{
  for (int i = 0; i < gWindowCount; i++)
    {
      if (gWindows[i].xid == (unsigned long)(uintptr_t)bar)
        {
          return &gWindows[i];
        }
    }
  return NULL;
}

static void forget_bar(JavaEnv env, Window *w)
{
  vm_release(env, w->bar);
  vm_release(env, w->size);
  gad_node_free(w->tree);
  w->bar = w->size = NULL;
  w->tree = NULL;
  w->hidden = 0;
}

static JavaRef find_bar_below(JavaEnv env, JavaRef container, int depth)
{
  JavaRef components, found = NULL;
  int count;
  if (depth == 0 || !vm_is_a(env, container, C.Container))
    {
      return NULL;
    }
  components = call_object(env, container, M.components);
  count = vm_count(env, components);
  for (int i = 0; i < count && found == NULL; i++)
    {
      JavaRef component = vm_element(env, components, i);
      found = vm_is_a(env, component, C.Bar) ? component : find_bar_below(env, component, depth - 1);
      if (found != component)
        {
          vm_forget(env, component);
        }
    }
  vm_forget(env, components);
  return found;
}

static JavaRef find_bar(JavaEnv env, JavaRef window)
{
  JavaRef root = call_object(env, window, M.root_pane);
  JavaRef bar = root ? call_object(env, root, M.menu_bar) : NULL;
  if (bar != NULL)
    {
      return bar;
    }
  return find_bar_below(env, call_object(env, window, M.content_pane), BAR_DEPTH);
}

static void look_at_window(JavaEnv env, JavaRef window, void (*found)(void *, void *, unsigned long, void *),
                           void *ctx)
{
  JavaRef bar, peer;
  unsigned long xid;
  Window *w;

  if (!vm_is_a(env, window, C.RootPaneContainer) || !call_bool(env, window, M.showing)
      || (bar = find_bar(env, window)) == NULL || (peer = vm_get_object(env, window, gPeer)) == NULL)
    {
      return;
    }
  xid = (unsigned long)vm_long(env, peer, M.get_window, NULL);
  w = window_for((void *)(uintptr_t)xid);
  if (w == NULL)
    {
      if (gWindowCount == MAX_WINDOWS)
        {
          return;
        }
      w = &gWindows[gWindowCount++];
      memset(w, 0, sizeof *w);
      w->xid = xid;
      w->window = vm_retain(env, window);
    }
  if (!vm_same(env, w->bar, bar))
    {
      forget_bar(env, w);
      w->bar = vm_retain(env, bar);
    }
  w->seen = 1;
  found((void *)(uintptr_t)xid, (void *)(uintptr_t)xid, xid, ctx);
}

static void enumerate(void (*found)(void *bar, void *window, unsigned long xid, void *ctx), void *ctx)
{
  JavaEnv env = vm_env();
  JavaRef windows;
  int count;

  if (env == NULL || !vm_push(env, 16))
    {
      return;
    }
  for (int i = 0; i < gWindowCount; i++)
    {
      gWindows[i].seen = 0;
    }
  windows = vm_static_object(env, C.Window, M.windows, NULL);
  count = vm_failed(env) ? 0 : vm_count(env, windows);
  for (int i = 0; i < count; i++)
    {
      if (vm_push(env, 64))
        {
          look_at_window(env, vm_element(env, windows, i), found, ctx);
          vm_pop(env, NULL);
        }
    }
  for (int i = gWindowCount - 1; i >= 0; i--)
    {
      if (!gWindows[i].seen)
        {
          forget_bar(env, &gWindows[i]);
          vm_release(env, gWindows[i].window);
          gWindows[i] = gWindows[--gWindowCount];
        }
    }
  vm_pop(env, NULL);
}

#pragma mark Toolkit

static GadNode *build(void *bar, void *window, int mode, int *dynamic)
{
  JavaEnv env = vm_env();
  Window *w = window_for(bar);
  Walk walk = { env, mode, 0, 0 };
  GadNode *tree;
  (void)window;

  if (env == NULL || w == NULL || (tree = gad_node_new()) == NULL)
    {
      return NULL;
    }
  if (!vm_push(env, 16))
    {
      gad_node_free(tree);
      return NULL;
    }
  walk.blocked = call_bool(env, w->window, M.modal_blocked);
  add_components(&walk, tree, w->bar, w->tree);
  vm_pop(env, NULL);
  gad_java_keep_alt_keys(tree);
  *dynamic = walk.dynamic;
  gad_node_free(w->tree);
  w->tree = tree;
  return tree->nchildren > 0 ? copy_tree(tree) : NULL;
}

static int is_shown(void *bar, void *window)
{
  JavaEnv env = vm_env();
  Window *w = window_for(bar);
  (void)window;
  return env != NULL && w != NULL && vm_int(env, w->bar, M.height, NULL) > 0;
}

/* A search field or a clock in the menu bar has no other place to go. */
static int has_other_components(JavaEnv env, JavaRef bar)
{
  JavaRef components = call_object(env, bar, M.components);
  int count = vm_count(env, components);
  int others = 0;
  for (int i = 0; i < count && !others; i++)
    {
      JavaRef component = vm_element(env, components, i);
      others = !vm_is_a(env, component, C.Menu) && !vm_is_a(env, component, C.Filler)
               && !vm_is_a(env, component, C.Separator) && call_bool(env, component, M.visible);
      vm_forget(env, component);
    }
  return others;
}

/* Swing handles the shortcuts of a menu bar only while the bar is showing, so
   the bar stays visible and gets no height instead. */
static void set_shown(void *bar, void *window, int shown)
{
  JavaEnv env = vm_env();
  Window *w = window_for(bar);
  JavaValue size;
  (void)window;

  if (env == NULL || w == NULL || !vm_push(env, 16))
    {
      return;
    }
  if (shown && w->hidden)
    {
      size.l = w->size;
      vm_void(env, w->bar, M.set_preferred, &size);
      vm_release(env, w->size);
      w->size = NULL;
      w->hidden = 0;
    }
  else if (!shown && !has_other_components(env, w->bar))
    {
      JavaValue nothing[2] = { { .j = 0 }, { .j = 0 } };
      if (!w->hidden && call_bool(env, w->bar, M.preferred_set))
        {
          w->size = vm_retain(env, call_object(env, w->bar, M.preferred));
        }
      size.l = vm_new(env, C.Dimension, M.new_dimension, nothing);
      vm_void(env, w->bar, M.set_preferred, &size);
      w->hidden = 1;
    }
  vm_failed(env);
  call_void(env, w->bar, M.revalidate);
  vm_pop(env, NULL);
}

static void activate(void *target)
{
  JavaEnv env = vm_env();
  JavaValue milliseconds = { .j = 0 };
  Widget *widget = target;
  if (env != NULL)
    {
      vm_void(env, widget->object, M.click, &milliseconds);
      gThrown = vm_thrown(env);
    }
}

static const GadToolkit gToolkit = { enumerate, build, is_shown, set_shown, activate };

#pragma mark Start

static atomic_int gTickPending;

static int tick(void *data)
{
  gTick(data);
  atomic_store(&gTickPending, 0);
  return 0;
}

/* Runs on the thread the preload made for it and does not return.  vm is the
   path of the library with the virtual machine. */
__attribute__((visibility("default"))) void gad_java_start(const char *vm);
void gad_java_start(const char *vm)
{
  static const struct timespec pause = { TICK_MS / 1000, TICK_MS % 1000 * 1000000L };
  xcb_window_t window;
  JavaEnv env;
  int had_window = 0;

  if (gad_x_connect(NULL) == NULL || !vm_open(vm))
    {
      return;
    }
  /* Java's window classes are not touched before the program has a window:
     two threads that prepare them at the same time can wait for each other
     for ever. */
  while (gad_x_windows(&window, 1) == 0)
    {
      nanosleep(&pause, NULL);
    }
  env = vm_env();
  if (env == NULL)
    {
      return;
    }
  gTaskClass = vm_task_class(env, run_task);
  gTaskFn = gTaskClass ? vm_field(env, gTaskClass, "fn", "J") : NULL;
  gTaskData = gTaskFn ? vm_field(env, gTaskClass, "data", "J") : NULL;
  if (gTaskData != NULL && getenv("GAD_NO_FILE_PANELS") == NULL)
    {
      gad_java_choosers_start(env, idle_add);
    }
  if (gTaskData == NULL || !look_up(env))
    {
      fprintf(stderr, "java-appmenu-do: this Java is not known, its menus stay in the window\n");
      vm_failed(env);
      return;
    }
  gad_poller_start(&gToolkit, idle_add, timeout_add, TICK_MS);
  for (;;)
    {
      /* Java ends a program when its last window is gone and nothing is left
         to do in the event queue, so nothing is put there then. */
      int has_window = gad_x_windows(&window, 1) > 0;
      if ((has_window || had_window) && !atomic_exchange(&gTickPending, 1) && !idle_add(tick, NULL))
        {
          atomic_store(&gTickPending, 0);
        }
      had_window = has_window;
      nanosleep(&pause, NULL);
    }
}
