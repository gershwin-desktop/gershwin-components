/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* tk_getOpenFile, tk_getSaveFile and tk_chooseDirectory shown as the
 * desktop's own panels.  The options are read and the answer is given with
 * scripts in the program's interpreter, so the program gets the errors and
 * the results Tk would give it; only the panel itself is asked for in C.
 *
 * Tk's dialogs wait for the user in the event loop, and so does this: the
 * windows of the program are drawn while the panel is open, but get no
 * keys and no clicks, as with Tk's dialog, which grabs them. */

#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "gad.h"
#include "menu.h"
#include "panelclient.h"
#include "tcl.h"

/* The server has this long to say that it shows the panel. */
#define CONNECT_MS 200
#define MAX_WORDS 64
#define MAX_FILTERS 64
#define MAX_PATTERNS 512
/* TCL_QUEUE_TAIL */
#define QUEUE_TAIL 0
/* Tk_RestrictAction */
enum { TK_DEFER_EVENT, TK_PROCESS_EVENT, TK_DISCARD_EVENT };
/* X event types from KeyPress to LeaveNotify are input. */
enum { FIRST_INPUT_EVENT = 2, LAST_INPUT_EVENT = 8 };

static GadTcl gTcl;
static void *gThread;

/* The options as Tk on X11 knows them, read into records the C side reads:
   a letter, fields split by \x1f, records ended by \x1e.  An empty answer
   means that Tk shows its own dialog (another windowing system). */
static const char kOptions[] = "{kind args} {\n"
  "  if {[tk windowingsystem] ne {x11}} {return}\n"
  "  set known [dict create open {-defaultextension -filetypes -initialdir -initialfile -message -multiple -parent"
  " -title -typevariable} save {-confirmoverwrite -defaultextension -filetypes -initialdir -initialfile -message"
  " -parent -title -typevariable} folder {-initialdir -message -mustexist -parent -title}]\n"
  "  array set o {-parent . -title {} -initialdir {} -initialfile {} -multiple 0 -filetypes {} -typevariable {}"
  " -defaultextension {} -confirmoverwrite 1 -mustexist 0 -message {}}\n"
  "  set names [dict get $known $kind]\n"
  "  if {[llength $args] % 2} {error \"value for \\\"[lindex $args end]\\\" missing\"}\n"
  "  foreach {option value} $args {\n"
  "    if {$option ni $names} {\n"
  "      error \"bad option \\\"$option\\\": must be [join [lrange $names 0 end-1] {, }], or [lindex $names end]\"\n"
  "    }\n"
  "    set o($option) $value\n"
  "  }\n"
  "  foreach option {-multiple -confirmoverwrite -mustexist} {\n"
  "    if {![string is boolean -strict $o($option)]} {\n"
  "      error \"expected boolean value but got \\\"$o($option)\\\"\"\n"
  "    }\n"
  "  }\n"
  "  if {![winfo exists $o(-parent)]} {error \"bad window path name \\\"$o(-parent)\\\"\"}\n"
  "  set out {}\n"
  "  set top [winfo toplevel $o(-parent)]\n"
  "  if {[winfo ismapped $top]} {append out P \\x1f [wm frame $top] \\x1e}\n"
  "  append out T \\x1f $o(-title) \\x1e\n"
  "  append out U \\x1f [expr {$kind eq {open} && $o(-multiple)}] \\x1e\n"
  "  append out O \\x1f [expr {!!$o(-confirmoverwrite)}] \\x1e\n"
  "  set dir [pwd]\n"
  "  if {$o(-initialdir) ne {} && [file isdirectory $o(-initialdir)]} {set dir [file normalize $o(-initialdir)]}\n"
  "  set name $o(-initialfile)\n"
  "  if {$name ne {} && [file tail $name] ne $name} {\n"
  "    if {[file isdirectory [file dirname $name]]} {set dir [file normalize [file dirname $name]]}\n"
  "    set name [file tail $name]\n"
  "  }\n"
  "  append out F \\x1f $dir \\x1e\n"
  "  if {$name ne {}} {\n"
  "    if {$kind eq {save}} {append out N \\x1f $name \\x1e} else {append out I \\x1f [file join $dir $name] \\x1e}\n"
  "  }\n"
  "  set types {}\n"
  "  foreach type $o(-filetypes) {\n"
  "    set patterns {}\n"
  "    foreach e [lindex $type 1] {\n"
  "      if {$e in {* *.* {}}} {lappend patterns *\n"
  "      } elseif {[string first * $e] >= 0} {lappend patterns $e\n"
  "      } elseif {[string index $e 0] eq {.}} {lappend patterns *$e\n"
  "      } else {lappend patterns *.$e}\n"
  "    }\n"
  "    if {$patterns eq {}} {continue}\n"
  "    dict lappend types [lindex $type 0] {*}$patterns\n"
  "  }\n"
  "  set current [expr {[dict size $types] ? 0 : -1}]\n"
  "  if {$o(-typevariable) ne {} && [info exists ::$o(-typevariable)]} {\n"
  "    set i [lsearch -exact [dict keys $types] [set ::$o(-typevariable)]]\n"
  "    if {$i >= 0} {set current $i}\n"
  "  }\n"
  "  dict for {type patterns} $types {append out L \\x1f $type \\x1f [join [lsort -unique $patterns] \\x1f] \\x1e}\n"
  "  append out C \\x1f $current \\x1e\n"
  "  set extension $o(-defaultextension)\n"
  "  if {$extension ne {} && [string index $extension 0] ne {.}} {set extension .$extension}\n"
  "  append out S \\x1f [list $kind $o(-typevariable) $extension $o(-multiple) [dict keys $types]] \\x1e\n"
  "  return $out\n"
  "}";

