/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The menus of a Tk program, read and used with the program's own Tcl on the
 * thread its interpreter belongs to.  Everything is asked with scripts, so no
 * structure of Tcl or Tk is touched and one binary serves 8.6 and 9.0.  The
 * scripts are anonymous (apply): the program sees no new command or variable.
 *
 * xcb and not Tk's own connection: an error on a window that just closed goes
 * to the connection that caused it, never to the program's error handler. */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <xcb/xcb.h>
#include "menu.h"
#include "tcl.h"

#define TICK_MS 500
#define MAX_INTERPS 32
#define FOCUS_WAIT_MS 20
#define MAX_FOCUS_WAITS 25
#define MAX_ARGUMENTS 5
/* TCL_QUEUE_TAIL */
#define QUEUE_TAIL 0

static GadTcl gTcl;
static void *gThread;

#pragma mark Scripts

/* The mapped windows with a menu bar: path, X window, display. */
static const char kWindows[] = "{} {\n"
  "  set out {}\n"
  "  if {[info commands winfo] eq {} || ![winfo exists .]} {return}\n"
  "  foreach w [wm stackorder .] {\n"
  "    if {[winfo class $w] eq {Menu}} {continue}\n"
  "    if {[catch {$w cget -menu} m] || $m eq {} || ![winfo exists $m]} {continue}\n"
  "    append out $w \\x1f [expr {[winfo id $w]}] \\x1f [winfo screen $w] \\x1e\n"
  "  }\n"
  "  return $out\n"
  "}";

/* One menu and those below it.  refresh does what opening it would do: runs
   -postcommand, and announces every submenu with <<MenuSelect>> when the
   program listens to that. */
static const char kMenu[] = "{self m refresh bar depth} {\n"
  "  if {$depth > 12 || ![winfo exists $m] || [winfo class $m] ne {Menu}} {return}\n"
  "  set out {}\n"
  "  set clean [list \\x1e { } \\x1f { } \\n { }]\n"
  "  set listens 0\n"
  "  foreach tag [bindtags $m] {\n"
  "    if {[bind $tag <<MenuSelect>>] ne {}} {set listens 1}\n"
  "  }\n"
  "  set post [expr {$bar ? {} : [$m cget -postcommand]}]\n"
  "  if {$post ne {} || $listens} {append out D\\x1e}\n"
  "  if {$refresh && $post ne {}} {\n"
  "    if {[catch {uplevel #0 $post} message options]} {\n"
  "      after idle [concat [interp bgerror {}] [list $message $options]]\n"
  "    }\n"
  "    if {![winfo exists $m]} {return}\n"
  "  }\n"
  "  for {set i 0} {[string is integer -strict [$m index end]] && $i <= [$m index end]} {incr i} {\n"
  "    set type [$m type $i]\n"
  "    if {$type eq {tearoff}} {continue}\n"
  "    if {$type eq {separator}} {append out S\\x1e; continue}\n"
  "    if {$type eq {cascade} && $refresh && $listens} {\n"
  "      $m activate $i\n"
  "      event generate $m <<MenuSelect>>\n"
  "      if {![winfo exists $m]} {return}\n"
  "      if {$i > [$m index end]} {break}\n"
  "    }\n"
  "    set label [string map $clean [$m entrycget $i -label]]\n"
  "    if {$label eq {}} {continue}\n"
  "    set enabled [expr {[$m entrycget $i -state] ne {disabled}}]\n"
  "    if {$type eq {cascade}} {\n"
  "      append out M \\x1f $m \\x1f $i \\x1f $label \\x1f $enabled \\x1e\n"
  "      append out [apply $self $self [$m entrycget $i -menu] $refresh 0 [expr {$depth + 1}]] E \\x1e\n"
  "      continue\n"
  "    }\n"
  "    set state 0\n"
  "    if {$type in {checkbutton radiobutton}} {\n"
  "      set variable [$m entrycget $i -variable]\n"
  "      if {$variable ne {} && [info exists ::$variable] && ![array exists ::$variable]} {\n"
  "        set on [$m entrycget $i [expr {$type eq {radiobutton} ? {-value} : {-onvalue}}]]\n"
  "        set state [expr {[set ::$variable] eq $on}]\n"
  "      }\n"
  "    }\n"
  "    append out I \\x1f $m \\x1f $i \\x1f $label \\x1f"
  "      [string map $clean [$m entrycget $i -accelerator]] \\x1f $enabled \\x1f $state \\x1e\n"
  "  }\n"
  "  if {$refresh && $listens} {\n"
  "    $m activate none\n"
  "    event generate $m <<MenuSelect>>\n"
  "  }\n"
  "  return $out\n"
  "}";

