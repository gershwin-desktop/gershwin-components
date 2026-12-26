/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Loaded with LD_PRELOAD into every program the desktop starts.  It has no
 * constructor and no thread, so a program without Tcl never runs any of it.
 * Its one exported symbol is Tcl_CreateInterp, which every program that uses a
 * shared Tcl calls first (wish, tclsh, Python's _tkinter); it only passes the
 * call on and asks Tcl to report when Tk is added to that interpreter.  Then it
 * waits until a window has a menu bar and loads the code that hands it over.
 * It also takes the place of Tk's file dialogs, and loads the code that asks
 * the desktop's panels for them when the program first shows one. */

#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "tcl.h"

#define LOOK_MS 300

enum { DIALOG_OPEN, DIALOG_SAVE, DIALOG_FOLDER, DIALOGS };

struct Watched;
typedef struct
{
  struct Watched *watched;
  int kind;
} Dialog;

typedef struct Watched
{
  void *interp;
  void *tk;
  GadTcl tcl;
  void *timer;
  Dialog dialogs[DIALOGS];
} Watched;

static void *library_of(void *address)
{
  Dl_info where;
  /* NOLOAD: only another handle to what the program runs already.  The name of
     the program itself is no library, and its symbols are found without one. */
  void *library = dladdr(address, &where) ? dlopen(where.dli_fname, RTLD_LAZY | RTLD_NOLOAD) : NULL;
  return library ? library : RTLD_DEFAULT;
}

static void *load_core(const char *symbol)
{
  char path[1024];
  char *slash;
  Dl_info where;
  void *core, *start;
  if (!dladdr((void *)load_core, &where) || strlen(where.dli_fname) >= sizeof path - 40)
    {
      return NULL;
    }
  strcpy(path, where.dli_fname);
  slash = strrchr(path, '/');
  if (slash == NULL)
    {
      return NULL;
    }
  strcpy(slash, "/libgad-tk-core.so");
  core = dlopen(path, RTLD_NOW | RTLD_LOCAL);
  start = core ? dlsym(core, symbol) : NULL;
  if (start == NULL)
    {
      fprintf(stderr, "tk-appmenu-do: %s\n", dlerror());
    }
  return start;
}

static void interp_deleted(void *data, void *interp)
{
  Watched *watched = data;
  (void)interp;
  if (watched->timer != NULL)
    {
      watched->tcl.DeleteTimerHandler(watched->timer);
    }
  free(watched);
}

/* The first menu bar of a program often comes after its first window. */
static void look_for_menu_bar(void *data)
{
  static const char script[] = "apply {{} {\n"
    "  if {[info commands winfo] eq {} || [info commands wm] eq {} || ![winfo exists .]} {return}\n"
    "  foreach w [wm stackorder .] {\n"
    "    if {[winfo class $w] eq {Menu}} {continue}\n"
    "    if {![catch {$w cget -menu} m] && $m ne {} && [winfo exists $m]} {return $w}\n"
    "  }\n"
    "}}";
  Watched *watched = data;
  const GadTcl *tcl = &watched->tcl;
  void *interp = watched->interp;
  int found;
  watched->timer = NULL;
  tcl->Preserve(interp);
  {
    void *state = tcl->SaveInterpState(interp, 0);
    found = tcl->EvalEx(interp, script, -1, GAD_TCL_EVAL_GLOBAL) == 0
            && tcl->GetString(tcl->GetObjResult(interp))[0] != '\0';
    tcl->RestoreInterpState(interp, state);
  }
  if (found)
    {
      void (*start)(const GadTcl *, void *, void *);
      *(void **)&start = load_core("gad_tk_start");
      if (start != NULL)
        {
          start(tcl, interp, watched->tk);
        }
    }
  else
    {
      watched->timer = tcl->CreateTimerHandler(LOOK_MS, look_for_menu_bar, watched);
    }
  tcl->Release(interp);
}

/* What Tk itself does on X11, for when the desktop shows no panel. */
static const char kOwnDialog[] = "{kind args} {\n"
  "  if {$kind eq {folder}} {return [::tk::dialog::file::chooseDir:: {*}$args]}\n"
  "  if {$::tk_strictMotif} {return [::tk::MotifFDialog $kind {*}$args]}\n"
  "  return [::tk::dialog::file:: $kind {*}$args]\n"
  "}";

/* tk_getOpenFile, tk_getSaveFile and tk_chooseDirectory.  The core answers
   -1 when the desktop has no panel to show. */
static int file_dialog(void *data, void *interp, int count, void *const *words)
{
  static const char *const kinds[] = { "open", "save", "folder" };
  static int (*panel)(const GadTcl *, void *tk, void *interp, int kind, int count, void *const *words);
  static int loaded;
  Dialog *dialog = data;
  const GadTcl *tcl = &dialog->watched->tcl;
  void **own;
  int code;

  if (!loaded)
    {
      loaded = 1;
      *(void **)&panel = load_core("gad_tk_file_dialog");
    }
  if (panel != NULL)
    {
      code = panel(tcl, dialog->watched->tk, interp, dialog->kind, count, words);
      if (code != -1)
        {
          return code;
        }
    }
  own = malloc(sizeof *own * (size_t)(count + 2));
  if (own == NULL)
    {
      return 1;
    }
  own[0] = tcl->NewStringObj("::apply", -1);
  own[1] = tcl->NewStringObj(kOwnDialog, -1);
  own[2] = tcl->NewStringObj(kinds[dialog->kind], -1);
  for (int i = 0; i < 3; i++)
    {
      tcl->DbIncrRefCount(own[i], __FILE__, __LINE__);
    }
  for (int i = 1; i < count; i++)
    {
      own[i + 2] = words[i];
    }
  code = tcl->EvalObjv(interp, count + 2, own, 0);
  for (int i = 0; i < 3; i++)
    {
      tcl->DbDecrRefCount(own[i], __FILE__, __LINE__);
    }
  free(own);
  return code;
}

/* Tk defines its file dialogs in tk.tcl only where none is there yet, which
   is after tk_version is set.  Windows and the other systems have dialogs of
   their own in C before that, and keep them. */
static void take_file_dialogs(Watched *watched)
{
  static const char *const names[] = { "tk_getOpenFile", "tk_getSaveFile", "tk_chooseDirectory" };
  GadTclCmdInfo info;
  if (getenv("GAD_NO_FILE_PANELS") != NULL)
    {
      return;
    }
  for (int kind = 0; kind < DIALOGS; kind++)
    {
      if (watched->tcl.GetCommandInfo(watched->interp, names[kind], &info) == 0)
        {
          watched->dialogs[kind].watched = watched;
          watched->dialogs[kind].kind = kind;
          watched->tcl.CreateObjCommand(watched->interp, names[kind], file_dialog, &watched->dialogs[kind], NULL);
        }
    }
}

/* tk_version is set once Tk made its commands. */
static char *tk_arrived(void *data, void *interp, const char *name, const char *index, int flags)
{
  Watched *watched = data;
  GadTclCmdInfo info;
  (void)name;
  (void)index;
  (void)flags;
  if (watched->tk == NULL && watched->tcl.GetCommandInfo(interp, "winfo", &info) == 1)
    {
      watched->tk = library_of(info.objProc);
      if (watched->tk == RTLD_DEFAULT)
        {
          /* NULL stands for "not there yet" here. */
          watched->tk = dlopen(NULL, RTLD_LAZY);
        }
      watched->timer = watched->tcl.CreateTimerHandler(LOOK_MS, look_for_menu_bar, watched);
      take_file_dialogs(watched);
    }
  return NULL;
}

__attribute__((visibility("default"))) void *Tcl_CreateInterp(void)
{
  /* Tk calls through a table Tcl gave it and is not linked with Tcl, so it
     gets the one its program uses. */
  static void *(*known)(void);
  void *caller = library_of(__builtin_return_address(0));
  void *library, *interp;
  void *(*create)(void);
  Watched *watched;

  /* The library that calls is asked first: it knows its own Tcl, also when it
     was loaded for itself alone, as Python does. */
  *(void **)&create = caller == RTLD_DEFAULT ? NULL : dlsym(caller, "Tcl_CreateInterp");
  if (create == NULL || create == Tcl_CreateInterp)
    {
      *(void **)&create = dlsym(RTLD_NEXT, "Tcl_CreateInterp");
    }
  if (create == NULL)
    {
      create = known;
    }
  if (create == NULL)
    {
      fprintf(stderr, "tk-appmenu-do: Tcl_CreateInterp is missing\n");
      abort();
    }
  known = create;
  interp = create();
  library = library_of(*(void **)&create);
  watched = calloc(1, sizeof *watched);
  if (watched == NULL || !gad_tcl_find(&watched->tcl, library))
    {
      free(watched);
      return interp;
    }
  watched->interp = interp;
  watched->tcl.CallWhenDeleted(interp, interp_deleted, watched);
  watched->tcl.TraceVar2(interp, "tk_version", NULL,
                         GAD_TCL_GLOBAL_ONLY | GAD_TCL_TRACE_WRITES, tk_arrived, watched);
  return interp;
}