/* The paths as Tk returns them, and the chosen type in -typevariable. */
static const char kAnswer[] = "{state paths filter} {\n"
  "  lassign $state kind variable extension multiple types\n"
  "  set paths [split $paths \\x1e]\n"
  "  if {$variable ne {} && $filter >= 0 && $filter < [llength $types]} {\n"
  "    upvar #0 $variable type\n"
  "    set type [lindex $types $filter]\n"
  "  }\n"
  "  if {$kind eq {save} && $extension ne {} && [file extension [lindex $paths 0]] eq {}} {\n"
  "    set paths [list [lindex $paths 0]$extension]\n"
  "  }\n"
  "  if {$kind eq {open} && $multiple} {return $paths}\n"
  "  return [lindex $paths 0]\n"
  "}";

typedef struct
{
  GadTclEvent event;
  int (*fn)(void *);
  void *data;
} Task;

static int run_task(GadTclEvent *event, int flags)
{
  Task *task = (Task *)event;
  (void)flags;
  task->fn(task->data);
  return 1;
}

/* From the thread that talked to the server; Tcl frees the event. */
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

typedef struct
{
  atomic_int done;
  GadPanelReply *reply;
} Wait;

static void panel_closed(GadPanelReply *reply, void *ctx)
{
  Wait *wait = ctx;
  wait->reply = reply;
  atomic_store(&wait->done, 1);
}

static int ignore_input(void *unused, void *event)
{
  int type = *(int *)event;
  (void)unused;
  return type >= FIRST_INPUT_EVENT && type <= LAST_INPUT_EVENT ? TK_DISCARD_EVENT : TK_PROCESS_EVENT;
}

static void *new_word(const char *text)
{
  void *word = gTcl.NewStringObj(text, -1);
  gTcl.DbIncrRefCount(word, __FILE__, __LINE__);
  return word;
}

/* Runs a lambda with arguments: those of the words that are strings, then
   the words themselves.  Leaves the result or the error in the interpreter. */
static int run(void *interp, const char *lambda, const char *const *texts, int count, int nwords,
               void *const *words)
{
  void *all[MAX_WORDS];
  int n = 0, code;
  if (2 + count + nwords > MAX_WORDS)
    {
      gTcl.SetObjResult(interp, gTcl.NewStringObj("too many arguments", -1));
      return 1;
    }
  all[n++] = new_word("::apply");
  all[n++] = new_word(lambda);
  for (int i = 0; i < count; i++)
    {
      all[n++] = new_word(texts[i]);
    }
  for (int i = 0; i < nwords; i++)
    {
      all[n] = words[i];
      gTcl.DbIncrRefCount(all[n++], __FILE__, __LINE__);
    }
  code = gTcl.EvalObjv(interp, n, all, 0);
  for (int i = 0; i < n; i++)
    {
      gTcl.DbDecrRefCount(all[i], __FILE__, __LINE__);
    }
  return code;
}

/* A panel request whose texts are parts of the records of kOptions. */
typedef struct
{
  GadPanelRequest panel;
  GadPanelFilter filters[MAX_FILTERS];
  char *patterns[MAX_PATTERNS];
  int npatterns;
} Request;

/* Fills the request from the records of kOptions, which it then points into;
   returns the state that kAnswer needs, also in records, or NULL. */