/* The whole bar, and the Alt bindings that are in force where the user types. */
static const char kBar[] = "{walk w refresh} {\n"
  "  if {![winfo exists $w] || [set m [$w cget -menu]] eq {}} {error gone}\n"
  "  set out [apply $walk $walk $m $refresh 1 0]\n"
  "  foreach tag [bindtags [focus -lastfor $w]] {\n"
  "    foreach sequence [bind $tag] {\n"
  "      if {[string match <<* $sequence]} {set sequence [event info $sequence]}\n"
  "      foreach s $sequence {\n"
  "        if {[regexp {Alt-|Meta-|Mod1-|M1-|Option-} $s]} {append out K \\x1f $s \\x1e}\n"
  "      }\n"
  "    }\n"
  "  }\n"
  "  return $out\n"
  "}";

/* Tk draws a copy of the menu, a child of the window. */
static const char kClone[] = "{w} {\n"
  "  if {![winfo exists $w]} {return}\n"
  "  foreach c [winfo children $w] {\n"
  "    if {[winfo class $c] eq {Menu} && [$c cget -type] eq {menubar}} {return $c}\n"
  "  }\n"
  "}";

static const char kIsShown[] = "{w clone} {\n"
  "  set c [apply $clone $w]\n"
  "  expr {$c ne {} && [winfo height $c] > 1}\n"
  "}";

/* Only a new copy is laid out by the window again. */
static const char kShow[] = "{w} {\n"
  "  if {![winfo exists $w]} {return}\n"
  "  set m [$w cget -menu]\n"
  "  $w configure -menu {}\n"
  "  $w configure -menu $m\n"
  "}";

/* Empty while another program has the keyboard. */
static const char kFocus[] = "{m} {\n"
  "  if {[winfo exists $m]} {focus -displayof $m} else {return gone}\n"
  "}";

static const char kInvoke[] = "{m i} {\n"
  "  if {[winfo exists $m]} {uplevel #0 [list $m invoke $i]}\n"
  "}";

/* The scripts are kept as objects, so that Tcl compiles each only once. */
static void *object_from(const char *text)
{
  static const char *const scripts[] = { kWindows, kMenu, kBar, kClone, kIsShown, kShow, kFocus, kInvoke };
  static void *objects[sizeof scripts / sizeof scripts[0]];
  for (size_t i = 0; i < sizeof scripts / sizeof scripts[0]; i++)
    {
      if (text == scripts[i])
        {
          if (objects[i] == NULL)
            {
              objects[i] = gTcl.NewStringObj(text, -1);
              gTcl.DbIncrRefCount(objects[i], __FILE__, __LINE__);
            }
          return objects[i];
        }
    }
  return gTcl.NewStringObj(text, -1);
}

/* The timer would repeat a failure for ever. */
static void report(const char *message)
{
  static char last[256];
  if (strncmp(last, message, sizeof last - 1) != 0)
    {
      snprintf(last, sizeof last, "%s", message);
      fprintf(stderr, "tk-appmenu-do: %s\n", message);
    }
}

/* Runs a script with up to MAX_ARGUMENTS texts and returns a copy of its
   result, NULL when it failed.  is_programs: a failure is one of the program's
   own code and goes where the program reports those. */
