/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef GAD_TK_TCL_H
#define GAD_TK_TCL_H

#include <dlfcn.h>
#include <stddef.h>

/* The part of Tcl's C interface that is used, resolved by name in the Tcl the
 * program runs.  8.6 has int where 9.0 has ptrdiff_t; the calling conventions
 * pass both in a register of their own, and only -1 and small numbers go in.
 * Functions that write a length through a pointer are left out for that
 * reason, and so are fields of Tcl's structures. */
#define GAD_TCL_GLOBAL_ONLY 1
#define GAD_TCL_TRACE_WRITES 0x20
#define GAD_TCL_EVAL_GLOBAL 0x20000

/* Bigger than Tcl_CmdInfo, whose first two fields are the same in 8.6 and 9.0. */
typedef struct
{
  int isNativeObjectProc;
  void *objProc;
  void *rest[14];
} GadTclCmdInfo;

typedef struct GadTclEvent
{
  int (*proc)(struct GadTclEvent *event, int flags);
  struct GadTclEvent *next;
} GadTclEvent;

#define GAD_TCL_FUNCTIONS(F) \
  F(void *, Alloc, (size_t)) \
  F(void, BackgroundException, (void *interp, int code)) \
  F(void, CallWhenDeleted, (void *interp, void (*)(void *, void *), void *)) \
  F(void *, CreateObjCommand, (void *interp, const char *name, \
                               int (*)(void *, void *, int, void *const *), void *, void (*)(void *))) \
  F(void *, CreateTimerHandler, (int ms, void (*)(void *), void *)) \
  F(void, DbDecrRefCount, (void *obj, const char *file, int line)) \
  F(void, DbIncrRefCount, (void *obj, const char *file, int line)) \
  F(void, DeleteTimerHandler, (void *token)) \
  F(int, DoOneEvent, (int flags)) \
  F(int, EvalEx, (void *interp, const char *script, ptrdiff_t length, int flags)) \
  F(int, EvalObjv, (void *interp, ptrdiff_t count, void *const *words, int flags)) \
  F(int, GetCommandInfo, (void *interp, const char *name, GadTclCmdInfo *info)) \
  F(void *, GetCurrentThread, (void)) \
  F(void *, GetObjResult, (void *interp)) \
  F(char *, GetString, (void *obj)) \
  F(void *, NewStringObj, (const char *bytes, ptrdiff_t length)) \
  F(void, Preserve, (void *data)) \
  F(void, Release, (void *data)) \
  F(int, RestoreInterpState, (void *interp, void *state)) \
  F(void *, SaveInterpState, (void *interp, int status)) \
  F(void, SetObjResult, (void *interp, void *obj)) \
  F(void, ThreadAlert, (void *thread)) \
  F(void, ThreadQueueEvent, (void *thread, GadTclEvent *event, int position)) \
  F(int, TraceVar2, (void *interp, const char *name, const char *index, int flags, \
                     char *(*)(void *, void *, const char *, const char *, int), void *))

typedef struct GadTcl
{
#define GAD_TCL_FIELD(result, name, arguments) result (*name) arguments;
  GAD_TCL_FUNCTIONS(GAD_TCL_FIELD)
#undef GAD_TCL_FIELD
} GadTcl;

/* Returns 0 when the Tcl in library lacks one of them (older than 8.6). */
static inline int gad_tcl_find(GadTcl *tcl, void *library)
{
#define GAD_TCL_FIND(result, name, arguments) \
  *(void **)&tcl->name = dlsym(library, "Tcl_" #name); \
  if (tcl->name == NULL) \
    { \
      return 0; \
    }
  GAD_TCL_FUNCTIONS(GAD_TCL_FIND)
#undef GAD_TCL_FIND
  return 1;
}

#endif