static const char *read_options(char *records, Request *request)
{
  const char *state = NULL;
  for (char *record = records, *end; (end = strchr(record, GAD_TK_RECORD)) != NULL; record = end + 1)
    {
      char *value = record[0] != '\0' && record[1] == GAD_TK_FIELD ? record + 2 : NULL;
      *end = '\0';
      if (value == NULL)
        {
          continue;
        }
      switch (record[0])
        {
        case 'P':
          request->panel.parent_window = strtoul(value, NULL, 0);
          break;
        case 'T':
          request->panel.title = value;
          break;
        case 'U':
          request->panel.allows_multiple = atoi(value);
          break;
        case 'O':
          request->panel.confirm_overwrite = atoi(value);
          break;
        case 'F':
          request->panel.folder = value;
          break;
        case 'N':
          request->panel.name = value;
          break;
        case 'I':
          request->panel.file = value;
          break;
        case 'C':
          request->panel.current_filter = atoi(value);
          break;
        case 'L':
          {
            char *pattern = strchr(value, GAD_TK_FIELD);
            GadPanelFilter *filter;
            if (request->panel.nfilters == MAX_FILTERS)
              {
                break;
              }
            filter = &request->filters[request->panel.nfilters++];
            filter->name = value;
            filter->patterns = &request->patterns[request->npatterns];
            if (pattern != NULL)
              {
                *pattern++ = '\0';
              }
            while (pattern != NULL && request->npatterns < MAX_PATTERNS)
              {
                char *next = strchr(pattern, GAD_TK_FIELD);
                if (next != NULL)
                  {
                    *next++ = '\0';
                  }
                request->patterns[request->npatterns++] = pattern;
                filter->npatterns++;
                pattern = next;
              }
            break;
          }
        case 'S':
          state = value;
          break;
        default:
          break;
        }
    }
  request->panel.filters = request->filters;
  return state;
}

static char *joined_paths(const GadPanelReply *reply)
{
  size_t length = 1;
  char *text;
  for (int i = 0; i < reply->npaths; i++)
    {
      length += strlen(reply->paths[i]) + 1;
    }
  text = calloc(1, length);
  for (int i = 0; text != NULL && i < reply->npaths; i++)
    {
      if (i > 0)
        {
          strcat(text, "\x1e");
        }
      strcat(text, reply->paths[i]);
    }
  return text;
}

/* -1: the program shows Tk's own dialog.  Otherwise a Tcl return code, with
   the result in the interpreter. */
__attribute__((visibility("default")))
int gad_tk_file_dialog(const GadTcl *tcl, void *tk, void *interp, int kind, int count, void *const *words);
int gad_tk_file_dialog(const GadTcl *tcl, void *tk, void *interp, int kind, int count, void *const *words)
{
  static const char *const kinds[] = { "open", "save", "folder" };
  static const int modes[] = { GAD_PANEL_OPEN, GAD_PANEL_SAVE, GAD_PANEL_FOLDER };
  void *(*restrict_events)(void *proc, void *arg, void **previous_arg);
  void *previous, *previous_arg = NULL, *ignored;
  Request request;
  Wait wait = { 0, NULL };
  char *records, id[32];
  const char *state;
  int code;

  if (gThread == NULL)
    {
      gTcl = *tcl;
      gThread = tcl->GetCurrentThread();
      gad_foundation_init();
      gad_panel_init(idle_add);
    }
  else if (tcl->GetCurrentThread() != gThread || tcl->EvalObjv != gTcl.EvalObjv)
    {
      /* Answers come back to one thread only. */
      return -1;
    }
  *(void **)&restrict_events = dlsym(tk, "Tk_RestrictEvents");
  if (restrict_events == NULL)
    {
      return -1;
    }

  code = run(interp, kOptions, &kinds[kind], 1, count - 1, words + 1);
  if (code != 0)
    {
      return code;
    }
  records = strdup(gTcl.GetString(gTcl.GetObjResult(interp)));
  if (records == NULL || records[0] == '\0')
    {
      free(records);
      return -1;
    }
  memset(&request, 0, sizeof request);
  request.panel.mode = modes[kind];
  request.panel.current_filter = -1;
  state = read_options(records, &request);
  if (state == NULL || !gad_panel_run(&request.panel, CONNECT_MS, id, panel_closed, &wait))
    {
      free(records);
      return -1;
    }
  previous = restrict_events((void *)ignore_input, NULL, &previous_arg);
  while (!atomic_load(&wait.done))
    {
      gTcl.DoOneEvent(0);
    }
  restrict_events(previous, previous_arg, &ignored);

  if (wait.reply != NULL && wait.reply->ok)
    {
      char filter[16];
      char *paths = joined_paths(wait.reply);
      const char *arguments[] = { state, paths ? paths : "", filter };
      snprintf(filter, sizeof filter, "%d", wait.reply->current_filter);
      code = run(interp, kAnswer, arguments, 3, 0, NULL);
      free(paths);
    }
  else
    {
      gTcl.SetObjResult(interp, gTcl.NewStringObj("", 0));
      code = 0;
    }
  gad_panel_reply_free(wait.reply);
  free(records);
  return code;
}