static char *run(void *interp, const char *lambda, const char *const *arguments, int count, int is_programs)
{
  void *words[2 + MAX_ARGUMENTS];
  void *state;
  char *result = NULL;
  int code;

  words[0] = gTcl.NewStringObj("::apply", -1);
  words[1] = object_from(lambda);
  for (int i = 0; i < count; i++)
    {
      words[2 + i] = object_from(arguments[i]);
    }
  for (int i = 0; i < 2 + count; i++)
    {
      gTcl.DbIncrRefCount(words[i], __FILE__, __LINE__);
    }
  gTcl.Preserve(interp);
  /* The program may be between two commands of its own. */
  state = gTcl.SaveInterpState(interp, 0);
  code = gTcl.EvalObjv(interp, 2 + count, words, GAD_TCL_EVAL_GLOBAL);
  if (code == 0)
    {
      result = strdup(gTcl.GetString(gTcl.GetObjResult(interp)));
    }
  else if (is_programs)
    {
      gTcl.BackgroundException(interp, code);
    }
  else
    {
      report(gTcl.GetString(gTcl.GetObjResult(interp)));
    }
  gTcl.RestoreInterpState(interp, state);
  gTcl.Release(interp);
  for (int i = 0; i < 2 + count; i++)
    {
      gTcl.DbDecrRefCount(words[i], __FILE__, __LINE__);
    }
  return result;
}

#pragma mark Loop

typedef struct
{
  GadTclEvent event;
  int (*fn)(void *);
  void *data;
} Task;

static int (*gTick)(void *);
/* A program's -postcommand may process events; the poller must not drop the
   window that is being read then. */
static int gReading;

static int run_task(GadTclEvent *event, int flags)
{
  Task *task = (Task *)event;
  (void)flags;
  task->fn(task->data);
  return 1;
}

/* Tcl frees the event once it ran. */
static unsigned idle_add(int (*fn)(void *), void *data)
{
  Task *task = gTcl.Alloc(sizeof *task);
  memset(task, 0, sizeof *task);
  task->event.proc = run_task;
  task->fn = fn;
  task->data = data;
  gTcl.ThreadQueueEvent(gThread, &task->event, QUEUE_TAIL);
  gTcl.ThreadAlert(gThread);
  return 1;
}

static void timer(void *unused)
{
  (void)unused;
  gTcl.CreateTimerHandler(TICK_MS, timer, NULL);
  if (!gReading)
    {
      gTick(NULL);
    }
}

static unsigned timeout_add(unsigned ms, int (*fn)(void *), void *data)
{
  (void)data;
  gTick = fn;
  gTcl.CreateTimerHandler((int)ms, timer, NULL);
  return 1;
}

#pragma mark Windows

typedef struct Window
{
  unsigned long xid;
  void *interp;
  char *path;
  struct Window *next;
} Window;

typedef struct
{
  void *interp;
  void *tk;
} Interp;

static Interp gInterps[MAX_INTERPS];
static int gInterpCount;
static int has_interp(void *interp)
{
  for (int i = 0; i < gInterpCount; i++)
    {
      if (gInterps[i].interp == interp)
        {
          return 1;
        }
    }
  return 0;
}

static Window *gWindows;
static xcb_connection_t *gX;

/* The window manager knows the window Tk puts around a toplevel and its menu
   bar, not the toplevel's own. */
static unsigned long wrapper_of(unsigned long window)
{
  xcb_query_tree_reply_t *reply = xcb_query_tree_reply(gX, xcb_query_tree(gX, (xcb_window_t)window), NULL);
  unsigned long parent = reply && reply->parent != reply->root ? reply->parent : 0;
  free(reply);
  return parent;
}

/* Tk does not say which process a window belongs to, and Menu.app looks the
   program up by that. */
static void set_pid(unsigned long window)
{
  static const char name[] = "_NET_WM_PID";
  uint32_t pid = (uint32_t)getpid();
  xcb_intern_atom_reply_t *atom = xcb_intern_atom_reply(gX, xcb_intern_atom(gX, 0, sizeof name - 1, name), NULL);
  if (atom != NULL)
    {
      xcb_change_property(gX, XCB_PROP_MODE_REPLACE, (xcb_window_t)window, atom->atom, XCB_ATOM_CARDINAL, 32, 1, &pid);
      xcb_flush(gX);
    }
  free(atom);
}

static Window *window_with_id(void *bar)
{
  Window *w = gWindows;
  while (w != NULL && w->xid != (unsigned long)bar)
    {
      w = w->next;
    }
  return w;
}

static void forget_windows(void)
{
  while (gWindows != NULL)
    {
      Window *next = gWindows->next;
      free(gWindows->path);
      free(gWindows);
      gWindows = next;
    }
}

static void enumerate(void (*found)(void *bar, void *window, unsigned long xid, void *ctx), void *ctx)
{
  forget_windows();
  for (int i = 0; i < gInterpCount; i++)
    {
      char *list = run(gInterps[i].interp, kWindows, NULL, 0, 0);
      char *next = list;
      while (next != NULL && *next != '\0')
        {
          char *path = next;
          char *id = strchr(path, GAD_TK_FIELD);
          char *screen;
          Window *w;
          next = strchr(next, GAD_TK_RECORD);
          if (id == NULL || next == NULL)
            {
              break;
            }
          *id++ = '\0';
          *next++ = '\0';
          screen = strchr(id, GAD_TK_FIELD);
          if (gX == NULL && screen != NULL)
            {
              /* wish -display names a server that $DISPLAY does not. */
              gX = xcb_connect(screen + 1, NULL);
            }
          w = calloc(1, sizeof *w);
          if (w != NULL)
            {
              w->xid = xcb_connection_has_error(gX) ? 0 : wrapper_of(strtoul(id, NULL, 10));
              w->interp = gInterps[i].interp;
              w->path = strdup(path);
              w->next = gWindows;
              gWindows = w;
            }
        }
      free(list);
    }
  for (Window *w = gWindows; w != NULL; w = w->next)
    {
      if (w->xid != 0)
        {
          set_pid(w->xid);
          found((void *)w->xid, (void *)w->xid, w->xid, ctx);
        }
    }
}

static GadNode *build(void *bar, void *window, int mode, int *dynamic)
{
  Window *w = window_with_id(bar);
  char *path = w ? strdup(w->path) : NULL;
  const char *arguments[] = { kMenu, path, mode == GAD_BUILD_REFRESH ? "1" : "0" };
  char *records;
  GadNode *tree = NULL;
  (void)window;
  if (path == NULL)
    {
      return NULL;
    }
  gReading++;
  records = run(w->interp, kBar, arguments, 3, 0);
  gReading--;
  if (records != NULL && records[0] != '\0')
    {
      tree = gad_tk_tree(records, w->interp, dynamic);
    }
  free(records);
  free(path);
  return tree;
}

#pragma mark Menu bar in the window

/* Tk_GeomMgr */
typedef struct
{
  const char *name;
  void (*request)(void *data, void *window);
  void (*lost)(void *data, void *window);
} GeometryManager;

static void ignore_request(void *data, void *window)
{
  (void)data;
  (void)window;
}

static int is_shown(void *bar, void *window)
{
  Window *w = window_with_id(bar);
  const char *arguments[] = { w ? w->path : "", kClone };
  char *result = w ? run(w->interp, kIsShown, arguments, 2, 0) : NULL;
  int shown = result != NULL && result[0] == '1';
  (void)window;
  free(result);
  return shown;
}

/* The bar asks for one pixel, the least a window gives it, and is then no
   longer heard when it asks for more.  The window keeps its -menu, so nothing
   the program asks for changes, and its keys work as before. */
static void hide(Window *w)
{
  static const GeometryManager deaf = { "menubar", ignore_request, NULL };
  const char *arguments[] = { w->path };
  char *path = run(w->interp, kClone, arguments, 1, 0);
  void *(*main_window)(void *interp);
  void *(*name_to_window)(void *interp, const char *path, void *main);
  void (*request)(void *window, int width, int height);
  void (*manage)(void *window, const GeometryManager *manager, void *data);
  void *clone, *tk = NULL;

  for (int i = 0; i < gInterpCount; i++)
    {
      if (gInterps[i].interp == w->interp)
        {
          tk = gInterps[i].tk;
        }
    }
  *(void **)&main_window = dlsym(tk, "Tk_MainWindow");
  *(void **)&name_to_window = dlsym(tk, "Tk_NameToWindow");
  *(void **)&request = dlsym(tk, "Tk_GeometryRequest");
  *(void **)&manage = dlsym(tk, "Tk_ManageGeometry");
  if (path != NULL && path[0] != '\0' && main_window && name_to_window && request && manage)
    {
      void *state = gTcl.SaveInterpState(w->interp, 0);
      clone = name_to_window(w->interp, path, main_window(w->interp));
      gTcl.RestoreInterpState(w->interp, state);
      if (clone != NULL)
        {
          request(clone, 1, 1);
          manage(clone, &deaf, NULL);
        }
    }
  free(path);
}

static void set_shown(void *bar, void *window, int shown)
{
  Window *w = window_with_id(bar);
  (void)window;
  if (w == NULL)
    {
      return;
    }
  if (shown)
    {
      const char *arguments[] = { w->path };
      free(run(w->interp, kShow, arguments, 1, 1));
    }
  else
    {
      hide(w);
    }
}

typedef struct Choice
{
  struct Choice *next;
  int waits;
  GadTkTarget target;
} Choice;

static Choice *gFirstChoice, **gLastChoice = &gFirstChoice;

/* While the keys of a shortcut are down, Menu.app has grabbed the keyboard and
   Tk says that no widget has the focus.  Items like "tk_textCut [focus]" would
   do nothing, so an item waits for the focus, though not for ever: the
   keys can be held down.  Choices keep their order. */
static void make_choices(void *unused)
{
  (void)unused;
  while (gFirstChoice != NULL)
    {
      Choice *choice = gFirstChoice;
      const GadTkTarget *target = &choice->target;
      char index[16];
      const char *arguments[] = { target->menu, index };
      if (has_interp(target->interp))
        {
          char *focus = run(target->interp, kFocus, arguments, 1, 0);
          int waiting = focus != NULL && focus[0] == '\0' && choice->waits++ < MAX_FOCUS_WAITS;
          free(focus);
          if (waiting)
            {
              gTcl.CreateTimerHandler(FOCUS_WAIT_MS, make_choices, NULL);
              return;
            }
        }
      gFirstChoice = choice->next;
      if (gFirstChoice == NULL)
        {
          gLastChoice = &gFirstChoice;
        }
      if (has_interp(target->interp))
        {
          snprintf(index, sizeof index, "%d", target->index);
          /* The item may run a dialog, and the next choice then comes from
             the event loop within. */
          free(run(target->interp, kInvoke, arguments, 2, 1));
        }
      free(choice);
    }
}

static void activate(void *widget)
{
  const GadTkTarget *target = widget;
  size_t length = strlen(target->menu) + 1;
  Choice *choice = calloc(1, sizeof *choice + length);
  int is_first = gFirstChoice == NULL;
  if (choice == NULL)
    {
      return;
    }
  choice->target.interp = target->interp;
  choice->target.index = target->index;
  memcpy(choice->target.menu, target->menu, length);
  *gLastChoice = choice;
  gLastChoice = &choice->next;
  if (is_first)
    {
      make_choices(NULL);
    }
}

static const GadToolkit gToolkit = { enumerate, build, is_shown, set_shown, activate };

static void interp_deleted(void *data, void *interp)
{
  (void)data;
  for (int i = 0; i < gInterpCount; i++)
    {
      if (gInterps[i].interp == interp)
        {
          gInterps[i] = gInterps[--gInterpCount];
          break;
        }
    }
  /* A program can go on without its windows, and without an event loop that
     would notice. */
  if (!gReading)
    {
      gTick(NULL);
    }
}

/* Called on the interpreter's thread, once per interpreter with a menu bar. */
__attribute__((visibility("default")))
void gad_tk_start(const GadTcl *tcl, void *interp, void *tk)
{
  int first = gThread == NULL;
  if (first)
    {
      gTcl = *tcl;
      gThread = tcl->GetCurrentThread();
    }
  else if (tcl->GetCurrentThread() != gThread || tcl->EvalObjv != gTcl.EvalObjv || gInterpCount == MAX_INTERPS)
    {
      fprintf(stderr, "tk-appmenu-do: only the first Tk thread of a program hands over its menus\n");
      return;
    }
  gInterps[gInterpCount].interp = interp;
  gInterps[gInterpCount++].tk = tk;
  tcl->CallWhenDeleted(interp, interp_deleted, NULL);
  if (first)
    {
      gad_poller_start(&gToolkit, idle_add, timeout_add, TICK_MS);
    }
}
